import Foundation
import Observation

enum ConnectionState: Equatable, Sendable {
    case notConfigured
    case unknown
    case checking
    case connected(version: String?)
    case failed(String)
}

enum RowAddState: Equatable, Sendable {
    case idle
    case adding
    case added
}

enum MatchResolution: Sendable {
    case matched(ArrCandidate)
    case ambiguous([ArrCandidate])
    case none
    case needsSetup(service: ArrService, message: String)
    case failed(String)
}

struct AddedRecord: Equatable, Sendable {
    let service: ArrService
    let title: String
    let year: Int?
    let externalIDLabel: String
    let profileName: String?
    let rootPath: String?
    let alreadyInLibrary: Bool

    var displayName: String {
        if let year { return "\(title) (\(year))" }
        return title
    }
}

struct PendingChoice: Identifiable {
    let id = UUID()
    let request: AddRequest
    let candidates: [ArrCandidate]
}

struct SnackbarMessage: Identifiable {
    enum Style { case success, error }

    let id = UUID()
    let style: Style
    let title: String
    let detail: String?
    let actionTitle: String?
    let action: (() -> Void)?
}

/// App-wide state: server connections, in-flight adds, added badges, snackbars and the match picker.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable {
        case movies, tv, search, activity, settings
    }

    let settings: SettingsStore
    let rt: RottenTomatoesClient

    var selectedTab: Tab = .movies
    var sonarrConnection: ConnectionState
    var radarrConnection: ConnectionState
    var added: [String: AddedRecord] = [:]
    var adding: Set<String> = []
    var snackbar: SnackbarMessage?
    var pendingChoice: PendingChoice?

    // MARK: - Server library (synced from Sonarr / Radarr)

    private(set) var sonarrLibrary: [SonarrLibrarySeries] = []
    private(set) var radarrLibrary: [RadarrLibraryMovie] = []
    private(set) var sonarrLibrarySyncedAt: Date?
    private(set) var radarrLibrarySyncedAt: Date?
    private(set) var sonarrLibraryError: String?
    private(set) var radarrLibraryError: String?
    /// Remembered RT-title → library-item mappings learned from lookups (persisted with the cache).
    private(set) var libraryAliases: [LibraryAlias] = []
    /// Pre-indexed library + aliases so `rowState`/`libraryMatch` are O(1) per title.
    private(set) var libraryIndex = LibraryIndex()

    // MARK: - Download queue & upcoming schedule

    private(set) var queueItems: [QueueItem] = []
    private(set) var queueUpdatedAt: Date?
    private(set) var queueErrors: [ArrService: String] = [:]

    private(set) var scheduleEvents: [ScheduleEvent] = []
    private(set) var scheduleUpdatedAt: Date?
    private(set) var scheduleErrors: [ArrService: String] = [:]

    /// How many days ahead the Schedule looks.
    static let scheduleWindowDays = 60

    init(settings: SettingsStore, rt: RottenTomatoesClient = RottenTomatoesClient()) {
        self.settings = settings
        self.rt = rt
        self.sonarrConnection = settings.sonarrConfigured ? .unknown : .notConfigured
        self.radarrConnection = settings.radarrConfigured ? .unknown : .notConfigured
        loadCachedLibrary()
    }

    // MARK: - Quality profile choice (per-title override on top of the Settings default)

    private(set) var qualityProfileOverrides: [String: Int] = [:]

    func qualityProfiles(for service: ArrService) -> [ArrQualityProfile] {
        service == .sonarr ? settings.sonarrProfiles : settings.radarrProfiles
    }

    func defaultQualityProfileID(for service: ArrService) -> Int? {
        service == .sonarr ? settings.sonarrQualityProfileId : settings.radarrQualityProfileId
    }

    /// A per-title choice made on the detail screen or in the match picker, falling back to the
    /// default chosen in Settings.
    func effectiveQualityProfileID(for service: ArrService, mediaURL: String) -> Int? {
        let profiles = qualityProfiles(for: service)
        if let override = qualityProfileOverrides[mediaURL], profiles.contains(where: { $0.id == override }) {
            return override
        }
        return defaultQualityProfileID(for: service)
    }

    func effectiveQualityProfileName(for service: ArrService, mediaURL: String) -> String? {
        guard let id = effectiveQualityProfileID(for: service, mediaURL: mediaURL) else { return nil }
        if let match = qualityProfiles(for: service).first(where: { $0.id == id }) {
            return match.name
        }
        return service == .sonarr ? settings.sonarrQualityProfileName : settings.radarrQualityProfileName
    }

    func setQualityProfileOverride(_ profileID: Int, for mediaURL: String) {
        qualityProfileOverrides[mediaURL] = profileID
    }

    // MARK: - Row state (local only — no network)

    func rowState(for item: RTBrowseItem) -> RowAddState {
        rowState(mediaURL: item.mediaUrl, title: item.title, year: item.year, kind: item.kind)
    }

    func rowState(for result: RTSearchResult) -> RowAddState {
        rowState(mediaURL: result.path, title: result.title, year: result.year, kind: result.kind)
    }

    private func rowState(mediaURL: String, title: String, year: Int?, kind: RTMediaKind) -> RowAddState {
        if added[mediaURL] != nil { return .added }
        if adding.contains(mediaURL) { return .adding }
        if libraryMatch(title: title, year: year, kind: kind) != nil { return .added }
        return .idle
    }

    /// Local match against the synced/cached server libraries. Used for row checkmarks and to
    /// open already-added titles straight into the "In library" state without a lookup request.
    func libraryMatch(title: String, year: Int?, kind: RTMediaKind) -> LibraryItemStatus? {
        libraryIndex.match(title: title, year: year, kind: kind)
    }

    /// True when an ambiguous lookup's top candidate is already in the library and nothing about
    /// the years argues against it: an exact-title match, or years agreeing within a release-year
    /// window. Keeps a same-name remake (e.g. "Dune" 2021 for an RT 2026 title) from being
    /// mistaken for the title the user is looking at.
    func isConfidentLibraryMatch(_ candidate: ArrCandidate, request: AddRequest) -> Bool {
        guard candidate.libraryID != nil else { return false }
        if let rtYear = request.year, let candidateYear = candidate.year {
            return abs(rtYear - candidateYear) <= 1
        }
        return MatchResolver.normalize(candidate.title) == MatchResolver.normalize(request.title)
    }

    /// Stores (and persists) the mapping from the RT title to a library item confirmed by a lookup,
    /// so list rows show ✓ immediately and the detail screen can skip future lookups even when the
    /// RT title and the Sonarr/Radarr title differ (e.g. "Harry Potter and the Philosopher's Stone"
    /// on RT vs "Harry Potter" in Sonarr).
    private func rememberLibraryAlias(title: String, kind: RTMediaKind, year: Int?, libraryID: Int) {
        let key = MatchResolver.normalize(title)
        guard !key.isEmpty else { return }
        let exists: Bool
        switch kind {
        case .tvSeries: exists = sonarrLibrary.contains { $0.id == libraryID }
        case .movie: exists = radarrLibrary.contains { $0.id == libraryID }
        }
        guard exists else { return }
        if let index = libraryAliases.firstIndex(where: { $0.titleKey == key && $0.kind == kind && $0.rtYear == year }) {
            guard libraryAliases[index].libraryID != libraryID else { return }
            libraryAliases[index] = LibraryAlias(titleKey: key, kind: kind, rtYear: year, libraryID: libraryID)
        } else {
            libraryAliases.append(LibraryAlias(titleKey: key, kind: kind, rtYear: year, libraryID: libraryID))
        }
        persistLibraryCache()
    }

    /// Builds a candidate from the cached library for an already-added RT title. Lets the detail
    /// screen show "Already in Sonarr/Radarr" + the server card with zero Sonarr/Radarr requests.
    func libraryCandidate(for request: AddRequest) -> ArrCandidate? {
        guard let status = libraryMatch(title: request.title, year: request.year, kind: request.kind) else {
            return nil
        }
        switch status {
        case .series(let series):
            let label = "TVDB \(series.tvdbId.map(String.init) ?? "—")"
            return ArrCandidate(
                id: "sonarr-library-\(series.id)",
                service: .sonarr,
                title: series.title,
                year: series.year,
                externalID: series.tvdbId,
                externalIDLabel: label,
                overview: nil,
                libraryID: series.id,
                raw: [:]
            )
        case .movie(let movie):
            let label = "TMDB \(movie.tmdbId.map(String.init) ?? "—")"
            return ArrCandidate(
                id: "radarr-library-\(movie.id)",
                service: .radarr,
                title: movie.title,
                year: movie.year,
                externalID: movie.tmdbId,
                externalIDLabel: label,
                overview: nil,
                libraryID: movie.id,
                raw: [:]
            )
        }
    }

    // MARK: - Connections

    func connectionState(for service: ArrService) -> ConnectionState {
        service == .sonarr ? sonarrConnection : radarrConnection
    }

    func isConfigured(_ service: ArrService) -> Bool {
        service == .sonarr ? settings.sonarrConfigured : settings.radarrConfigured
    }

    private func setConnection(_ state: ConnectionState, for service: ArrService) {
        switch service {
        case .sonarr: sonarrConnection = state
        case .radarr: radarrConnection = state
        }
    }

    /// Called when the URL or API key field changes: the previous connection result and library are stale.
    func configDidChange(_ service: ArrService) {
        setConnection(isConfigured(service) ? .unknown : .notConfigured, for: service)
        clearLibrary(service)
    }

    private func clearLibrary(_ service: ArrService) {
        switch service {
        case .sonarr:
            sonarrLibrary = []
            sonarrLibrarySyncedAt = nil
            sonarrLibraryError = nil
        case .radarr:
            radarrLibrary = []
            radarrLibrarySyncedAt = nil
            radarrLibraryError = nil
        }
        persistLibraryCache()
    }

    // MARK: - Library disk cache

    /// Loads the last synced libraries so list checkmarks are right from the first frame
    /// (and while offline), before the background refresh runs.
    private func loadCachedLibrary() {
        guard settings.sonarrConfigured || settings.radarrConfigured, let cached = LibraryCache.load() else { return }
        if settings.sonarrConfigured {
            sonarrLibrary = cached.sonarr
            sonarrLibrarySyncedAt = cached.sonarrSyncedAt
        }
        if settings.radarrConfigured {
            radarrLibrary = cached.radarr
            radarrLibrarySyncedAt = cached.radarrSyncedAt
        }
        libraryAliases = cached.aliases ?? []
        rebuildLibraryIndex()
    }

    private func rebuildLibraryIndex() {
        libraryIndex = LibraryIndex(sonarr: sonarrLibrary, radarr: radarrLibrary, aliases: libraryAliases)
    }

    private func persistLibraryCache() {
        let sonarr = settings.sonarrConfigured ? sonarrLibrary : []
        let radarr = settings.radarrConfigured ? radarrLibrary : []
        // Drop aliases whose library item or service is gone.
        libraryAliases = libraryAliases.filter { alias in
            switch alias.kind {
            case .movie: return radarr.contains { $0.id == alias.libraryID }
            case .tvSeries: return sonarr.contains { $0.id == alias.libraryID }
            }
        }
        let snapshot = LibraryCacheSnapshot(
            sonarr: sonarr,
            radarr: radarr,
            sonarrSyncedAt: settings.sonarrConfigured ? sonarrLibrarySyncedAt : nil,
            radarrSyncedAt: settings.radarrConfigured ? radarrLibrarySyncedAt : nil,
            aliases: libraryAliases.isEmpty ? nil : libraryAliases
        )
        LibraryCache.save(snapshot)
        rebuildLibraryIndex()
    }

    /// On launch / settings appearance, test any configured server we haven't checked yet.
    func refreshConnections() async {
        for service in ArrService.allCases {
            switch connectionState(for: service) {
            case .unknown:
                await testConnection(service)
            case .connected, .failed:
                if !isConfigured(service) { setConnection(.notConfigured, for: service) }
            case .notConfigured:
                if isConfigured(service) {
                    setConnection(.unknown, for: service)
                    await testConnection(service)
                }
            case .checking:
                break
            }
        }
    }

    /// GET /api/v3/system/status (version check), then refresh profiles and root folders for the pickers.
    func testConnection(_ service: ArrService) async {
        guard let client = makeClient(service) else {
            setConnection(.notConfigured, for: service)
            return
        }
        setConnection(.checking, for: service)
        do {
            let status = try await client.systemStatus()
            let profiles = try await client.qualityProfiles()
            let folders = try await client.rootFolders()
            switch service {
            case .sonarr:
                settings.setSonarrProfiles(profiles)
                settings.setSonarrRootFolders(folders)
            case .radarr:
                settings.setRadarrProfiles(profiles)
                settings.setRadarrRootFolders(folders)
            }
            setConnection(.connected(version: status.version), for: service)
            // Pull the library right away so already-added titles and download progress are known.
            await refreshLibrary(service)
        } catch is CancellationError {
            setConnection(.unknown, for: service)
        } catch {
            setConnection(.failed(Self.describe(error)), for: service)
        }
    }

    private func makeClient(_ service: ArrService) -> ArrClient? {
        switch service {
        case .sonarr:
            return ArrClient(service: .sonarr, baseURL: settings.sonarrBaseURL, apiKey: settings.sonarrAPIKey)
        case .radarr:
            return ArrClient(service: .radarr, baseURL: settings.radarrBaseURL, apiKey: settings.radarrAPIKey)
        }
    }

    private func addDefaults(for service: ArrService, mediaURL: String) -> ArrAddDefaults? {
        let profile = effectiveQualityProfileID(for: service, mediaURL: mediaURL)
        switch service {
        case .sonarr:
            guard let profile,
                  let root = settings.sonarrRootFolderPath, !root.isEmpty
            else { return nil }
            return .sonarr(
                qualityProfileId: profile,
                rootFolderPath: root,
                monitor: settings.sonarrMonitor,
                searchMissing: settings.sonarrSearchMissing
            )
        case .radarr:
            guard let profile,
                  let root = settings.radarrRootFolderPath, !root.isEmpty
            else { return nil }
            return .radarr(
                qualityProfileId: profile,
                rootFolderPath: root,
                availability: settings.radarrAvailability,
                searchOnAdd: settings.radarrSearchOnAdd
            )
        }
    }

    // MARK: - Library sync

    /// GET /api/v3/series (Sonarr) or /api/v3/movie (Radarr): what is already added and downloaded.
    func refreshLibrary(_ service: ArrService) async {
        guard let client = makeClient(service) else {
            clearLibrary(service)
            return
        }
        do {
            switch service {
            case .sonarr:
                let series = try await client.sonarrLibrary()
                sonarrLibrary = series
                sonarrLibrarySyncedAt = Date()
                sonarrLibraryError = nil
            case .radarr:
                let movies = try await client.radarrLibrary()
                radarrLibrary = movies
                radarrLibrarySyncedAt = Date()
                radarrLibraryError = nil
            }
            persistLibraryCache()
        } catch is CancellationError {
            return
        } catch {
            let message = Self.describe(error)
            switch service {
            case .sonarr: sonarrLibraryError = message
            case .radarr: radarrLibraryError = message
            }
        }
    }

    func refreshLibraries() async {
        for service in ArrService.allCases where isConfigured(service) {
            await refreshLibrary(service)
        }
    }

    /// Fills `libraryID` on lookup candidates using the synced library, so an item already in
    /// Sonarr/Radarr is recognised even when the lookup response doesn't include its library id.
    private func enrichWithLibrary(_ candidates: [ArrCandidate]) -> [ArrCandidate] {
        candidates.map { candidate in
            guard candidate.libraryID == nil else { return candidate }
            switch candidate.service {
            case .sonarr:
                if let externalID = candidate.externalID,
                   let series = sonarrLibrary.first(where: { $0.tvdbId == externalID }) {
                    return candidate.withLibraryID(series.id)
                }
            case .radarr:
                if let externalID = candidate.externalID,
                   let movie = radarrLibrary.first(where: { $0.tmdbId == externalID }) {
                    return candidate.withLibraryID(movie.id)
                }
            }
            return candidate
        }
    }

    func librarySeries(for candidate: ArrCandidate) -> SonarrLibrarySeries? {
        guard candidate.service == .sonarr else { return nil }
        if let externalID = candidate.externalID,
           let match = sonarrLibrary.first(where: { $0.tvdbId == externalID }) {
            return match
        }
        if let libraryID = candidate.libraryID,
           let match = sonarrLibrary.first(where: { $0.id == libraryID }) {
            return match
        }
        return nil
    }

    func libraryMovie(for candidate: ArrCandidate) -> RadarrLibraryMovie? {
        guard candidate.service == .radarr else { return nil }
        if let externalID = candidate.externalID,
           let match = radarrLibrary.first(where: { $0.tmdbId == externalID }) {
            return match
        }
        if let libraryID = candidate.libraryID,
           let match = radarrLibrary.first(where: { $0.id == libraryID }) {
            return match
        }
        return nil
    }

    /// Library record (with download state) for the title a candidate resolves to, if it's on the server.
    func libraryStatus(for candidate: ArrCandidate) -> LibraryItemStatus? {
        switch candidate.service {
        case .sonarr:
            return librarySeries(for: candidate).map { .series($0) }
        case .radarr:
            return libraryMovie(for: candidate).map { .movie($0) }
        }
    }

    // MARK: - File-level server details (drill-down screen)

    func loadSonarrDetails(seriesID: Int) async throws -> SonarrServerDetails {
        guard let client = makeClient(.sonarr) else { throw ArrError.notConfigured(.sonarr) }
        async let episodes = client.sonarrEpisodes(seriesId: seriesID)
        async let files = client.sonarrEpisodeFiles(seriesId: seriesID)
        return try await SonarrServerDetails(episodes: episodes, files: files)
    }

    func loadRadarrFiles(movieID: Int) async throws -> [RadarrMovieFile] {
        guard let client = makeClient(.radarr) else { throw ArrError.notConfigured(.radarr) }
        return try await client.radarrMovieFiles(movieId: movieID)
    }

    // MARK: - Queue & schedule sync

    /// Fetches the Sonarr + Radarr download queues (`GET /api/v3/queue/details`).
    func refreshQueue() async {
        var items: [QueueItem] = []
        var errors: [ArrService: String] = [:]
        for service in ArrService.allCases where isConfigured(service) {
            guard let client = makeClient(service) else { continue }
            do {
                let records = try await client.queueDetails()
                items.append(contentsOf: records.map {
                    QueueItem(id: "\(service.rawValue)-\($0.id)", service: service, record: $0)
                })
            } catch is CancellationError {
                return
            } catch {
                errors[service] = Self.describe(error)
            }
        }
        queueItems = items.sorted { lhs, rhs in
            if lhs.sortRank != rhs.sortRank { return lhs.sortRank < rhs.sortRank }
            return lhs.id < rhs.id
        }
        queueErrors = errors
        queueUpdatedAt = Date()
    }

    /// Fetches the next 60 days of TV episodes (Sonarr calendar) and movie releases (Radarr calendar).
    func refreshSchedule() async {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: Self.scheduleWindowDays, to: start) ?? start
        let startString = ArrDateFormat.apiDate(start)
        let endString = ArrDateFormat.apiDate(end)

        var events: [ScheduleEvent] = []
        var errors: [ArrService: String] = [:]
        for service in ArrService.allCases where isConfigured(service) {
            guard let client = makeClient(service) else { continue }
            do {
                switch service {
                case .sonarr:
                    let episodes = try await client.sonarrCalendar(start: startString, end: endString)
                    events.append(contentsOf: ScheduleBuilder.events(fromEpisodes: episodes, start: start, end: end))
                case .radarr:
                    let movies = try await client.radarrCalendar(start: startString, end: endString)
                    events.append(contentsOf: ScheduleBuilder.events(fromMovies: movies, start: start, end: end))
                }
            } catch is CancellationError {
                return
            } catch {
                errors[service] = Self.describe(error)
            }
        }
        scheduleEvents = events.sorted { $0.date < $1.date }
        scheduleErrors = errors
        scheduleUpdatedAt = Date()
    }

    // MARK: - Matching

    func resolve(_ request: AddRequest) async -> MatchResolution {
        let service = request.service
        guard let client = makeClient(service) else {
            return .needsSetup(service: service, message: "Connect \(service.displayName) in Settings to enable one-tap add.")
        }
        guard addDefaults(for: service, mediaURL: request.mediaURL) != nil else {
            return .needsSetup(service: service, message: "Choose a quality profile and root folder in Settings to enable one-tap add.")
        }
        do {
            let term = MatchResolver.lookupTerm(title: request.title, year: request.year)
            let candidates = enrichWithLibrary(try await client.lookup(term: term))
            switch MatchResolver.decide(title: request.title, year: request.year, candidates: candidates) {
            case .matched(let candidate):
                return .matched(candidate)
            case .ambiguous(let list):
                return .ambiguous(list)
            case .none:
                return .none
            }
        } catch is CancellationError {
            return .failed("The lookup was cancelled.")
        } catch {
            return .failed(Self.describe(error))
        }
    }

    // MARK: - Adding

    func quickAdd(_ request: AddRequest) {
        Task { await add(request) }
    }

    /// One-tap add: lookup → match → POST. Ambiguous lookups open the match picker instead.
    func add(_ request: AddRequest) async {
        let key = request.mediaURL
        guard added[key] == nil, !adding.contains(key), pendingChoice == nil else { return }
        adding.insert(key)

        let resolution = await resolve(request)
        switch resolution {
        case .matched(let candidate):
            await performAdd(candidate, request: request)
        case .ambiguous(let candidates):
            if let first = candidates.first, isConfidentLibraryMatch(first, request: request) {
                // Already on the server under a slightly different title — no need to make the
                // user pick just to learn it's there.
                await performAdd(first, request: request)
            } else {
                adding.remove(key)
                pendingChoice = PendingChoice(request: request, candidates: candidates)
            }
        case .none:
            adding.remove(key)
            showSnackbar(
                .error,
                title: "No match found",
                detail: "\(request.service.displayName) couldn't find “\(request.title)”."
            )
        case .needsSetup(let service, let message):
            adding.remove(key)
            showSnackbar(.error, title: "Set up \(service.displayName) to add titles", detail: message, actionTitle: "Settings") { [weak self] in
                self?.selectedTab = .settings
            }
        case .failed(let message):
            adding.remove(key)
            showSnackbar(.error, title: "Couldn't reach \(request.service.displayName)", detail: message, actionTitle: "Retry") { [weak self] in
                Task { await self?.add(request) }
            }
        }
    }

    /// POSTs the chosen candidate with saved defaults. Safe to call for candidates the lookup marked
    /// as already in the library — those just flip the state to added without a POST.
    func performAdd(_ candidate: ArrCandidate, request: AddRequest) async {
        let key = request.mediaURL
        let service = candidate.service

        if let record = added[key] {
            let title = record.alreadyInLibrary ? "Already in \(service.displayName)" : "Already added to \(service.displayName)"
            showSnackbar(.success, title: title, detail: "\(record.displayName) · \(record.externalIDLabel)")
            return
        }

        if let libraryID = candidate.libraryID {
            adding.remove(key)
            rememberLibraryAlias(title: request.title, kind: request.kind, year: request.year, libraryID: libraryID)
            let record = AddedRecord(
                service: service,
                title: candidate.title,
                year: candidate.year,
                externalIDLabel: candidate.externalIDLabel,
                profileName: effectiveQualityProfileName(for: service, mediaURL: key),
                rootPath: rootPath(for: service),
                alreadyInLibrary: true
            )
            added[key] = record
            showSnackbar(.success, title: "Already in \(service.displayName)", detail: "\(record.displayName) · \(record.externalIDLabel)")
            return
        }

        guard let client = makeClient(service), let defaults = addDefaults(for: service, mediaURL: key) else {
            showSnackbar(.error, title: "Set up \(service.displayName) to add titles", detail: "Add your server and defaults in Settings.", actionTitle: "Settings") { [weak self] in
                self?.selectedTab = .settings
            }
            return
        }

        adding.insert(key)
        defer { adding.remove(key) }

        do {
            _ = try await client.add(candidate: candidate, defaults: defaults)
            let record = AddedRecord(
                service: service,
                title: candidate.title,
                year: candidate.year,
                externalIDLabel: candidate.externalIDLabel,
                profileName: effectiveQualityProfileName(for: service, mediaURL: key),
                rootPath: rootPath(for: service),
                alreadyInLibrary: false
            )
            added[key] = record
            let details = [record.profileName, record.rootPath].compactMap { $0 }.joined(separator: " · ")
            showSnackbar(
                .success,
                title: "Added to \(service.displayName) · searching now",
                detail: details.isEmpty ? record.displayName : "\(record.displayName) · \(details)"
            )
            // Refresh the library so the detail screen can show download progress for the new item.
            await refreshLibrary(service)
        } catch is CancellationError {
            // Silent: the user navigated away or a newer request replaced this one.
        } catch {
            showSnackbar(.error, title: "Couldn't add to \(service.displayName)", detail: Self.describe(error), actionTitle: "Retry") { [weak self] in
                Task { await self?.performAdd(candidate, request: request) }
            }
        }
    }

    /// Called when the detail preview discovers the title is already in the Sonarr/Radarr library.
    /// Recording it flips the row badge to ✓ and shows the "Already in …" state everywhere.
    func recordAlreadyInLibrary(_ candidate: ArrCandidate, request: AddRequest) {
        guard let libraryID = candidate.libraryID else { return }
        rememberLibraryAlias(title: request.title, kind: request.kind, year: request.year, libraryID: libraryID)
        guard added[request.mediaURL] == nil else { return }
        added[request.mediaURL] = AddedRecord(
            service: candidate.service,
            title: candidate.title,
            year: candidate.year,
            externalIDLabel: candidate.externalIDLabel,
            profileName: effectiveQualityProfileName(for: candidate.service, mediaURL: request.mediaURL),
            rootPath: rootPath(for: candidate.service),
            alreadyInLibrary: true
        )
    }

    // MARK: - Match picker

    func presentPicker(for request: AddRequest, candidates: [ArrCandidate]) {
        pendingChoice = PendingChoice(request: request, candidates: candidates)
    }

    /// "Change" on the detail screen: re-run the lookup and show every candidate in the picker.
    func showPicker(for request: AddRequest) async {
        let resolution = await resolve(request)
        switch resolution {
        case .matched(let candidate):
            pendingChoice = PendingChoice(request: request, candidates: [candidate])
        case .ambiguous(let candidates):
            pendingChoice = PendingChoice(request: request, candidates: candidates)
        case .none:
            showSnackbar(.error, title: "No match found", detail: "\(request.service.displayName) couldn't find “\(request.title)”.")
        case .needsSetup(let service, let message):
            showSnackbar(.error, title: "Set up \(service.displayName) to add titles", detail: message, actionTitle: "Settings") { [weak self] in
                self?.selectedTab = .settings
            }
        case .failed(let message):
            showSnackbar(.error, title: "Couldn't reach \(request.service.displayName)", detail: message)
        }
    }

    func confirmChoice(_ candidate: ArrCandidate) {
        guard let choice = pendingChoice else { return }
        pendingChoice = nil
        Task { await performAdd(candidate, request: choice.request) }
    }

    func cancelChoice() {
        pendingChoice = nil
    }

    // MARK: - Snackbar

    func showSnackbar(
        _ style: SnackbarMessage.Style,
        title: String,
        detail: String?,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        let message = SnackbarMessage(style: style, title: title, detail: detail, actionTitle: actionTitle, action: action)
        snackbar = message
        let id = message.id
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            if self?.snackbar?.id == id {
                self?.snackbar = nil
            }
        }
    }

    func dismissSnackbar() {
        snackbar = nil
    }

    // MARK: - Helpers

    private func rootPath(for service: ArrService) -> String? {
        service == .sonarr ? settings.sonarrRootFolderPath : settings.radarrRootFolderPath
    }

    static func describe(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription, !description.isEmpty {
            return description
        }
        return error.localizedDescription
    }
}
