import Foundation

enum ArrService: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case sonarr
    case radarr

    var id: String { rawValue }
    var displayName: String { self == .sonarr ? "Sonarr" : "Radarr" }
    var mediaKind: RTMediaKind { self == .sonarr ? .tvSeries : .movie }
    var defaultPort: Int { self == .sonarr ? 8989 : 7878 }
}

struct ArrSystemStatus: Decodable, Sendable {
    let appName: String?
    let version: String?
}

struct ArrQualityProfile: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let name: String
}

struct ArrRootFolder: Codable, Hashable, Sendable {
    let id: Int?
    let path: String
}

enum SonarrMonitor: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case firstSeason
    case latestSeason
    case future
    case none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All seasons"
        case .firstSeason: return "First season"
        case .latestSeason: return "Latest season"
        case .future: return "Future episodes"
        case .none: return "None"
        }
    }
}

enum RadarrAvailability: String, Codable, CaseIterable, Identifiable, Sendable {
    case released
    case inCinemas
    case announced

    var id: String { rawValue }

    var label: String {
        switch self {
        case .released: return "Released"
        case .inCinemas: return "In Cinemas"
        case .announced: return "Announced"
        }
    }
}

/// A candidate returned by Sonarr/Radarr's lookup endpoints. Keeps the raw lookup object so it can
/// be posted back with overrides when adding (the same thing the Sonarr/Radarr web UIs do).
struct ArrCandidate: Identifiable, @unchecked Sendable {
    let id: String
    let service: ArrService
    let title: String
    let year: Int?
    let externalID: Int?          // TVDB id for Sonarr, TMDB id for Radarr — matches the synced library
    let externalIDLabel: String   // "TVDB 371980", "TMDB 27205", "IMDb tt1375666"
    let overview: String?
    let libraryID: Int?           // non-nil when the item is already in the library
    let raw: [String: Any]

    var displayTitle: String {
        if let year { return "\(title) (\(year))" }
        return title
    }

    /// "2010 · TMDB 27205" / "2005 · TVDB 73244"
    var subtitleLine: String {
        if let year { return "\(year) · \(externalIDLabel)" }
        return externalIDLabel
    }

    var isInLibrary: Bool { libraryID != nil }

    func withLibraryID(_ libraryID: Int) -> ArrCandidate {
        ArrCandidate(
            id: id,
            service: service,
            title: title,
            year: year,
            externalID: externalID,
            externalIDLabel: externalIDLabel,
            overview: overview,
            libraryID: libraryID,
            raw: raw
        )
    }
}

// MARK: - Server library (what's already in Sonarr / Radarr)

struct SonarrLibraryStatistics: Codable, Hashable, Sendable {
    let episodeFileCount: Int?
    let episodeCount: Int?
    let totalEpisodeCount: Int?
    let sizeOnDisk: Int64?
}

struct SonarrLibrarySeason: Codable, Hashable, Sendable {
    let seasonNumber: Int
    let monitored: Bool?
    let statistics: SonarrLibraryStatistics?

    var episodeFileCount: Int { statistics?.episodeFileCount ?? 0 }
    /// Episodes that have aired.
    var airedCount: Int { statistics?.episodeCount ?? 0 }
    var totalEpisodeCount: Int { statistics?.totalEpisodeCount ?? 0 }
    var sizeBytes: Int64 { statistics?.sizeOnDisk ?? 0 }
    /// Denominator used in the UI: aired episodes when known, otherwise all episodes (e.g. an upcoming season).
    var episodeTotalForDisplay: Int { airedCount > 0 ? airedCount : totalEpisodeCount }
    var isComplete: Bool { episodeTotalForDisplay > 0 && episodeFileCount >= episodeTotalForDisplay }
}

/// Alternate title a server knows a library item by (Sonarr/Radarr `alternateTitles`).
struct ArrAlternateTitle: Codable, Hashable, Sendable {
    let title: String?
}

