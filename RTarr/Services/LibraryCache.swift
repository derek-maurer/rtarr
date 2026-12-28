import Foundation

/// Everything the app keeps on disk about the servers' libraries, so list checkmarks appear
/// instantly on launch (and offline) without waiting for a Sonarr/Radarr refresh.
struct LibraryCacheSnapshot: Codable, Sendable, Equatable {
    var sonarr: [SonarrLibrarySeries] = []
    var radarr: [RadarrLibraryMovie] = []
    var sonarrSyncedAt: Date?
    var radarrSyncedAt: Date?
    /// Learned RT-title → library-item mappings from lookups, for titles whose RT name doesn't
    /// match the server's title (e.g. RT "Harry Potter and the Philosopher's Stone" → Sonarr "Harry Potter").
    var aliases: [LibraryAlias]? = nil
}

/// A remembered mapping from a normalized RT title (+ the RT year it was resolved with) to a
/// Sonarr series id or Radarr movie id that was confirmed on the server via a lookup.
struct LibraryAlias: Codable, Hashable, Sendable {
    let titleKey: String
    let kind: RTMediaKind
    let rtYear: Int?
    let libraryID: Int
}

/// Small JSON file in Application Support (`RTarr/library-cache.json`).
enum LibraryCache {
    private static var defaultDirectory: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RTarr", isDirectory: true)
    }

    private static func fileURL(in directory: URL?) -> URL {
        (directory ?? defaultDirectory).appendingPathComponent("library-cache.json")
    }

    static func load(from directory: URL? = nil) -> LibraryCacheSnapshot? {
        guard let data = try? Data(contentsOf: fileURL(in: directory)) else { return nil }
        return try? JSONDecoder().decode(LibraryCacheSnapshot.self, from: data)
    }

    static func save(_ snapshot: LibraryCacheSnapshot, to directory: URL? = nil) {
        let target = fileURL(in: directory)
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: target, options: .atomic)
        } catch {
            // Best effort: a failed write just means the next launch re-syncs from the servers.
        }
    }

    static func clear(directory: URL? = nil) {
        try? FileManager.default.removeItem(at: fileURL(in: directory))
    }
}

/// Pre-indexed view of the library cache: normalized titles → entries, plus learned aliases.
///
/// Built once per library/alias change so matching a row is a couple of dictionary lookups.
/// (Earlier each match re-normalized every library title — with 500+ movies and alternate titles
/// and the "New only" filter calling it for every row on every body pass, that froze the UI.)
struct LibraryIndex: Sendable {
    private let sonarrByID: [Int: SonarrLibrarySeries]
    private let radarrByID: [Int: RadarrLibraryMovie]
    private let moviePrimary: [String: [RadarrLibraryMovie]]
    private let movieSecondary: [String: [RadarrLibraryMovie]]
    private let seriesPrimary: [String: [SonarrLibrarySeries]]
    private let seriesSecondary: [String: [SonarrLibrarySeries]]
    private let aliases: [String: [LibraryAlias]]

