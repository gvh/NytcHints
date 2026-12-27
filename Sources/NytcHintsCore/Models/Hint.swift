import Foundation

/// The four Connections groups, from easiest to hardest.
public enum HintColor: String, CaseIterable, Sendable {
    case yellow, green, blue, purple

    public init?(label: String) {
        self.init(rawValue: label.trimmingCharacters(in: .whitespaces).lowercased())
    }

    public var label: String { rawValue.capitalized }
}

/// A hint for one color group.
public struct Hint: Equatable, Sendable {
    public var color: HintColor
    public var text: String

    /// True when the real text was replaced by a placeholder (see `text`).
    public var isWithheld: Bool

    /// The real text of a withheld hint, kept only so the reader can choose to reveal it.
    ///
    /// Nothing but an explicit "show anyway" action may read this. `text` is always the placeholder
    /// for a withheld hint, so printing or displaying `text` can never leak it.
    public var hiddenText: String?

    public init(color: HintColor, text: String, isWithheld: Bool = false, hiddenText: String? = nil) {
        self.color = color
        self.text = text
        self.isWithheld = isWithheld
        self.hiddenText = hiddenText
    }

    /// Shown in place of a hint that looked like an answer list.
    public static let withheldText = "Hidden: this hint looked like it gave away the answers."

    /// Shown in place of every hint from a source that is withheld as a whole (`HintSource.withholdsAllHints`).
    public static let sourceWithheldText = "Hidden: this source's hints are too revealing."

    /// Parses a "Yellow: Bendable" line. `labelCorrections` maps a site's known misspellings
    /// (lowercased) to the intended color label.
    static func parse(colonLine line: String, labelCorrections: [String: String] = [:]) throws(HintError) -> Hint {
        guard let colon = line.firstIndex(of: ":") else { throw .parse("unrecognized hint line '\(line)'") }
        let label = line[..<colon].trimmingCharacters(in: .whitespaces)
        guard let color = HintColor(label: labelCorrections[label.lowercased()] ?? label) else {
            throw .parse("unrecognized hint line '\(line)'")
        }
        let text = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { throw .parse("empty \(color.label) hint") }
        return Hint(color: color, text: text)
    }

