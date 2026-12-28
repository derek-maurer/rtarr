import Foundation

enum RTError: LocalizedError {
    case invalidURL
    case httpStatus(Int)
    case emptyResponse
    case parsing(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "That Rotten Tomatoes address isn't valid."
        case .httpStatus(let code):
            switch code {
            case 403, 429: return "Rotten Tomatoes is rate-limiting requests right now (HTTP \(code)). Try again in a minute."
            case 404: return "Rotten Tomatoes couldn't find that page (HTTP 404)."
            default: return "Rotten Tomatoes returned an error (HTTP \(code))."
            }
        case .emptyResponse:
            return "Rotten Tomatoes didn't return a response."
        case .parsing(let message):
            return message
        }
    }
}

/// On-device scraper for Rotten Tomatoes.
///
/// - Browse lists come from RT's own `/cnapi/browse/...` JSON (30 items per page, cursor-paginated).
/// - Search is parsed from the server-rendered results HTML.
/// - Title detail is parsed from JSON-LD plus the hero `media-scorecard` in the title page HTML.
struct RottenTomatoesClient: Sendable {
    static let origin = URL(string: "https://www.rottentomatoes.com")!
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    private static let browseTTL: TimeInterval = 12 * 60 * 60
    private static let detailTTL: TimeInterval = 12 * 60 * 60
    private static let searchTTL: TimeInterval = 60 * 60

    let session: URLSession
    let cache: ResponseCache

    init(session: URLSession = .rtDefault, cache: ResponseCache = ResponseCache()) {
        self.session = session
        self.cache = cache
    }

    // MARK: - Browse

    func browse(
        vanity: String,
        pathFilters: String? = nil,
        cursor: String? = nil,
        page: Int = 1,
        bypassCache: Bool = false
    ) async throws -> RTBrowsePage {
        var path = "/cnapi/browse/\(vanity)"
        if let pathFilters, !pathFilters.isEmpty {
            path += "/\(pathFilters)"
        }
        var components = URLComponents(url: Self.origin, resolvingAgainstBaseURL: false)
        components?.percentEncodedPath = path
        var query = [URLQueryItem(name: "page", value: String(page))]
        if let cursor, !cursor.isEmpty {
            query.append(URLQueryItem(name: "after", value: cursor))
        }
        components?.queryItems = query
        guard let url = components?.url else { throw RTError.invalidURL }

        let data = try await fetch(
            url: url,
            accept: "application/json",
            referer: "https://www.rottentomatoes.com/browse/",
            ttl: Self.browseTTL,
            bypassCache: bypassCache
        )
        do {
            let response = try JSONDecoder().decode(RTBrowseResponse.self, from: data)
            let next = response.pageInfo?.endCursor.flatMap { $0.isEmpty ? nil : $0 }
            let hasMore = (response.pageInfo?.hasNextPage ?? false) && next != nil
            return RTBrowsePage(items: response.grid.list, nextCursor: next, hasMore: hasMore)
        } catch {
            throw RTError.parsing("Couldn't read the Rotten Tomatoes browse list.")
        }
    }

    // MARK: - Search

    func search(query: String) async throws -> [RTSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var components = URLComponents(url: Self.origin, resolvingAgainstBaseURL: false)
        components?.percentEncodedPath = "/search"
        components?.queryItems = [URLQueryItem(name: "search", value: trimmed)]
        guard let url = components?.url else { throw RTError.invalidURL }

        let data = try await fetch(
            url: url,
            accept: "text/html,application/xhtml+xml",
            referer: nil,
            ttl: Self.searchTTL,
            bypassCache: false
        )
        return try RTHTMLParser.parseSearch(html: String(decoding: data, as: UTF8.self))
    }

    // MARK: - Title detail

    func detail(path: String) async throws -> RTMediaDetail {
        guard RTMediaKind(mediaPath: path) != nil,
              let url = URL(string: path, relativeTo: Self.origin)?.absoluteURL
        else { throw RTError.invalidURL }

        let data = try await fetch(
            url: url,
            accept: "text/html,application/xhtml+xml",
            referer: nil,
            ttl: Self.detailTTL,
            bypassCache: false
        )
        return try RTHTMLParser.parseDetail(html: String(decoding: data, as: UTF8.self), path: path)
    }

    // MARK: - Transport

    private func fetch(url: URL, accept: String, referer: String?, ttl: TimeInterval, bypassCache: Bool) async throws -> Data {
        let key = url.absoluteString
        if !bypassCache, let cached = await cache.data(for: key, maxAge: ttl) {
            return cached
        }

        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        if let referer {
            request.setValue(referer, forHTTPHeaderField: "Referer")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse else { throw RTError.emptyResponse }
        guard (200..<300).contains(http.statusCode) else { throw RTError.httpStatus(http.statusCode) }

        await cache.store(data, for: key)
        return data
    }
}

extension URLSession {
    static let rtDefault: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()
}
