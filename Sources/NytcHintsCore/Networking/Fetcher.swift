import Foundation

/// Fetches hint sources and parses each response.
/// `fetchAll` runs sources concurrently; a failure in one never prevents the others from reporting.
public struct Fetcher: Sendable {
    public var session: URLSession

    /// Seconds to wait for a response before giving up, so a dead connection doesn't leave a UI spinning.
    public var timeout: TimeInterval

    public init(session: URLSession = .shared, timeout: TimeInterval = 15) {
        self.session = session
        self.timeout = timeout
    }

    public func fetchAll(_ sources: [any HintSource], for date: PuzzleDate) async -> [HintSet] {
        let board = boardTask(for: date)
        return await withTaskGroup(of: (Int, HintSet).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask {
                    (index, HintSet(sourceName: source.name, result: await fetch(source, for: date, board: board)))
                }
            }
            var results: [(Int, HintSet)] = []
            for await result in group {
                results.append(result)
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    /// Starts fetching the day's board. Pass the task to `fetch` for each source so they share one request.
    public func boardTask(for date: PuzzleDate) -> Task<Board?, Never> {
        Task { await board(for: date) }
    }

    /// Fetches one source. `board` is the shared board request from `boardTask`; without it
    /// the board is fetched here.
    public func fetch(
        _ source: any HintSource, for date: PuzzleDate, board: Task<Board?, Never>? = nil
    ) async -> Result<[Hint], HintError> {
        let board = board ?? boardTask(for: date)
        var body = await get(source.url(for: date))
        for url in source.fallbackURLs(for: date) {
            guard case .failure(.badStatus(404)) = body else { break }
            body = await get(url)
        }

        switch body {
        case .success(let data):
            // Started before the page request, so by now it's normally done.
            let boardWords = await board.value?.words
            return Result { () throws(HintError) in
                try source.parse(data, for: date)
                    .validated(boardWords: boardWords, withholdAll: source.withholdsAllHints)
            }
        case .failure(let error):
            return .failure(error)
        }
    }

    /// The day's board (the 16 words and their four groups), from the NYT's own puzzle feed, or nil
    /// if unavailable. Its words are used to recognize hints that give the answers away. The groups
    /// are the answers: only an explicit, confirmed "show answers" action may display them.
    public func board(for date: PuzzleDate) async -> Board? {
        guard let url = URL(string: "https://www.nytimes.com/svc/connections/v2/\(date).json"),
              case .success(let data) = await get(url),
              let puzzle = try? JSONDecoder().decode(NYTPuzzle.self, from: data),
              puzzle.printDate == "\(date)"
        else { return nil }
        // The feed lists the groups yellow, green, blue, purple. Anything but four groups of four
        // distinct words means it changed shape, so don't trust it.
        guard puzzle.categories.count == HintColor.allCases.count,
              puzzle.categories.allSatisfy({ $0.cards.count == 4 })
        else { return nil }
        var groups: [HintColor: Board.Group] = [:]
        for (color, category) in zip(HintColor.allCases, puzzle.categories) {
            groups[color] = Board.Group(title: category.title, words: category.cards.map { $0.content.uppercased() })
        }
        // Each card carries its slot (0-15) on the starting grid. Use it only if the slots are exactly 0...15.
        let cards = puzzle.categories.flatMap(\.cards)
        var layout: [String] = []
        if Set(cards.compactMap(\.position)) == Set(0..<16) {
            layout = cards.sorted { ($0.position ?? 0) < ($1.position ?? 0) }.map { $0.content.uppercased() }
        }
        let board = Board(groups: groups, startingOrder: layout)
        return board.words.count == 16 ? board : nil
    }

    private struct NYTPuzzle: Decodable {
        struct Category: Decodable {
            struct Card: Decodable { let content: String; let position: Int? }
            let title: String
            let cards: [Card]
        }
        let printDate: String
        let categories: [Category]

        enum CodingKeys: String, CodingKey {
            case printDate = "print_date"
            case categories
        }
    }

    private func get(_ url: URL) async -> Result<Data, HintError> {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("nytcHints/0.1", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            return .failure(.network(error.localizedDescription))
        }

        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            return .failure(.badStatus(http.statusCode))
        }
        return .success(data)
    }
}
