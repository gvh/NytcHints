import Foundation
import Testing
@testable import NytcHintsCore

struct NerdschalkSourceTests {
    let source = NerdschalkSource()
    let date = PuzzleDate(year: 2026, month: 12, day: 27)!

    @Test func buildsDatedURL() {
        let date = PuzzleDate(year: 2026, month: 12, day: 7)!
        #expect(source.url(for: date).absoluteString
            == "https://nerdschalk.com/nyt-connections-hints-and-answers-december-7-2026")
    }

    private static func group(_ name: String, hints: [String]) -> String {
        let items = hints.map { "<li>\($0)</li>" }.joined()
        return """
        <h3 id="x">\(name) group</h3>
        <details><summary>Step 1 · two hints</summary><ul>\(items)</ul></details>
        <details><summary>Step 2 · one word</summary><p><strong>SPOILERWORD</strong></p></details>
        <details><summary>Step 3 · category</summary><p><strong>SPOILER CATEGORY</strong></p></details>
        <details><summary>Step 4 · all four words</summary><p>SPOILER, ONE, TWO, THREE</p></details>
        """
    }

    /// Markup mirrors the live page (2026-12-27), with made-up spoilers in the later steps.
    static func fixture(published: String = "2026-12-26T15:30:00+05:30") -> String {
        """
        <meta property="article:published_time" content="\(published)" />
        <h2>NYT Connections <mark>Hints</mark>: December 27, 2026</h2>
        <details><summary>Today’s Connections words</summary><p>SPOILER ONE TWO THREE</p></details>
        \(group("Yellow", hints: ["Think of a bit of trouble.", "Each can follow “in a” when someone is in difficulty."]))
        \(group("Green", hints: ["Picture a place where people warm up indoors.", "Think of the fuel &amp; tools around a hearth."]))
        \(group("Blue", hints: ["Think about working with music.", "Think of ways to repeat or blend tracks."]))
        \(group("Purple", hints: ["Look at the ends of the words.", "Read the last few letters as a separate word."]))
        <h2>Questions about Connections</h2><h3>Was this helpful?</h3>
        """
    }

    @Test func parsesOnlyStepOne() throws {
        let hints = try source.parse(Data(Self.fixture().utf8), for: date)
        #expect(hints == [
            Hint(color: .yellow, text: "Think of a bit of trouble. Each can follow “in a” when someone is in difficulty."),
            Hint(color: .green, text: "Picture a place where people warm up indoors. Think of the fuel & tools around a hearth."),
            Hint(color: .blue, text: "Think about working with music. Think of ways to repeat or blend tracks."),
            Hint(color: .purple, text: "Look at the ends of the words. Read the last few letters as a separate word."),
        ])
        #expect(!hints.contains { $0.text.contains("SPOILER") })
    }

    @Test func rejectsArticleFromAnotherYear() {
        let html = Self.fixture(published: "2025-12-26T15:30:00+05:30")
        #expect(throws: HintError.self) { try source.parse(Data(html.utf8), for: date) }
    }

    @Test func missingPublishDateThrows() {
        let html = Self.group("Yellow", hints: ["x"])
        #expect(throws: HintError.self) { try source.parse(Data(html.utf8), for: date) }
    }

    @Test func missingStepOneThrows() {
        let html = Self.fixture().replacingOccurrences(of: "Step 1 · two hints", with: "Step 9")
        #expect(throws: HintError.self) { try source.parse(Data(html.utf8), for: date) }
    }

    @Test func noGroupHeadingsThrows() {
        let html = #"<meta property="article:published_time" content="2026-12-26T15:30:00+05:30" /><h2>Other</h2>"#
        #expect(throws: HintError.self) { try source.parse(Data(html.utf8), for: date) }
    }
}
