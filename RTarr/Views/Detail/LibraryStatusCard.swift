import SwiftUI

enum LibraryBadgeStyle {
    case downloaded
    case partial
    case waiting
    case neutral

    var background: Color {
        switch self {
        case .downloaded: return .rtarrSuccessBackground
        case .partial: return .rtarrWarningBackground
        case .waiting, .neutral: return .rtarrNeutralBackground
        }
    }

    var foreground: Color {
        switch self {
        case .downloaded: return .rtarrSuccessText
        case .partial: return .rtarrWarningText
        case .waiting, .neutral: return .rtarrNeutralText
        }
    }
}

/// Small status pill used by library rows and the server status card.
struct LibraryBadge: View {
    let text: String
    let style: LibraryBadgeStyle
    var icon: String?

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon).font(.system(size: 9, weight: .bold))
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(style.foreground)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule(style: .continuous).fill(style.background))
        .fixedSize()
    }
}

/// Shared formatting for Sonarr/Radarr library records.
enum LibraryFormat {
    static func seasonName(_ number: Int) -> String {
        number == 0 ? "Specials" : "Season \(number)"
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func movieBadge(_ movie: RadarrLibraryMovie) -> (text: String, style: LibraryBadgeStyle, icon: String?) {
        if movie.isDownloaded {
            return ("Downloaded", .downloaded, "checkmark")
        }
        return ("Not downloaded", .neutral, nil)
    }

    static func seriesBadge(_ series: SonarrLibrarySeries) -> (text: String, style: LibraryBadgeStyle, icon: String?) {
        if series.isComplete {
            return ("Downloaded", .downloaded, "checkmark")
        }
        if series.downloadedEpisodes > 0 {
            return ("Partial", .partial, nil)
        }
        return ("Not downloaded", .neutral, nil)
    }

    static func seriesSummary(_ series: SonarrLibrarySeries) -> String {
        let total = series.airedEpisodes
        let downloaded = series.downloadedEpisodes
        if total > 0 {
            return "\(downloaded) of \(total) episodes"
        }
        return "No episodes aired yet"
    }

    static func movieSubtitle(_ movie: RadarrLibraryMovie) -> String {
        if movie.isDownloaded {
            var parts: [String] = []
            if movie.sizeBytes > 0 { parts.append("\(bytes(movie.sizeBytes)) on disk") }
            if movie.isMonitored { parts.append("Monitored") }
            return parts.isEmpty ? "Downloaded" : parts.joined(separator: " · ")
        }
        return movie.isMonitored ? "Monitored · waiting for a download" : "Not monitored"
    }
}

/// Detail-screen card: what's already on the Sonarr / Radarr server for the resolved title —
/// movie download state, or episode counts per season.
struct LibraryStatusCard: View {
    let status: LibraryItemStatus
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 6) {
                    Text("ON YOUR SERVER")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(Color.rtarrTertiaryText)
                    Spacer(minLength: 4)
                    Text("View files")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.rtarrAccent)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.rtarrAccent)
                }
                switch status {
                case .movie(let movie):
                    movieContent(movie)
                case .series(let series):
                    seriesContent(series)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .rtCard()
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("server-status-card")
        .accessibilityHint("Shows files on disk")
    }

    // MARK: - Movie

    private func movieContent(_ movie: RadarrLibraryMovie) -> some View {
        let badge = LibraryFormat.movieBadge(movie)
        return HStack(spacing: 10) {
            PosterArtView(
                url: nil,
                title: movie.title,
                seed: "radarr-\(movie.id)",
                width: 36,
                height: 54,
                showsTitle: false,
                cornerRadius: 7
            )
            VStack(alignment: .leading, spacing: 1) {
                Text(movie.displayTitle)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                    .lineLimit(1)
                Text(LibraryFormat.movieSubtitle(movie))
                    .font(.system(size: 11.8))
                    .foregroundStyle(Color.rtarrTertiaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            LibraryBadge(text: badge.text, style: badge.style, icon: badge.icon)
        }
        .padding(.top, 9)
    }

    // MARK: - Series

    private func seriesContent(_ series: SonarrLibrarySeries) -> some View {
        let badge = LibraryFormat.seriesBadge(series)
        let seasons = series.visibleSeasons
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                PosterArtView(
                    url: nil,
                    title: series.title,
                    seed: "sonarr-\(series.id)",
                    width: 36,
                    height: 54,
                    showsTitle: false,
                    cornerRadius: 7
                )
                VStack(alignment: .leading, spacing: 1) {
                    Text(series.displayTitle)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                        .lineLimit(1)
                    Text(LibraryFormat.seriesSummary(series))
                        .font(.system(size: 11.8))
                        .foregroundStyle(Color.rtarrTertiaryText)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                LibraryBadge(text: badge.text, style: badge.style, icon: badge.icon)
            }
            .padding(.top, 9)

            if seasons.isEmpty {
                Text("Sonarr hasn't reported any episodes for this show yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .padding(.top, 10)
            } else {
                VStack(spacing: 8) {
                    ForEach(seasons, id: \.seasonNumber) { season in
                        SeasonProgressRow(season: season)
                    }
                }
                .padding(.top, 11)
            }
        }
    }
}

/// One season line: "Season 2  ▬▬▬▬▬ 4/10 episodes".
struct SeasonProgressRow: View {
    let season: SonarrLibrarySeason

    private var total: Int { season.episodeTotalForDisplay }
    private var downloaded: Int { season.episodeFileCount }
    private var isComplete: Bool { season.isComplete }

    var body: some View {
        HStack(spacing: 8) {
            Text(LibraryFormat.seasonName(season.seasonNumber))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.rtarrSecondaryText)
                .frame(width: 56, alignment: .leading)
                .lineLimit(1)

            if total > 0 {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.rtarrSegmentTrack)
                        Capsule()
                            .fill(isComplete ? Color.rtarrGreen : Color.rtarrAccent)
                            .frame(width: max(0, geometry.size.width * min(1, Double(downloaded) / Double(total))))
                    }
                }
                .frame(height: 5)

                Text("\(downloaded)/\(total) episodes")
                    .font(.system(size: 11.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(isComplete ? Color.rtarrSuccessText : Color.rtarrSecondaryText)
                    .frame(minWidth: 84, alignment: .trailing)
                    .lineLimit(1)

                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.rtarrSuccessText)
                    .opacity(isComplete ? 1 : 0)
                    .frame(width: 10)
            } else {
                Text("No episodes yet")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.rtarrTertiaryText)
                Spacer(minLength: 0)
            }
        }
    }
}
