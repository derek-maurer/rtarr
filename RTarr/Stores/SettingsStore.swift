import Foundation
import Observation

/// User settings for the two *arr servers and the defaults applied on every add.
/// Server URLs and defaults live in UserDefaults; API keys live in the Keychain.
@MainActor
@Observable
final class SettingsStore {
    private static let defaultsKey = "rtarr.settings.v1"
    private static let sonarrKeychainAccount = "sonarr.apiKey"
    private static let radarrKeychainAccount = "radarr.apiKey"

    // MARK: - Persisted settings

    var sonarrBaseURL: String = "" { didSet { if sonarrBaseURL != oldValue { persist() } } }
    var radarrBaseURL: String = "" { didSet { if radarrBaseURL != oldValue { persist() } } }

    var sonarrAPIKey: String = "" { didSet { if sonarrAPIKey != oldValue { Keychain.set(sonarrAPIKey, for: Self.sonarrKeychainAccount) } } }
    var radarrAPIKey: String = "" { didSet { if radarrAPIKey != oldValue { Keychain.set(radarrAPIKey, for: Self.radarrKeychainAccount) } } }

    var sonarrQualityProfileId: Int? { didSet { if sonarrQualityProfileId != oldValue { persist() } } }
    var sonarrQualityProfileName: String? { didSet { if sonarrQualityProfileName != oldValue { persist() } } }
    var radarrQualityProfileId: Int? { didSet { if radarrQualityProfileId != oldValue { persist() } } }
    var radarrQualityProfileName: String? { didSet { if radarrQualityProfileName != oldValue { persist() } } }

    var sonarrRootFolderPath: String? { didSet { if sonarrRootFolderPath != oldValue { persist() } } }
    var radarrRootFolderPath: String? { didSet { if radarrRootFolderPath != oldValue { persist() } } }

    var sonarrProfiles: [ArrQualityProfile] = [] { didSet { if sonarrProfiles != oldValue { persist() } } }
    var sonarrRootFolders: [ArrRootFolder] = [] { didSet { if sonarrRootFolders != oldValue { persist() } } }
    var radarrProfiles: [ArrQualityProfile] = [] { didSet { if radarrProfiles != oldValue { persist() } } }
    var radarrRootFolders: [ArrRootFolder] = [] { didSet { if radarrRootFolders != oldValue { persist() } } }

    var sonarrMonitor: SonarrMonitor = .all { didSet { if sonarrMonitor != oldValue { persist() } } }
    var sonarrSearchMissing: Bool = true { didSet { if sonarrSearchMissing != oldValue { persist() } } }
    var radarrAvailability: RadarrAvailability = .released { didSet { if radarrAvailability != oldValue { persist() } } }
    var radarrSearchOnAdd: Bool = true { didSet { if radarrSearchOnAdd != oldValue { persist() } } }

    /// Browse lists filter: hide titles already added to / in the Sonarr or Radarr library.
    var hideAddedTitles: Bool = false { didSet { if hideAddedTitles != oldValue { persist() } } }