struct SonarrLibrarySeries: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let tvdbId: Int?
    let title: String
    let year: Int?
    let status: String?
    let monitored: Bool?
    let path: String?
    let seasons: [SonarrLibrarySeason]?
    let statistics: SonarrLibraryStatistics?
    /// Other titles Sonarr knows the show by (if the server reports them).
    var originalTitle: String? = nil
    var alternateTitles: [ArrAlternateTitle]? = nil

    var displayTitle: String {
        if let year { return "\(title) (\(year))" }
        return title
    }

    var sizeBytes: Int64 {
        statistics?.sizeOnDisk ?? allSeasons.reduce(0) { $0 + $1.sizeBytes }
    }

    var allSeasons: [SonarrLibrarySeason] {
        (seasons ?? []).sorted { $0.seasonNumber < $1.seasonNumber }
    }

    /// Seasons shown in the UI: numbered seasons plus Specials only when Specials have files/counts.
    var visibleSeasons: [SonarrLibrarySeason] {
        allSeasons.filter { $0.seasonNumber > 0 || $0.episodeFileCount > 0 || $0.totalEpisodeCount > 0 }
    }

    var downloadedEpisodes: Int {
        statistics?.episodeFileCount ?? allSeasons.reduce(0) { $0 + $1.episodeFileCount }
    }

    var airedEpisodes: Int {
        if let aired = statistics?.episodeCount, aired > 0 { return aired }
        return allSeasons.reduce(0) { $0 + $1.episodeTotalForDisplay }
    }

    var isComplete: Bool { airedEpisodes > 0 && downloadedEpisodes >= airedEpisodes }
}

struct RadarrLibraryMovie: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let tmdbId: Int?
    let imdbId: String?
    let title: String
    let year: Int?
    let hasFile: Bool?
    let movieFileId: Int?
    let monitored: Bool?
    let status: String?
    let sizeOnDisk: Int64?
    let path: String?
    /// Other titles Radarr knows the movie by (original title, TMDB alternate titles).
    var originalTitle: String? = nil
    var alternateTitles: [ArrAlternateTitle]? = nil

    var displayTitle: String {
        if let year { return "\(title) (\(year))" }
        return title
    }

    var isDownloaded: Bool { hasFile ?? ((movieFileId ?? 0) > 0) }
    var isMonitored: Bool { monitored ?? false }
    var sizeBytes: Int64 { sizeOnDisk ?? 0 }
}

/// Library record for the resolved candidate: a Sonarr series or a Radarr movie.
enum LibraryItemStatus: Sendable {
    case series(SonarrLibrarySeries)
    case movie(RadarrLibraryMovie)

    var libraryID: Int {
        switch self {
        case .series(let series): return series.id
        case .movie(let movie): return movie.id
        }
    }

    var service: ArrService {
        switch self {
        case .series: return .sonarr
        case .movie: return .radarr
        }
    }

    var displayTitle: String {
        switch self {
        case .series(let series): return series.displayTitle
        case .movie(let movie): return movie.displayTitle
        }
    }
}

/// Navigation route for the "On Your Server" drill-down screen.
struct ServerDetailRoute: Hashable, Sendable {
    let service: ArrService
    let libraryID: Int
    let title: String
}

// MARK: - Server file details (Sonarr episodes / episode files, Radarr movie files)

struct ArrQualityName: Decodable, Hashable, Sendable {
    let name: String?
}

struct ArrFileQuality: Decodable, Hashable, Sendable {
    let quality: ArrQualityName?
}

/// Common shape of Sonarr's `mediaInfo` and Radarr's `mediaInfo` objects.
struct ArrMediaInfo: Decodable, Hashable, Sendable {
    let videoCodec: String?
    let audioCodec: String?
    let audioChannels: Double?
    let audioLanguages: String?
    let subtitles: String?
    let videoDynamicRangeType: String?
    let videoBitDepth: Int?
    let runTime: String?
}

struct SonarrEpisode: Decodable, Hashable, Identifiable, Sendable {
    let id: Int
    let seasonNumber: Int
    let episodeNumber: Int
    let title: String?
    let airDateUtc: String?
    let overview: String?
    let hasFile: Bool?
    let monitored: Bool?
    let episodeFileId: Int?