    init(sonarr: [SonarrLibrarySeries] = [], radarr: [RadarrLibraryMovie] = [], aliases: [LibraryAlias] = []) {
        sonarrByID = Dictionary(sonarr.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        radarrByID = Dictionary(radarr.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var moviePrimary: [String: [RadarrLibraryMovie]] = [:]
        var movieSecondary: [String: [RadarrLibraryMovie]] = [:]
        for movie in radarr {
            let key = MatchResolver.normalize(movie.title)
            if !key.isEmpty {
                moviePrimary[key, default: []].append(movie)
            }
            for name in Self.secondaryNames(
                originalTitle: movie.originalTitle,
                alternateTitles: movie.alternateTitles,
                excluding: key
            ) {
                movieSecondary[name, default: []].append(movie)
            }
        }
        self.moviePrimary = moviePrimary
        self.movieSecondary = movieSecondary

        var seriesPrimary: [String: [SonarrLibrarySeries]] = [:]
        var seriesSecondary: [String: [SonarrLibrarySeries]] = [:]
        for series in sonarr {
            let key = MatchResolver.normalize(series.title)
            if !key.isEmpty {
                seriesPrimary[key, default: []].append(series)
            }
            for name in Self.secondaryNames(
                originalTitle: series.originalTitle,
                alternateTitles: series.alternateTitles,
                excluding: key
            ) {
                seriesSecondary[name, default: []].append(series)
            }
        }
        self.seriesPrimary = seriesPrimary
        self.seriesSecondary = seriesSecondary

        var aliasMap: [String: [LibraryAlias]] = [:]
        for alias in aliases {
            aliasMap[Self.aliasKey(titleKey: alias.titleKey, kind: alias.kind), default: []].append(alias)
        }
        self.aliases = aliasMap
    }

    /// Matches a Rotten Tomatoes title (which has no external ids) to a library entry.
    ///
    /// - A learned alias (from a previous lookup that resolved the title to a library item) wins
    ///   when its year is compatible — this covers RT and server titles that simply differ.
    /// - Otherwise the RT title (normalized) is matched against the entry's title, original title
    ///   and alternate titles. Primary-title matches are preferred over alternate-title matches.
    ///   A single match is taken even if the year differs — RT release labels are often
    ///   streaming/re-release dates, not the original year.
    /// - Several same-title entries (remakes, US/UK versions) need the RT year to single one out
    ///   within ±1 year; otherwise the app declines to guess and shows no checkmark.
    func match(title: String, year: Int?, kind: RTMediaKind) -> LibraryItemStatus? {
        let key = MatchResolver.normalize(title)
        guard !key.isEmpty else { return nil }

        switch kind {
        case .movie:
            if let id = aliasTarget(key: key, kind: .movie, year: year), let movie = radarrByID[id] {
                return .movie(movie)
            }
            let primary = moviePrimary[key] ?? []
            let pool = primary.isEmpty ? (movieSecondary[key] ?? []) : primary
            return Self.pick(pool, year: year, yearOf: \.year).map { .movie($0) }
        case .tvSeries:
            if let id = aliasTarget(key: key, kind: .tvSeries, year: year), let series = sonarrByID[id] {
                return .series(series)
            }
            let primary = seriesPrimary[key] ?? []
            let pool = primary.isEmpty ? (seriesSecondary[key] ?? []) : primary
            return Self.pick(pool, year: year, yearOf: \.year).map { .series($0) }
        }
    }

    private static func aliasKey(titleKey: String, kind: RTMediaKind) -> String {
        "\(kind.rawValue)|\(titleKey)"
    }

    private static func secondaryNames(
        originalTitle: String?,
        alternateTitles: [ArrAlternateTitle]?,
        excluding primary: String
    ) -> [String] {
        var names = Set<String>()
        if let originalTitle {
            let normalized = MatchResolver.normalize(originalTitle)
            if !normalized.isEmpty { names.insert(normalized) }
        }
        for alternate in alternateTitles ?? [] {
            guard let title = alternate.title else { continue }
            let normalized = MatchResolver.normalize(title)
            if !normalized.isEmpty { names.insert(normalized) }
        }
        names.remove(primary)
        return Array(names)
    }

    /// Resolves a learned alias for this RT title. A known RT year must agree with the year the
    /// alias was learned with (±1), so a remake never inherits its sibling's checkmark; with no
    /// RT year (TV browse rows), the alias is used only when it points at a single item.
    private func aliasTarget(key: String, kind: RTMediaKind, year: Int?) -> Int? {
        let candidates = aliases[Self.aliasKey(titleKey: key, kind: kind)] ?? []
        guard !candidates.isEmpty else { return nil }
        if let year {
            let exactIDs = Set(candidates.filter { $0.rtYear == year }.map(\.libraryID))
            if exactIDs.count == 1 { return exactIDs.first }
            if exactIDs.count > 1 { return nil }
            let closeIDs = Set(candidates.filter { alias in
                alias.rtYear.map { abs($0 - year) <= 1 } ?? false
            }.map(\.libraryID))
            return closeIDs.count == 1 ? closeIDs.first : nil
        }
        let ids = Set(candidates.map(\.libraryID))
        return ids.count == 1 ? ids.first : nil
    }

    private static func pick<T>(_ matches: [T], year: Int?, yearOf: (T) -> Int?) -> T? {
        if matches.count == 1 { return matches[0] }
        guard matches.count > 1, let year else { return nil }
        let close = matches.filter { item in
            yearOf(item).map { abs($0 - year) <= 1 } ?? false
        }
        if close.count == 1 { return close[0] }
        let exact = close.filter { yearOf($0) == year }
        return exact.count == 1 ? exact[0] : nil
    }
}

enum LibraryMatcher {
    /// Convenience wrapper for tests and one-off lookups; AppModel keeps a `LibraryIndex` instead
    /// so views never rebuild the index.
    static func match(
        title: String,
        year: Int?,
        kind: RTMediaKind,
        sonarr: [SonarrLibrarySeries],
        radarr: [RadarrLibraryMovie],
        aliases: [LibraryAlias] = []
    ) -> LibraryItemStatus? {
        LibraryIndex(sonarr: sonarr, radarr: radarr, aliases: aliases).match(title: title, year: year, kind: kind)
    }
}
