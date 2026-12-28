import Foundation

enum ArrError: LocalizedError {
    case invalidBaseURL(String)
    case notConfigured(ArrService)
    case httpStatus(Int, String?)
    case decoding(String)
    case invalidConfiguration(String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let value):
            return "The server address “\(value)” isn't valid."
        case .notConfigured(let service):
            return "\(service.displayName) isn't set up yet."
        case .httpStatus(let code, let message):
            if let message, !message.isEmpty {
                return "HTTP \(code): \(message)"
            }
            switch code {
            case 401, 403: return "The API key was rejected (HTTP \(code))."
            case 404: return "The server returned 404 — check the base URL."
            default: return "The server returned HTTP \(code)."
            }
        case .decoding(let message):
            return "Unexpected response from the server: \(message)"
        case .invalidConfiguration(let message):
            return message
        }
    }
}

/// Shared HTTP transport for the *arr apps: `{base}/api/v3/...` with the `X-Api-Key` header.
struct ArrHTTPClient: Sendable {
    let baseURL: URL
    let apiKey: String
    let session: URLSession

    init?(baseURL: String, apiKey: String, session: URLSession = .arrDefault) {
        guard let normalized = Self.normalizeBaseURL(baseURL), let url = URL(string: normalized) else { return nil }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        self.baseURL = url
        self.apiKey = key
        self.session = session
    }

    /// Accepts "sonarr.home:8989", "http://192.168.1.20:7878/", "https://arr.example.com/sonarr/api/v3" etc.
    static func normalizeBaseURL(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") {
            value = "http://" + value
        }
        while value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix("/api/v3") {
            value = String(value.dropLast("/api/v3".count))
        }
        while value.hasSuffix("/") { value.removeLast() }
        guard let url = URL(string: value), url.host != nil else { return nil }
        return value
    }

    func get(_ path: String, query: [URLQueryItem] = []) async throws -> Data {
        guard let url = makeURL(path: path, query: query) else {
            throw ArrError.invalidBaseURL(baseURL.absoluteString)
        }
        return try await send(URLRequest(url: url))
    }

    func post(_ path: String, json: [String: Any]) async throws -> Data {
        guard let url = makeURL(path: path) else {
            throw ArrError.invalidBaseURL(baseURL.absoluteString)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: json, options: [])
        } catch {
            throw ArrError.decoding("Couldn't encode the request.")
        }
        return try await send(request)
    }

    private func makeURL(path: String, query: [URLQueryItem] = []) -> URL? {
        var components = URLComponents(string: baseURL.absoluteString + "/api/v3/" + path)
        if !query.isEmpty {
            components?.queryItems = query
        }
        return components?.url
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        request.setValue(apiKey, forHTTPHeaderField: "X-Api-Key")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }

        guard let http = response as? HTTPURLResponse else {
            throw ArrError.decoding("No HTTP response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ArrError.httpStatus(http.statusCode, Self.serverMessage(from: data))
        }
        return data
    }

    private static func serverMessage(from data: Data) -> String? {
        if let object = try? JSONSerialization.jsonObject(with: data) {
            if let array = object as? [[String: Any]] {
                let messages = array.compactMap { $0["errorMessage"] as? String }.filter { !$0.isEmpty }
                if !messages.isEmpty { return messages.joined(separator: " ") }
            }
            if let dict = object as? [String: Any] {
                if let message = dict["message"] as? String, !message.isEmpty { return message }
                if let message = dict["errorMessage"] as? String, !message.isEmpty { return message }
            }
        }
        let text = String(decoding: data.prefix(300), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty || text.hasPrefix("<") { return nil }
        return text
    }
}

/// Thin client for Sonarr and Radarr's v3 APIs. Both apps expose the same surface we need:
/// system status, quality profiles, root folders, lookup, and add.
struct ArrClient: Sendable {
    let service: ArrService
    let http: ArrHTTPClient

    init?(service: ArrService, baseURL: String, apiKey: String, session: URLSession = .arrDefault) {
        guard let http = ArrHTTPClient(baseURL: baseURL, apiKey: apiKey, session: session) else { return nil }
        self.service = service
        self.http = http
    }

    // MARK: - Shared endpoints

    func systemStatus() async throws -> ArrSystemStatus {
        let data = try await http.get("system/status")
        return try JSONDecoder().decode(ArrSystemStatus.self, from: data)
    }

    func qualityProfiles() async throws -> [ArrQualityProfile] {
        let data = try await http.get("qualityprofile")
        return try JSONDecoder().decode([ArrQualityProfile].self, from: data)
    }

