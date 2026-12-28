import Foundation
import Testing
@testable import NytcHintsCore

struct BoardWordsTests {
    static let board: Set<String> = [
        "FIX", "JAM", "PICKLE", "SCRAPE", "GRATE", "LOG", "POKER", "SCREEN",
        "LOOP", "MIX", "SAMPLE", "SCRATCH", "AMICABLE", "EUROPE", "HAYWIRE", "RECORD",
    ]

    @Test(arguments: [
        "fix, jam, pickle, scrape",
        "FIX JAM PICKLE SCRAPE",
        "Try fix and jam, plus pickle or scrape.",
        "Maybe loop/mix/sample/scratch",
    ])
    func flagsFourBoardWords(_ text: String) {
        #expect(Hint.containsAnswerWords(text, boardWords: Self.board))
    }

    @Test(arguments: [
        "Think of the fuel, hardware, and tools around a hearth.",
        "Each can follow “in a” when someone is in difficulty.",
        "A fix and a jam, in a pickle",  // three board words is a hint, not a group
        "Fixture and jammed logistics",  // only whole words count
    ])
    func allowsOtherText(_ text: String) {
        #expect(!Hint.containsAnswerWords(text, boardWords: Self.board))
    }

    @Test func matchesMultiWordBoardEntriesAsPhrases() {
        let board: Set<String> = ["ICE CREAM", "HOT DOG", "SODA", "PIE"]
        #expect(Hint.containsAnswerWords("ice cream, hot dog, soda, pie", boardWords: board))
        #expect(!Hint.containsAnswerWords("ice cream and hot dog", boardWords: board))  // two entries, not four
        #expect(!Hint.containsAnswerWords("ice, hot, soda, pie", boardWords: board))  // halves of phrases don't count
    }

    @Test func eitherRuleWithholdsAHint() throws {
        let hints: [Hint] = [
            // Only the punctuation guess flags this ("X, Y, and Z").
            Hint(color: .yellow, text: "Think of the fuel, hardware, and tools around a hearth."),
            // Only the board rule flags this: no punctuation, but four board words.
            Hint(color: .green, text: "loop mix sample scratch"),
            Hint(color: .blue, text: "b"),
            Hint(color: .purple, text: "p"),
        ]
        #expect(!Hint.containsAnswerWords(hints[0].text, boardWords: Self.board))
        #expect(!Hint.looksLikeAnswerList(hints[1].text))
        // Without the board, only the punctuation guess applies.
        #expect(try hints.validated().map(\.isWithheld) == [true, false, false, false])
        // With the board, both rules apply, so both hints are withheld.
        #expect(try hints.validated(boardWords: Self.board).map(\.isWithheld) == [true, true, false, false])
    }
}

struct BoardFetchTests {
    /// Each test uses its own date, so the shared stub (and parallel test runs) can't cross over.
    private func feed(_ date: PuzzleDate) -> URL {
        URL(string: "https://www.nytimes.com/svc/connections/v2/\(date).json")!
    }

    /// Builds the feed's shape: the words split into groups of four, in yellow→purple order.
    private func json(printDate: String, words: [String]) -> Data {
        let categories = stride(from: 0, to: words.count, by: 4).map { start in
            let cards = words[start..<min(start + 4, words.count)]
                .map { #"{"content":"\#($0)","position":0}"# }.joined(separator: ",")
            return #"{"title":"GROUP \#(start / 4)","cards":[\#(cards)]}"#
        }.joined(separator: ",")
        return Data(#"{"status":"OK","print_date":"\#(printDate)","categories":[\#(categories)]}"#.utf8)
    }

    private var fetcher: Fetcher { Fetcher(session: StubURLProtocol.session()) }

    @Test func readsTheSixteenWordsInFourGroups() async throws {
        let date = PuzzleDate(year: 2026, month: 12, day: 1)!
        let words = (1...16).map { "w\($0)" }
        StubURLProtocol.set(.status(200, json(printDate: "\(date)", words: words)), for: feed(date))
        let board = try #require(await fetcher.board(for: date))
        #expect(board.words == Set(words.map { $0.uppercased() }))
        // The feed lists groups yellow, green, blue, purple.
        #expect(board.groups[.yellow]?.words == ["W1", "W2", "W3", "W4"])
        #expect(board.groups[.purple]?.words == ["W13", "W14", "W15", "W16"])
        #expect(board.groups[.green]?.title == "GROUP 1")
    }

    @Test func rejectsWrongDate() async {
        let date = PuzzleDate(year: 2026, month: 12, day: 2)!
        StubURLProtocol.set(.status(200, json(printDate: "2026-12-01", words: (1...16).map { "w\($0)" })), for: feed(date))
        #expect(await fetcher.board(for: date) == nil)
    }

    @Test func rejectsIncompleteBoard() async {
        let date = PuzzleDate(year: 2026, month: 12, day: 3)!
        StubURLProtocol.set(.status(200, json(printDate: "\(date)", words: ["a", "b", "c"])), for: feed(date))
        #expect(await fetcher.board(for: date) == nil)
    }

    @Test func rejectsRepeatedWords() async {
        let date = PuzzleDate(year: 2026, month: 12, day: 5)!
        // 16 cards in four groups of four, but only 15 distinct words.
        let words = (1...15).map { "w\($0)" } + ["w1"]
        StubURLProtocol.set(.status(200, json(printDate: "\(date)", words: words)), for: feed(date))
        #expect(await fetcher.board(for: date) == nil)
    }

    @Test func missingFeedGivesNil() async {
        let date = PuzzleDate(year: 2026, month: 12, day: 4)!
        StubURLProtocol.set(.status(404, Data()), for: feed(date))
        #expect(await fetcher.board(for: date) == nil)
    }
}
