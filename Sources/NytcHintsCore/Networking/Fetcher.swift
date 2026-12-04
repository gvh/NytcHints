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
        await withTaskGroup(of: (Int, HintSet).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask {
                    (index, HintSet(sourceName: source.name, result: await fetch(source, for: date)))
                }
            }
            var results: [(Int, HintSet)] = []
            for await result in group {
                results.append(result)
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    public func fetch(_ source: any HintSource, for date: PuzzleDate) async -> Result<[Hint], HintError> {
        var body = await get(source.url(for: date))
        for url in source.fallbackURLs(for: date) {
            guard case .failure(.badStatus(404)) = body else { break }
            body = await get(url)
        }

        switch body {
        case .success(let data):
            return Result { () throws(HintError) in try source.parse(data, for: date).validated() }
        case .failure(let error):
            return .failure(error)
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