    /// True when `text` looks like the group's answer words rather than a hint.
    ///
    /// Safety comes first: these rules deliberately over-suppress. A real hint that happens to
    /// look like a list is hidden too, because an answer leaking is far worse than a hint missing.
    /// Each rule says why it exists.
    public static func looksLikeAnswerList(_ text: String) -> Bool {
        let items = text
            .split(whereSeparator: { ",;/|•·\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // Rule 1: four or more items separated by commas, semicolons, slashes, bullets or line breaks
        // ("BEND, FLEX, TWIST, TURN"). A group has exactly four answers, so four items in a row is
        // the shape of the answer line, however the site punctuates it.
        if items.count >= 4 { return true }

        // Rule 2: three items where the last starts with "and"/"&" ("bend, flex, twist and turn").
        // That's a four-item list whose last separator is a word, which Rule 1 can't see.
        // Over-suppresses natural hints such as "the fuel, hardware, and tools around a hearth".
        if items.count == 3, items[2].contains(/(?i)^(and|&)\s|\s(and|&)\s/) { return true }

        // Rule 3: four or more all-caps words ("BEND FLEX TWIST TURN"). Sites print answers in capitals
        // and sometimes drop the punctuation, which gets past Rules 1 and 2.
        let capsWords = text.split(whereSeparator: { !$0.isLetter }).filter { word in
            word.count >= 2 && word.allSatisfy(\.isUppercase)
        }
        return capsWords.count >= 4
    }

    /// True when `text` contains four or more of the day's board words as whole words, ignoring case.
    ///
    /// Rule 4, and the only one that knows the real answers. Four is a whole group, so a hint
    /// containing four board words may be naming one however it's punctuated (even with no commas
    /// or capitals, which gets past Rules 1 to 3). Fewer than four is allowed because hints
    /// often echo one or two answers legitimately, and a group can't be named with fewer.
    public static func containsAnswerWords(_ text: String, boardWords: Set<String>) -> Bool {
        let tokens = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { $0.uppercased() }
        let words = Set(tokens)
        // Board entries can be several words ("ICE CREAM"), so those are matched as a phrase.
        let padded = " " + tokens.joined(separator: " ") + " "
        let found = boardWords.filter { word in
            word.contains(" ") ? padded.contains(" \(word) ") : words.contains(word)
        }
        return found.count >= 4
    }
}

extension [Hint] {
    /// Ensures exactly one hint per color and returns them in yellow → purple order.
    ///
    /// A hint that looks like an answer list is replaced with a placeholder, so only that one is
    /// excluded and the rest still show. If every hint looks like an answer list, the page is
    /// probably the answers section, so the whole set is rejected.
    ///
    /// A hint is flagged when any rule trips: the punctuation-based `looksLikeAnswerList` guess,
    /// or, when the day's `boardWords` are known, containing four of them. With `withholdAll`
    /// (Rule 6), every hint is flagged.
    ///
    /// A flagged hint keeps its real text in `Hint.hiddenText`, so the reader can choose to reveal it.
    public func validated(boardWords: Set<String>? = nil, withholdAll: Bool = false) throws(HintError) -> [Hint] {
        var byColor: [HintColor: Hint] = [:]
        for hint in self {
            guard byColor.updateValue(hint, forKey: hint.color) == nil else {
                throw .parse("duplicate \(hint.color.label) hint")
            }
        }
        let missing = HintColor.allCases.filter { byColor[$0] == nil }
        guard missing.isEmpty else {
            throw .parse("missing \(missing.map(\.label).joined(separator: ", ")) hint")
        }

        let ordered = HintColor.allCases.map { byColor[$0]! }
        let flagged = ordered.filter { hint in
            Hint.looksLikeAnswerList(hint.text)
                || (boardWords.map { Hint.containsAnswerWords(hint.text, boardWords: $0) } ?? false)
        }
        // Rule 5: if every hint is flagged, the page is almost certainly the answers section, not a
        // hints section, so none of it can be trusted and the whole set is rejected.
        // Not applied with `withholdAll` (Rule 6): there every hint is withheld on purpose, so
        // "all flagged" says nothing about the page.
        if !withholdAll {
            guard flagged.count < ordered.count else { throw .answersDetected }
        }
        // Why a withheld hint is replaced rather than hidden: the placeholder tells the reader the app
        // held it back, so it doesn't look like the source had none. `text` becomes the placeholder,
        // and the real text moves to `hiddenText`, which only an explicit "show anyway" may read.
        // That keeps a withheld answer out of the UI and the command-line output by default.
        return ordered.map { hint in
            guard withholdAll || flagged.contains(hint) else { return hint }
            // A hint that also looks like answers gets the stronger placeholder.
            let looksLikeAnswers = flagged.contains(hint)
            return Hint(
                color: hint.color,
                text: looksLikeAnswers ? Hint.withheldText : Hint.sourceWithheldText,
                isWithheld: true,
                hiddenText: hint.text)
        }
    }
}

/// The outcome of querying one hint source.
public struct HintSet: Sendable {
    public let sourceName: String
    public let result: Result<[Hint], HintError>

    public var isFailure: Bool {
        if case .failure = result { return true }
        return false
    }
}

public enum HintError: Error, Sendable, CustomStringConvertible {
    case invalidDate(String)
    case network(String)
    case badStatus(Int)
    case parse(String)
    /// Every hint looked like the answer words, so the whole set is withheld.
    case answersDetected

    public var description: String {
        switch self {
        case .invalidDate(let value): "invalid date: \(value)"
        case .network(let message): "network error: \(message)"
        case .badStatus(let code): "unexpected HTTP status \(code)"
        case .parse(let message): "could not parse response: \(message)"
        case .answersDetected: "every hint looks like a list of answers, so none are shown"
        }
    }
}