    func rootFolders() async throws -> [ArrRootFolder] {
        let data = try await http.get("rootfolder")
        return try JSONDecoder().decode([ArrRootFolder].self, from: data)
    }

    // MARK: - Library

    /// GET /api/v3/series — every series in Sonarr with per-season download statistics.
    func sonarrLibrary() async throws -> [SonarrLibrarySeries] {
        let data = try await http.get("series")
        do {
            return try JSONDecoder().decode([SonarrLibrarySeries].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the Sonarr library.")
        }
    }

    /// GET /api/v3/movie — every movie in Radarr, including whether a file has been downloaded.
    func radarrLibrary() async throws -> [RadarrLibraryMovie] {
        let data = try await http.get("movie")
        do {
            return try JSONDecoder().decode([RadarrLibraryMovie].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the Radarr library.")
        }
    }

    // MARK: - File-level details

    /// GET /api/v3/episode?seriesId= — every episode of a series with `hasFile` and `episodeFileId`.
    func sonarrEpisodes(seriesId: Int) async throws -> [SonarrEpisode] {
        let data = try await http.get("episode", query: [URLQueryItem(name: "seriesId", value: String(seriesId))])
        do {
            return try JSONDecoder().decode([SonarrEpisode].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the episodes for this series.")
        }
    }

    /// GET /api/v3/episodefile?seriesId= — the files on disk for a series (quality, size, codecs, path).
    func sonarrEpisodeFiles(seriesId: Int) async throws -> [SonarrEpisodeFile] {
        let data = try await http.get("episodefile", query: [URLQueryItem(name: "seriesId", value: String(seriesId))])
        do {
            return try JSONDecoder().decode([SonarrEpisodeFile].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the episode files for this series.")
        }
    }

    /// GET /api/v3/moviefile?movieId= — the file on disk for a movie (quality, size, codecs, path).
    func radarrMovieFiles(movieId: Int) async throws -> [RadarrMovieFile] {
        let data = try await http.get("moviefile", query: [URLQueryItem(name: "movieId", value: String(movieId))])
        do {
            return try JSONDecoder().decode([RadarrMovieFile].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the movie file details.")
        }
    }

    // MARK: - Queue & calendar

    /// GET /api/v3/queue/details — what Sonarr/Radarr is downloading right now.
    func queueDetails() async throws -> [ArrQueueRecord] {
        let query: [URLQueryItem]
        switch service {
        case .sonarr:
            query = [
                URLQueryItem(name: "includeSeries", value: "true"),
                URLQueryItem(name: "includeEpisodes", value: "true"),
                URLQueryItem(name: "includeUnknownSeriesItems", value: "true")
            ]
        case .radarr:
            query = [
                URLQueryItem(name: "includeMovie", value: "true"),
                URLQueryItem(name: "includeUnknownMovieItems", value: "true")
            ]
        }
        let data = try await http.get("queue/details", query: query)
        do {
            return try JSONDecoder().decode([ArrQueueRecord].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the \(service.displayName) queue.")
        }
    }

    /// GET /api/v3/calendar?start=&end= — Sonarr episodes airing in the range.
    func sonarrCalendar(start: String, end: String) async throws -> [SonarrCalendarEpisode] {
        let data = try await http.get("calendar", query: [
            URLQueryItem(name: "start", value: start),
            URLQueryItem(name: "end", value: end),
            URLQueryItem(name: "unmonitored", value: "false"),
            URLQueryItem(name: "includeSeries", value: "true")
        ])
        do {
            return try JSONDecoder().decode([SonarrCalendarEpisode].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the Sonarr calendar.")
        }
    }

    /// GET /api/v3/calendar?start=&end= — Radarr movies releasing in the range.
    func radarrCalendar(start: String, end: String) async throws -> [RadarrCalendarMovie] {
        let data = try await http.get("calendar", query: [
            URLQueryItem(name: "start", value: start),
            URLQueryItem(name: "end", value: end),
            URLQueryItem(name: "unmonitored", value: "false")
        ])
        do {
            return try JSONDecoder().decode([RadarrCalendarMovie].self, from: data)
        } catch {
            throw ArrError.decoding("Couldn't read the Radarr calendar.")
        }
    }

    // MARK: - Lookup

    func lookup(term: String) async throws -> [ArrCandidate] {
        let path = service == .sonarr ? "series/lookup" : "movie/lookup"
        let data = try await http.get(path, query: [URLQueryItem(name: "term", value: term)])
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw ArrError.decoding("Lookup didn't return a list.")
        }
        return raw.compactMap { Self.candidate(from: $0, service: service) }
    }

    static func candidate(from raw: [String: Any], service: ArrService) -> ArrCandidate? {
        guard let title = raw["title"] as? String, !title.isEmpty else { return nil }
        let year = jsonInt(raw["year"])
        let rawID = jsonInt(raw["id"])
        let libraryID = (rawID ?? 0) > 0 ? rawID : nil

        let label: String
        let externalID: Int?
        switch service {
        case .sonarr:
            if let tvdb = jsonInt(raw["tvdbId"]), tvdb > 0 {
                label = "TVDB \(tvdb)"
                externalID = tvdb
            } else if let imdb = raw["imdbId"] as? String, !imdb.isEmpty {
                label = "IMDb \(imdb)"
                externalID = nil
            } else if let tmdb = jsonInt(raw["tmdbId"]), tmdb > 0 {
                label = "TMDB \(tmdb)"
                externalID = nil
            } else {
                label = "TVDB —"
                externalID = nil
            }
        case .radarr:
            if let tmdb = jsonInt(raw["tmdbId"]), tmdb > 0 {
                label = "TMDB \(tmdb)"
                externalID = tmdb
            } else if let imdb = raw["imdbId"] as? String, !imdb.isEmpty {
                label = "IMDb \(imdb)"
                externalID = nil
            } else {
                label = "TMDB —"
                externalID = nil
            }
        }

        let overview = (raw["overview"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return ArrCandidate(
            id: "\(service.rawValue)-\(label)-\(year ?? 0)-\(title)",
            service: service,
            title: title,
            year: year,
            externalID: externalID,
            externalIDLabel: label,
            overview: (overview?.isEmpty ?? true) ? nil : overview,
            libraryID: libraryID,
            raw: raw
        )
    }

    // MARK: - Add

    func add(candidate: ArrCandidate, defaults: ArrAddDefaults) async throws -> Int? {
        let path: String
        let payload: [String: Any]
        switch defaults {
        case .sonarr(let qualityProfileId, let rootFolderPath, let monitor, let searchMissing):
            guard service == .sonarr else { throw ArrError.invalidConfiguration("That match doesn't belong to Sonarr.") }
            path = "series"
            payload = Self.sonarrAddPayload(
                candidate: candidate,
                qualityProfileId: qualityProfileId,
                rootFolderPath: rootFolderPath,
                monitor: monitor,
                searchMissing: searchMissing
            )
        case .radarr(let qualityProfileId, let rootFolderPath, let availability, let searchOnAdd):
            guard service == .radarr else { throw ArrError.invalidConfiguration("That match doesn't belong to Radarr.") }
            path = "movie"
            payload = Self.radarrAddPayload(
                candidate: candidate,
                qualityProfileId: qualityProfileId,
                rootFolderPath: rootFolderPath,
                availability: availability,
                searchOnAdd: searchOnAdd
            )
        }

        let data = try await http.post(path, json: payload)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return jsonInt(object["id"])
    }

    /// POST /api/v3/series — the selected lookup result with our defaults layered on top.
    static func sonarrAddPayload(
        candidate: ArrCandidate,
        qualityProfileId: Int,
        rootFolderPath: String,
        monitor: SonarrMonitor,
        searchMissing: Bool
    ) -> [String: Any] {
        var payload = candidate.raw
        payload.removeValue(forKey: "id")
        payload["qualityProfileId"] = qualityProfileId
        payload["rootFolderPath"] = rootFolderPath
        payload["monitored"] = true
        payload["seasonFolder"] = true
        payload["addOptions"] = [
            "monitor": monitor.rawValue,
            "searchForMissingEpisodes": searchMissing,
            "ignoreEpisodesWithFiles": false,
            "ignoreEpisodesWithoutFiles": false
        ] as [String: Any]
        return payload
    }

    /// POST /api/v3/movie — the selected lookup result with our defaults layered on top.
    static func radarrAddPayload(
        candidate: ArrCandidate,
        qualityProfileId: Int,
        rootFolderPath: String,
        availability: RadarrAvailability,
        searchOnAdd: Bool
    ) -> [String: Any] {
        var payload = candidate.raw
        payload.removeValue(forKey: "id")
        payload["qualityProfileId"] = qualityProfileId
        payload["rootFolderPath"] = rootFolderPath
        payload["monitored"] = true
        payload["minimumAvailability"] = availability.rawValue
        payload["addOptions"] = ["searchForMovie": searchOnAdd] as [String: Any]
        return payload
    }
}

extension URLSession {
    static let arrDefault: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()
}