    var isDownloaded: Bool { hasFile ?? ((episodeFileId ?? 0) > 0) }
    var isMonitored: Bool { monitored ?? false }
    var displayCode: String { String(format: "S%02dE%02d", seasonNumber, episodeNumber) }
    var displayTitle: String {
        if let title, !title.isEmpty { return title }
        return "Episode \(episodeNumber)"
    }
}

struct SonarrEpisodeFile: Decodable, Hashable, Identifiable, Sendable {
    let id: Int
    let seriesId: Int?
    let seasonNumber: Int?
    let relativePath: String?
    let path: String?
    let size: Int64?
    let dateAdded: String?
    let releaseGroup: String?
    let sceneName: String?
    let quality: ArrFileQuality?
    let mediaInfo: ArrMediaInfo?

    var qualityName: String? { quality?.quality?.name }
}

struct RadarrMovieFile: Decodable, Hashable, Identifiable, Sendable {
    let id: Int
    let movieId: Int?
    let relativePath: String?
    let path: String?
    let size: Int64?
    let dateAdded: String?
    let releaseGroup: String?
    let edition: String?
    let sceneName: String?
    let quality: ArrFileQuality?
    let mediaInfo: ArrMediaInfo?

    var qualityName: String? { quality?.quality?.name }
}

struct SonarrServerDetails: Sendable {
    let episodes: [SonarrEpisode]
    let files: [SonarrEpisodeFile]
}

