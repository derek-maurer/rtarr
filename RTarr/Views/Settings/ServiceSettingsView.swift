import SwiftUI

/// Sonarr / Radarr connection editor: base URL, API key, and connection test.
/// A successful test also refreshes the quality profiles and root folders used by Settings.
struct ServiceSettingsView: View {
    let service: ArrService

    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings
    @FocusState private var focusedField: Field?

    private enum Field: Hashable {
        case url
        case apiKey
    }

    private var state: ConnectionState { appModel.connectionState(for: service) }

    private var baseURL: String {
        service == .sonarr ? settings.sonarrBaseURL : settings.radarrBaseURL
    }

    private var apiKey: String {
        service == .sonarr ? settings.sonarrAPIKey : settings.radarrAPIKey
    }

    private var isConfigured: Bool {
        service == .sonarr ? settings.sonarrConfigured : settings.radarrConfigured
    }

    private var placeholderURL: String {
        "http://\(service == .sonarr ? "sonarr" : "radarr").home:\(service.defaultPort)"
    }

    var body: some View {
        List {
            Section {
                TextField(placeholderURL, text: baseURLBinding)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.URL)
                    .focused($focusedField, equals: .url)

                // A plain field on purpose: this is a server API key, not an account password.
                // A SecureField makes iOS present its "Save Password?" sheet when leaving the screen,
                // and the key is stored in the Keychain regardless.
                TextField("API key", text: apiKeyBinding)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .apiKey)
            } header: {
                Text(service.displayName)
            } footer: {
                Text("Find the API key in \(service.displayName) under Settings → General → Security. Works over your LAN, Tailscale, or an HTTPS reverse proxy.")
            }

            Section {
                Button {
                    focusedField = nil
                    Task { await appModel.testConnection(service) }
                } label: {
                    HStack {
                        Text("Test Connection")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(isConfigured ? Color.rtarrAccent : Color.rtarrSecondaryText)
                        Spacer()
                        if case .checking = state {
                            ProgressView()
                        }
                    }
                }
                .disabled(!isConfigured)

                statusRow
            } header: {
                Text("Connection")
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(service.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
        }
        .onChange(of: baseURL) { _, _ in
            appModel.configDidChange(service)
        }
        .onChange(of: apiKey) { _, _ in
            appModel.configDidChange(service)
        }
        .task {
            if case .unknown = state, isConfigured {
                await appModel.testConnection(service)
            }
        }
    }

    // MARK: - Bindings

    private var baseURLBinding: Binding<String> {
        Binding(
            get: { service == .sonarr ? settings.sonarrBaseURL : settings.radarrBaseURL },
            set: { newValue in
                if service == .sonarr {
                    settings.sonarrBaseURL = newValue
                } else {
                    settings.radarrBaseURL = newValue
                }
            }
        )
    }

    private var apiKeyBinding: Binding<String> {
        Binding(
            get: { service == .sonarr ? settings.sonarrAPIKey : settings.radarrAPIKey },
            set: { newValue in
                if service == .sonarr {
                    settings.sonarrAPIKey = newValue
                } else {
                    settings.radarrAPIKey = newValue
                }
            }
        )
    }

    // MARK: - Status

    @ViewBuilder
    private var statusRow: some View {
        switch state {
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(.rtarrAccent)
                Text("Testing connection…")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
        case .connected(let version):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.rtarrGreen)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Connected")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.rtarrSuccessText)
                    Text(version.map { "\(service.displayName) v\($0)" } ?? service.displayName)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.rtarrSecondaryText)
                }
            }
        case .failed(let message):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(Color.rtarrAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Connection failed")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.rtarrFreshText)
                    Text(message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .unknown:
            Text("Not tested yet.")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.rtarrSecondaryText)
        case .notConfigured:
            Text("Enter a URL and API key first.")
                .font(.system(size: 13.5))
                .foregroundStyle(Color.rtarrSecondaryText)
        }
    }
}
