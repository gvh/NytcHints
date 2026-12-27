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
        let board = boardWordsTask(for: date)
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

    /// Starts fetching the day's board words. Pass the task to `fetch` for each source so they share one request.
    public func boardWordsTask(for date: PuzzleDate) -> Task<Set<String>?, Never> {
        Task { await boardWords(for: date) }
    }

    /// Fetches one source. `board` is the shared board-word request from `boardWordsTask`; without it
    /// the board is fetched here.
    public func fetch(
        _ source: any HintSource, for date: PuzzleDate, board: Task<Set<String>?, Never>? = nil
    ) async -> Result<[Hint], HintError> {
        let board = board ?? boardWordsTask(for: date)
        var body = await get(source.url(for: date))
        for url in source.fallbackURLs(for: date) {
            guard case .failure(.badStatus(404)) = body else { break }
            body = await get(url)
        }

        switch body {
        case .success(let data):
            // Started before the page request, so by now it's normally done.
            let boardWords = await board.value
            return Result { () throws(HintError) in
                try source.parse(data, for: date)
                    .validated(boardWords: boardWords, withholdAll: source.withholdsAllHints)
            }
        case .failure(let error):
            return .failure(error)
        }
    }

    /// The 16 words on the day's board, from the NYT's own puzzle feed, or nil if unavailable.
    /// Used only to recognize hints that give the answers away. The words are never shown.
    public func boardWords(for date: PuzzleDate) async -> Set<String>? {
        guard let url = URL(string: "https://www.nytimes.com/svc/connections/v2/\(date).json"),
              case .success(let data) = await get(url),
              let puzzle = try? JSONDecoder().decode(NYTPuzzle.self, from: data),
              puzzle.printDate == "\(date)"
        else { return nil }
        let words = Set(puzzle.categories.flatMap(\.cards).map { $0.content.uppercased() })
        // Anything but a full board means the feed changed shape, so don't trust it.
        return words.count == 16 ? words : nil
    }

    private struct NYTPuzzle: Decodable {
        struct Category: Decodable {
            struct Card: Decodable { let content: String }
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
