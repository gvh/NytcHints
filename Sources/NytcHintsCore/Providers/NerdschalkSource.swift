import Foundation

/// Nerdschalk's daily "NYT Connections hints and answers" article.
///
/// The URL is fully predictable from the date. Under the "NYT Connections Hints" heading, each
/// color has an `<h3>` ("Yellow group") followed by collapsible `<details>` steps: "Step 1 · two hints"
/// (a bulleted list), then one word, the category and the answers. Only the Step 1 list is read,
/// so the later steps can't leak into the output. The page also lists all sixteen words in a
/// `<details>` before the first `<h3>`, which is never read.
///
/// Every hint from this source is withheld (Rule 6, `withholdsAllHints`) until the reader taps
/// "Show hint anyway". Its hints are good, which is the problem: they read as close to the answers
/// ("Read the last few letters as a separate word for something used to tie or fasten"), so
/// showing them by default would spoil the puzzle. Safety comes first.
public struct NerdschalkSource: HintSource {
    public init() {}

    public let name = "Nerdschalk"

    public let withholdsAllHints = true

    public func url(for date: PuzzleDate) -> URL {
        URL(string: "https://nerdschalk.com/nyt-connections-hints-and-answers-\(date.monthName)-\(date.day)-\(date.year)")!
    }

    public func parse(_ data: Data, for date: PuzzleDate) throws(HintError) -> [Hint] {
        let html = try HTML.string(from: data)
        try HTML.checkPublished(html, for: date)

        // Each color's block runs from its `<h3>` to the next `<h3>` or `<h2>`.
        let headings = html.matches(of: /<h3[^>]*>(?<title>.*?)<\/h3>/.dotMatchesNewlines())
        var hints: [Hint] = []
        for heading in headings {
            let title = HTML.text(from: String(heading.title))
            guard title.lowercased().hasSuffix(" group"),
                  let color = HintColor(label: String(title.dropLast(" group".count)))
            else { continue }

            let rest = html[heading.range.upperBound...]
            let end = rest.firstRange(of: /<h[23][\s>]/)?.lowerBound ?? rest.endIndex
            let block = rest[..<end]

            guard let step = block.firstMatch(of: /<summary[^>]*>\s*Step 1[^<]*<\/summary>(?<body>.*?)<\/details>/.dotMatchesNewlines()) else {
                throw .parse("\(color.label) hints not found")
            }
            let lines = step.body.matches(of: /<li[^>]*>(?<item>.*?)<\/li>/.dotMatchesNewlines())
                .map { HTML.text(from: String($0.item)) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { throw .parse("empty \(color.label) hint") }
            hints.append(Hint(color: color, text: lines.joined(separator: " ")))
        }
        guard !hints.isEmpty else { throw .parse("hint sections not found") }
        return hints
    }
}