/// Parses the ISO-8601 timestamps Sonarr/Radarr use (`airDateUtc`, `dateAdded`) for display.
enum ArrDateFormat {
    static func parse(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    static func shortDate(_ value: String?) -> String? {
        guard let date = parse(value) else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    /// `yyyy-MM-dd` in the device's timezone, for the *arr calendar API's `start`/`end` params.
    static func apiDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// Release dates come from Radarr as date-only values ("2026-12-25T00:00:00Z"). Treat the
    /// calendar day as written instead of converting the UTC instant, which could shift a day.
    static func localDay(fromAPIDateString value: String?, calendar: Calendar = .current) -> Date? {
        guard let value, value.count >= 10 else { return nil }
        let parts = value.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        return calendar.date(from: components)
    }
}

// MARK: - Queue (Sonarr / Radarr /api/v3/queue/details)

struct QueueMediaRef: Decodable, Sendable {
    let title: String?
    let year: Int?
}

struct QueueEpisodeRef: Decodable, Sendable {
    let seasonNumber: Int?
    let episodeNumber: Int?
    let title: String?
}

struct ArrQueueRecord: Decodable, Sendable, Identifiable {
    let id: Int
    let title: String?
    let status: String?
    let trackedDownloadStatus: String?
    let trackedDownloadState: String?
    let errorMessage: String?
    let downloadClient: String?
    let indexer: String?
    let protocolName: String?
    let size: Int64?
    let sizeleft: Int64?
    let timeleft: String?
    let estimatedCompletionTime: String?
    let added: String?
    let seriesId: Int?
    let movieId: Int?
    let episodeId: Int?
    let seasonNumber: Int?
    let series: QueueMediaRef?
    let movie: QueueMediaRef?
    let episode: QueueEpisodeRef?
    let quality: ArrFileQuality?

    private enum CodingKeys: String, CodingKey {
        case id, title, status, trackedDownloadStatus, trackedDownloadState, errorMessage
        case downloadClient, indexer
        case protocolName = "protocol"
        case size, sizeleft, timeleft, estimatedCompletionTime, added
        case seriesId, movieId, episodeId, seasonNumber, series, movie, episode, quality
    }
}

enum QueueStatusStyle: Sendable {
    case downloading
    case queued
    case done
    case failed
    case warning
}

/// One active download in Sonarr's or Radarr's queue, with presentation helpers.
struct QueueItem: Identifiable, Sendable {
    let id: String
    let service: ArrService
    let record: ArrQueueRecord

    var displayTitle: String {
        if let name = mediaTitle, !name.isEmpty { return name }
        if let title = record.title, !title.isEmpty { return title }
        return "Untitled"
    }

    var displayTitleWithYear: String {
        if let year { return "\(displayTitle) (\(year))" }
        return displayTitle
    }

    private var mediaTitle: String? {
        switch service {
        case .sonarr: return record.series?.title
        case .radarr: return record.movie?.title
        }
    }

    private var year: Int? {
        switch service {
        case .sonarr: return record.series?.year
        case .radarr: return record.movie?.year
        }
    }

    var episodeLine: String? {
        guard service == .sonarr, let episode = record.episode else { return nil }
        let season = episode.seasonNumber ?? record.seasonNumber
        guard let season, let number = episode.episodeNumber else { return nil }
        let code = String(format: "S%02dE%02d", season, number)
        if let title = episode.title, !title.isEmpty {
            return "\(code) · \(title)"
        }
        return code
    }

    /// The release name, when it differs from the show/movie title.
    var releaseTitle: String? {
        guard let title = record.title, !title.isEmpty, title != displayTitle else { return nil }
        return title
    }

    var progress: Double? {
        guard let total = record.size, total > 0 else { return nil }
        let left = record.sizeleft ?? 0
        return min(1, max(0, Double(total - left) / Double(total)))
    }

    var progressPercentText: String? {
        progress.map { "\(Int(($0 * 100).rounded()))%" }
    }

    var leftText: String? {
        let left = record.sizeleft ?? 0
        guard left > 0, let total = record.size, total > 0 else { return nil }
        return "\(LibraryFormat.bytes(left)) left"
    }

    var etaText: String? {
        guard let raw = record.timeleft, !raw.isEmpty, raw != "00:00:00" else { return nil }
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let hours = parts[0], minutes = parts[1], seconds = parts[2]
        if hours > 0 { return "\(hours)h \(minutes)m left" }
        if minutes > 0 { return "\(minutes) min left" }
        if seconds > 0 { return "\(seconds)s left" }
        return nil
    }

    var clientLine: String? {
        let parts = [record.downloadClient, record.indexer]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "45% · 1.2 GB left · 14 min left"
    var statsLine: String? {
        var parts: [String] = []
        if let percent = progressPercentText { parts.append(percent) }
        if let left = leftText { parts.append(left) }
        if let eta = etaText { parts.append(eta) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var errorText: String? {
        guard let message = record.errorMessage, !message.isEmpty else { return nil }
        return message
    }

    var statusDisplay: (label: String, style: QueueStatusStyle) {
        let raw = (record.status ?? "").lowercased()
        let state = (record.trackedDownloadState ?? "").lowercased()
        switch raw {
        case "downloading":
            return ("Downloading", .downloading)
        case "queued":
            return ("Queued", .queued)
        case "completed":
            if state == "importpending" || state == "importing" { return ("Importing", .downloading) }
            if state == "imported" { return ("Imported", .done) }
            return ("Completed", .done)
        case "failed":
            return ("Failed", .failed)
        case "delay":
            return ("Delayed", .warning)
        case "downloadclientunavailable":
            return ("Client unavailable", .failed)
        default:
            return (raw.isEmpty ? "Queued" : raw.capitalized, .queued)
        }
    }

    var sortRank: Int {
        switch statusDisplay.style {
        case .downloading: return 0
        case .queued, .warning: return 1
        case .done: return 2
        case .failed: return 3
        }
    }
}

// MARK: - Calendar (Sonarr episodes / Radarr movie releases)

struct RadarrCalendarMovie: Decodable, Sendable, Identifiable {
    let id: Int
    let title: String
    let year: Int?
    let tmdbId: Int?
    let monitored: Bool?
    let hasFile: Bool?
    let status: String?
    let inCinemas: String?
    let digitalRelease: String?
    let physicalRelease: String?
}

struct SonarrCalendarEpisode: Decodable, Sendable, Identifiable {
    let id: Int
    let seriesId: Int?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let title: String?
    let airDateUtc: String?
    let hasFile: Bool?
    let monitored: Bool?
    let series: QueueMediaRef?
}

/// Unified upcoming-release entry for the Schedule list (TV episodes and movie releases).
struct ScheduleEvent: Identifiable, Sendable {
    enum Kind: Sendable {
        case tvEpisode(seriesTitle: String, seasonNumber: Int, episodeNumber: Int, title: String, hasFile: Bool)
        case movieRelease(title: String, year: Int?, releaseLabel: String)
    }

    let id: String
    let service: ArrService
    let date: Date
    let kind: Kind
}

enum ScheduleBuilder {
    static func events(fromEpisodes episodes: [SonarrCalendarEpisode], start: Date, end: Date, calendar: Calendar = .current) -> [ScheduleEvent] {
        let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: end) ?? end
        return episodes.compactMap { episode in
            guard let date = ArrDateFormat.parse(episode.airDateUtc), date >= start, date < exclusiveEnd else { return nil }
            let seriesTitle = episode.series?.title ?? "TV show"
            let season = episode.seasonNumber ?? 0
            let number = episode.episodeNumber ?? 0
            return ScheduleEvent(
                id: "tv-\(episode.id)",
                service: .sonarr,
                date: date,
                kind: .tvEpisode(
                    seriesTitle: seriesTitle,
                    seasonNumber: season,
                    episodeNumber: number,
                    title: episode.title ?? "Episode \(number)",
                    hasFile: episode.hasFile ?? false
                )
            )
        }
    }

    static func events(fromMovies movies: [RadarrCalendarMovie], start: Date, end: Date, calendar: Calendar = .current) -> [ScheduleEvent] {
        let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: end) ?? end
        var events: [ScheduleEvent] = []
        for movie in movies {
            let dates: [(label: String, raw: String?)] = [
                ("Digital", movie.digitalRelease),
                ("In Cinemas", movie.inCinemas),
                ("Physical", movie.physicalRelease)
            ]
            for entry in dates {
                guard let date = ArrDateFormat.localDay(fromAPIDateString: entry.raw, calendar: calendar),
                      date >= start, date < exclusiveEnd
                else { continue }
                events.append(
                    ScheduleEvent(
                        id: "movie-\(movie.id)-\(entry.label)",
                        service: .radarr,
                        date: date,
                        kind: .movieRelease(title: movie.title, year: movie.year, releaseLabel: entry.label)
                    )
                )
            }
        }
        return events
    }
}

enum ArrAddDefaults: Sendable {
    case sonarr(qualityProfileId: Int, rootFolderPath: String, monitor: SonarrMonitor, searchMissing: Bool)
    case radarr(qualityProfileId: Int, rootFolderPath: String, availability: RadarrAvailability, searchOnAdd: Bool)
}

/// What the user asked to add, keyed by RT's media path ("/m/inception", "/tv/severance").
struct AddRequest: Hashable, Sendable {
    let mediaURL: String
    let title: String
    let year: Int?
    let kind: RTMediaKind

    init(mediaURL: String, title: String, year: Int?, kind: RTMediaKind) {
        self.mediaURL = mediaURL
        self.title = title
        self.year = year
        self.kind = kind
    }

    init(item: RTBrowseItem) {
        self.init(mediaURL: item.mediaUrl, title: item.title, year: item.year, kind: item.kind)
    }

    init(detail: RTMediaDetail) {
        self.init(mediaURL: detail.path, title: detail.title, year: detail.year, kind: detail.kind)
    }

    var service: ArrService { kind == .movie ? .radarr : .sonarr }
}

func jsonInt(_ value: Any?) -> Int? {
    if let int = value as? Int { return int }
    if let number = value as? NSNumber { return number.intValue }
    if let string = value as? String { return Int(string.trimmingCharacters(in: .whitespacesAndNewlines)) }
    return nil
}