    // MARK: - Init

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let stored = try? JSONDecoder().decode(PersistedSettings.self, from: data) {
            sonarrBaseURL = stored.sonarrBaseURL
            radarrBaseURL = stored.radarrBaseURL
            sonarrQualityProfileId = stored.sonarrQualityProfileId
            sonarrQualityProfileName = stored.sonarrQualityProfileName
            radarrQualityProfileId = stored.radarrQualityProfileId
            radarrQualityProfileName = stored.radarrQualityProfileName
            sonarrRootFolderPath = stored.sonarrRootFolderPath
            radarrRootFolderPath = stored.radarrRootFolderPath
            sonarrProfiles = stored.sonarrProfiles
            sonarrRootFolders = stored.sonarrRootFolders
            radarrProfiles = stored.radarrProfiles
            radarrRootFolders = stored.radarrRootFolders
            sonarrMonitor = stored.sonarrMonitor
            sonarrSearchMissing = stored.sonarrSearchMissing
            radarrAvailability = stored.radarrAvailability
            radarrSearchOnAdd = stored.radarrSearchOnAdd
            hideAddedTitles = stored.hideAddedTitles ?? false
        }
        sonarrAPIKey = Keychain.string(for: Self.sonarrKeychainAccount) ?? ""
        radarrAPIKey = Keychain.string(for: Self.radarrKeychainAccount) ?? ""
    }

    /// Launch-argument hook for UI tests: clears saved URLs, defaults, Keychain keys and the library cache.
    static func resetPersistedState() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        Keychain.delete(sonarrKeychainAccount)
        Keychain.delete(radarrKeychainAccount)
        LibraryCache.clear()
    }

    // MARK: - Derived state

    var sonarrConfigured: Bool {
        ArrHTTPClient.normalizeBaseURL(sonarrBaseURL) != nil
            && !sonarrAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var radarrConfigured: Bool {
        ArrHTTPClient.normalizeBaseURL(radarrBaseURL) != nil
            && !radarrAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var sonarrReady: Bool {
        sonarrConfigured && sonarrQualityProfileId != nil && !(sonarrRootFolderPath ?? "").isEmpty
    }

    var radarrReady: Bool {
        radarrConfigured && radarrQualityProfileId != nil && !(radarrRootFolderPath ?? "").isEmpty
    }

    // MARK: - Selection helpers

    func setSonarrProfiles(_ profiles: [ArrQualityProfile]) {
        sonarrProfiles = profiles
        if let id = sonarrQualityProfileId, let existing = profiles.first(where: { $0.id == id }) {
            sonarrQualityProfileName = existing.name
        } else if let first = preferredDefaultProfile(in: profiles) {
            sonarrQualityProfileId = first.id
            sonarrQualityProfileName = first.name
        } else {
            sonarrQualityProfileId = nil
            sonarrQualityProfileName = nil
        }
    }

    func setRadarrProfiles(_ profiles: [ArrQualityProfile]) {
        radarrProfiles = profiles
        if let id = radarrQualityProfileId, let existing = profiles.first(where: { $0.id == id }) {
            radarrQualityProfileName = existing.name
        } else if let first = preferredDefaultProfile(in: profiles) {
            radarrQualityProfileId = first.id
            radarrQualityProfileName = first.name
        } else {
            radarrQualityProfileId = nil
            radarrQualityProfileName = nil
        }
    }

    func setSonarrRootFolders(_ folders: [ArrRootFolder]) {
        sonarrRootFolders = folders
        if let current = sonarrRootFolderPath, folders.contains(where: { $0.path == current }) { return }
        sonarrRootFolderPath = folders.first?.path
    }

    func setRadarrRootFolders(_ folders: [ArrRootFolder]) {
        radarrRootFolders = folders
        if let current = radarrRootFolderPath, folders.contains(where: { $0.path == current }) { return }
        radarrRootFolderPath = folders.first?.path
    }

    /// Radarr ships with an "Any" profile first; prefer the first real profile as the automatic default
    /// (the user can still pick "Any" or anything else explicitly in Settings or per title).
    private func preferredDefaultProfile(in profiles: [ArrQualityProfile]) -> ArrQualityProfile? {
        profiles.first(where: { $0.name.trimmingCharacters(in: .whitespaces).lowercased() != "any" }) ?? profiles.first
    }

    func selectSonarrProfile(_ id: Int?) {
        sonarrQualityProfileId = id
        sonarrQualityProfileName = sonarrProfiles.first(where: { $0.id == id })?.name
    }

    func selectRadarrProfile(_ id: Int?) {
        radarrQualityProfileId = id
        radarrQualityProfileName = radarrProfiles.first(where: { $0.id == id })?.name
    }

    func selectSonarrRootFolder(_ path: String?) {
        sonarrRootFolderPath = path
    }

    func selectRadarrRootFolder(_ path: String?) {
        radarrRootFolderPath = path
    }

    // MARK: - Persistence

    private struct PersistedSettings: Codable {
        var sonarrBaseURL: String = ""
        var radarrBaseURL: String = ""
        var sonarrQualityProfileId: Int?
        var sonarrQualityProfileName: String?
        var radarrQualityProfileId: Int?
        var radarrQualityProfileName: String?
        var sonarrRootFolderPath: String?
        var radarrRootFolderPath: String?
        var sonarrProfiles: [ArrQualityProfile] = []
        var sonarrRootFolders: [ArrRootFolder] = []
        var radarrProfiles: [ArrQualityProfile] = []
        var radarrRootFolders: [ArrRootFolder] = []
        var sonarrMonitor: SonarrMonitor = .all
        var sonarrSearchMissing: Bool = true
        var radarrAvailability: RadarrAvailability = .released
        var radarrSearchOnAdd: Bool = true
        // Optional so settings saved by an earlier version still decode.
        var hideAddedTitles: Bool?
    }

    private func persist() {
        let snapshot = PersistedSettings(
            sonarrBaseURL: sonarrBaseURL,
            radarrBaseURL: radarrBaseURL,
            sonarrQualityProfileId: sonarrQualityProfileId,
            sonarrQualityProfileName: sonarrQualityProfileName,
            radarrQualityProfileId: radarrQualityProfileId,
            radarrQualityProfileName: radarrQualityProfileName,
            sonarrRootFolderPath: sonarrRootFolderPath,
            radarrRootFolderPath: radarrRootFolderPath,
            sonarrProfiles: sonarrProfiles,
            sonarrRootFolders: sonarrRootFolders,
            radarrProfiles: radarrProfiles,
            radarrRootFolders: radarrRootFolders,
            sonarrMonitor: sonarrMonitor,
            sonarrSearchMissing: sonarrSearchMissing,
            radarrAvailability: radarrAvailability,
            radarrSearchOnAdd: radarrSearchOnAdd,
            hideAddedTitles: hideAddedTitles
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
