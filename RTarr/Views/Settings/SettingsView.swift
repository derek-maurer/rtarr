import SwiftUI

/// Settings tab, mirroring mockup B8: services, add defaults, Rotten Tomatoes source.
struct SettingsView: View {
    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            List {
                Section("Services") {
                    NavigationLink(value: ArrService.sonarr) {
                        ServiceRow(service: .sonarr, state: appModel.sonarrConnection, baseURL: settings.sonarrBaseURL)
                    }
                    NavigationLink(value: ArrService.radarr) {
                        ServiceRow(service: .radarr, state: appModel.radarrConnection, baseURL: settings.radarrBaseURL)
                    }
                }

                Section {
                    qualityProfileRow(
                        title: "Sonarr quality profile",
                        service: .sonarr,
                        profiles: settings.sonarrProfiles,
                        selectedID: settings.sonarrQualityProfileId,
                        selectedName: settings.sonarrQualityProfileName,
                        onSelect: { id in settings.selectSonarrProfile(id) }
                    )

                    qualityProfileRow(
                        title: "Radarr quality profile",
                        service: .radarr,
                        profiles: settings.radarrProfiles,
                        selectedID: settings.radarrQualityProfileId,
                        selectedName: settings.radarrQualityProfileName,
                        onSelect: { id in settings.selectRadarrProfile(id) }
                    )

                    MenuPickerRow(title: "Sonarr · Monitor", value: settings.sonarrMonitor.label) {
                        ForEach(SonarrMonitor.allCases) { option in
                            Button {
                                settings.sonarrMonitor = option
                            } label: {
                                if option == settings.sonarrMonitor {
                                    Label(option.label, systemImage: "checkmark")
                                } else {
                                    Text(option.label)
                                }
                            }
                        }
                    }

                    Toggle("Sonarr · Search missing", isOn: $settings.sonarrSearchMissing)
                        .tint(.rtarrGreen)

                    MenuPickerRow(title: "Radarr · Minimum availability", value: settings.radarrAvailability.label) {
                        ForEach(RadarrAvailability.allCases) { option in
                            Button {
                                settings.radarrAvailability = option
                            } label: {
                                if option == settings.radarrAvailability {
                                    Label(option.label, systemImage: "checkmark")
                                } else {
                                    Text(option.label)
                                }
                            }
                        }
                    }

                    Toggle("Radarr · Search on add", isOn: $settings.radarrSearchOnAdd)
                        .tint(.rtarrGreen)

                    rootFolderRow(
                        title: "Sonarr root folder",
                        service: .sonarr,
                        folders: settings.sonarrRootFolders,
                        selectedPath: settings.sonarrRootFolderPath,
                        onSelect: { path in settings.selectSonarrRootFolder(path) }
                    )

                    rootFolderRow(
                        title: "Radarr root folder",
                        service: .radarr,
                        folders: settings.radarrRootFolders,
                        selectedPath: settings.radarrRootFolderPath,
                        onSelect: { path in settings.selectRadarrRootFolder(path) }
                    )
                } header: {
                    Text("Add defaults")
                } footer: {
                    Text("Quality profiles come from each server and are used for one-tap adds. You can pick a different profile for a title on its detail screen or in the match picker before adding.")
                }

                Section("Rotten Tomatoes") {
                    LabeledContent("Source", value: "On-device scrape")
                    LabeledContent("Cache", value: "12 hours")
                }

                Section {
                    Text("Personal use only. Scores & posters © Rotten Tomatoes. API keys are stored in the iOS Keychain.")
                        .font(.footnote)
                        .foregroundStyle(Color.rtarrSecondaryText)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationDestination(for: ArrService.self) { service in
                ServiceSettingsView(service: service)
            }
            .task {
                await appModel.refreshConnections()
            }
        }
        .tint(.rtarrAccent)
    }

    // MARK: - Rows

    @ViewBuilder
    private func qualityProfileRow(
        title: String,
        service: ArrService,
        profiles: [ArrQualityProfile],
        selectedID: Int?,
        selectedName: String?,
        onSelect: @escaping (Int?) -> Void
    ) -> some View {
        if profiles.isEmpty {
            NavigationLink(value: service) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(selectedName ?? "Set up")
                        .foregroundStyle(Color.rtarrSecondaryText)
                }
            }
        } else {
            MenuPickerRow(title: title, value: selectedName ?? "Select") {
                ForEach(profiles) { profile in
                    Button {
                        onSelect(profile.id)
                    } label: {
                        if profile.id == selectedID {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func rootFolderRow(
        title: String,
        service: ArrService,
        folders: [ArrRootFolder],
        selectedPath: String?,
        onSelect: @escaping (String?) -> Void
    ) -> some View {
        if folders.isEmpty {
            NavigationLink(value: service) {
                HStack {
                    Text(title)
                    Spacer()
                    Text(selectedPath ?? "Set up")
                        .foregroundStyle(Color.rtarrSecondaryText)
                }
            }
        } else {
            MenuPickerRow(title: title, value: selectedPath ?? "Select") {
                ForEach(folders, id: \.path) { folder in
                    Button {
                        onSelect(folder.path)
                    } label: {
                        if folder.path == selectedPath {
                            Label(folder.path, systemImage: "checkmark")
                        } else {
                            Text(folder.path)
                        }
                    }
                }
            }
        }
    }
}

/// List row with a trailing menu picker: title on the left, current value + chevrons on the right.
struct MenuPickerRow<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .foregroundStyle(Color.rtarrInk)
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: 14.5))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.rtarrChevron)
            }
            .contentShape(Rectangle())
        }
    }
}
