import Foundation

/// The day's puzzle: four groups of four words. This is the answers, so treat it carefully.
///
/// Nothing may show `groups` unless the reader explicitly asked for the answers and confirmed.
/// `words` is safe for internal checks, such as recognizing a hint that lists the answers.
public struct Board: Equatable, Sendable {
    public struct Group: Equatable, Sendable {
        public let title: String
        public let words: [String]

        public init(title: String, words: [String]) {
            self.title = title
            self.words = words
        }
    }

    public let groups: [HintColor: Group]

    /// The 16 words in the order the NYT first lays them out (left to right, top to bottom), with no
    /// hint of which group each belongs to. Safe to show at startup. Empty if the feed gave no usable layout.
    public let startingOrder: [String]

    public init(groups: [HintColor: Group], startingOrder: [String] = []) {
        self.groups = groups
        self.startingOrder = startingOrder
    }

    /// All the board's words, uppercased.
    public var words: Set<String> {
        Set(groups.values.flatMap(\.words).map { $0.uppercased() })
    }
}
