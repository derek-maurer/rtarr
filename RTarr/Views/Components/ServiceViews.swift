import SwiftUI

/// Rounded-square service icon used in Settings (blue TV tile for Sonarr, amber film tile for Radarr).
struct ServiceIconTile: View {
    let service: ArrService
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: service == .sonarr ? "tv" : "film")
            .font(.system(size: size * 0.5, weight: .medium))
            .foregroundStyle(service == .sonarr ? Color.white : Color(hex: 0x2A1E00))
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: service == .sonarr
                                ? [Color(hex: 0x3E9BFF), Color(hex: 0x1E6FE0)]
                                : [Color(hex: 0xFFD24A), Color(hex: 0xE0A100)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
    }
}

/// Small status pill: Connected / Checking / Offline / Not tested / Not set.
struct ConnectionPill: View {
    let state: ConnectionState

    var body: some View {
        switch state {
        case .connected:
            pill(text: "Connected", foreground: Color.rtarrSuccessText, background: Color.rtarrSuccessBackground, dot: true)
        case .checking:
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text("Checking")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
            .padding(.horizontal, 8)
            .frame(height: 23)
            .background(Capsule(style: .continuous).fill(Color.rtarrNeutralBackground))
        case .failed:
            pill(text: "Offline", foreground: Color.rtarrFreshText, background: Color.rtarrFreshBackground, dot: true)
        case .unknown:
            pill(text: "Not tested", foreground: Color.rtarrNeutralText, background: Color.rtarrNeutralBackground, dot: false)
        case .notConfigured:
            pill(text: "Not set", foreground: Color.rtarrNeutralText, background: Color.rtarrNeutralBackground, dot: false)
        }
    }

    private func pill(text: String, foreground: Color, background: Color, dot: Bool) -> some View {
        HStack(spacing: 5) {
            if dot {
                Circle().fill(foreground).frame(width: 6, height: 6)
            }
            Text(text).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 8)
        .frame(height: 23)
        .background(Capsule(style: .continuous).fill(background))
    }
}

/// Settings row for a service: icon, name, address + version, and live connection pill.
struct ServiceRow: View {
    let service: ArrService
    let state: ConnectionState
    let baseURL: String

    var body: some View {
        HStack(spacing: 11) {
            ServiceIconTile(service: service)
            VStack(alignment: .leading, spacing: 1) {
                Text(service.displayName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            ConnectionPill(state: state)
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        guard let normalized = ArrHTTPClient.normalizeBaseURL(baseURL),
              let components = URLComponents(string: normalized),
              let host = components.host
        else { return "Not configured" }
        let port = components.port.map { ":\($0)" } ?? ""
        let path = components.path == "/" ? "" : components.path
        var text = host + port + path
        if case .connected(let version) = state, let version, !version.isEmpty {
            text += " · v\(version)"
        }
        return text
    }
}
