import Foundation
import Testing
@testable import NytcHintsCore

struct WithholdAllTests {
    private let hints = [
        Hint(color: .yellow, text: "Think of a bit of trouble."),
        Hint(color: .green, text: "Picture a place where people warm up."),
        Hint(color: .blue, text: "Think about working with music."),
        Hint(color: .purple, text: "Look at the ends of the words."),
    ]

    @Test func withholdAllHidesEveryHintButKeepsTheText() throws {
        let validated = try hints.validated(withholdAll: true)
        #expect(validated.map(\.isWithheld) == [true, true, true, true])
        #expect(validated.map(\.text) == Array(repeating: Hint.sourceWithheldText, count: 4))
        // Kept for an explicit "show anyway", and only there.
        #expect(validated.map(\.hiddenText) == hints.map(\.text))
    }

    @Test func withholdAllDoesNotRejectTheWholeSet() throws {
        // Without it, every hint flagged means "this is the answers page" and the set is rejected.
        #expect(throws: HintError.self) {
            try Array(repeating: "ONE, TWO, THREE, FOUR", count: 4)
                .enumerated().map { Hint(color: HintColor.allCases[$0.offset], text: $0.element) }
                .validated()
        }
        let all = HintColor.allCases.map { Hint(color: $0, text: "ONE, TWO, THREE, FOUR") }
        #expect(try all.validated(withholdAll: true).count == 4)
    }

    @Test func ruleFlaggedHintKeepsItsTextHiddenAndUsesTheAnswersPlaceholder() throws {
        var mixed = hints
        mixed[2] = Hint(color: .blue, text: "BEND, FLEX, TWIST, TURN")
        let validated = try mixed.validated()
        #expect(validated[2].text == Hint.withheldText)
        #expect(validated[2].hiddenText == "BEND, FLEX, TWIST, TURN")
        // Everything that prints or shows `text` is safe.
        #expect(!validated.contains { $0.text.contains("BEND") })
        #expect(validated[0].hiddenText == nil)
    }

    @Test func withholdAllIsOnlyOnForNerdschalk() {
        #expect(NerdschalkSource().withholdsAllHints)
        #expect(SourceName.allCases.filter { $0.source.withholdsAllHints } == [.nerd])
    }

    @Test func fetchingNerdschalkWithholdsEveryHint() async throws {
        let source = NerdschalkSource()
        let date = PuzzleDate(year: 2026, month: 12, day: 27)!
        StubURLProtocol.set(.status(200, Data(NerdschalkSourceTests.fixture().utf8)), for: source.url(for: date))
        let result = await Fetcher(session: StubURLProtocol.session()).fetch(source, for: date)
        let hints = try result.get()
        #expect(hints.map(\.isWithheld) == [true, true, true, true])
        #expect(hints.allSatisfy { $0.text == Hint.sourceWithheldText })
        #expect(hints[0].hiddenText == "Think of a bit of trouble. Each can follow “in a” when someone is in difficulty.")
    }
}
