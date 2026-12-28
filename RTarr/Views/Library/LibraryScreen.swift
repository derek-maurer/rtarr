import SwiftUI

enum LibrarySection: String, CaseIterable, Identifiable {
    case movies
    case tvShows

    var id: String { rawValue }
    var title: String { self == .movies ? "Movies" : "TV Shows" }
}

/// Library tab: what is already on Radarr / Sonarr — downloaded movies and per-season episode
/// progress for TV shows.
struct LibraryScreen: View {
    /// When embedded in the Activity tab, the big "Library" header is supplied by ActivityScreen.
    var embedded: Bool = false
    /// The hosting NavigationStack pushes the server drill-down (works the same on iPhone and iPhone Duo).
    var onOpenServer: (ServerDetailRoute) -> Void = { _ in }

    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings

    @State private var section: LibrarySection = .movies
    @State private var expandedSeriesIDs: Set<Int> = []

    private var movies: [RadarrLibraryMovie] {
        appModel.radarrLibrary.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    private var series: [SonarrLibrarySeries] {
        appModel.sonarrLibrary.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !embedded {
                    header
                }
                RTSegmentedControl(options: LibrarySection.allCases, selection: $section) { $0.title }
                    .padding(.horizontal, 20)
                    // Embedded under Activity's own segmented control: keep a clear gap between them.
                    .padding(.top, embedded ? 10 : 0)
                metaRow
                content
            }
            .rtReadableWidth()
            .padding(.bottom, 28)
        }
        .background(Color.rtarrBackground.ignoresSafeArea())
        .refreshable {
            await appModel.refreshLibraries()
        }
        .task {
            await appModel.refreshLibraries()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("Library")
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(Color.rtarrInk)
            Spacer()
            Button {
                Task { await appModel.refreshLibraries() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.rtarrControlFill))
                    .overlay(Circle().stroke(Color.rtarrCardBorder, lineWidth: 1))
                    .shadow(color: .black.opacity(0.05), radius: 1.5, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh library")
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var metaRow: some View {
        HStack {
            Text(metaLeft)
            Spacer()
            Text(metaRight)
        }
        .font(.system(size: 12.5))
        .foregroundStyle(Color.rtarrSecondaryText)
        .padding(.horizontal, 22)
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    private var metaLeft: String {
        switch section {
        case .movies:
            guard settings.radarrConfigured else { return "Radarr not connected" }
            if let synced = appModel.radarrLibrarySyncedAt {
                return "Synced \(synced.formatted(date: .omitted, time: .shortened))"
            }
            return appModel.radarrLibraryError == nil ? "Refreshing…" : "Sync failed"
        case .tvShows:
            guard settings.sonarrConfigured else { return "Sonarr not connected" }
            if let synced = appModel.sonarrLibrarySyncedAt {
                return "Synced \(synced.formatted(date: .omitted, time: .shortened))"
            }
            return appModel.sonarrLibraryError == nil ? "Refreshing…" : "Sync failed"
        }
    }

    private var metaRight: String {
        switch section {
        case .movies:
            guard !movies.isEmpty else { return "" }
            let downloaded = movies.filter(\.isDownloaded).count
            return "\(movies.count) movies · \(downloaded) downloaded"
        case .tvShows:
            guard !series.isEmpty else { return "" }
            let episodes = series.reduce(0) { $0 + $1.downloadedEpisodes }
            return "\(series.count) shows · \(episodes) episodes"
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch section {
        case .movies:
            moviesContent
        case .tvShows:
            seriesContent
        }
    }

    @ViewBuilder
    private var moviesContent: some View {
        if !settings.radarrConfigured {
            connectCard(service: .radarr)
        } else if movies.isEmpty {
            if let error = appModel.radarrLibraryError {
                errorCard(service: .radarr, message: error)
            } else if appModel.radarrLibrarySyncedAt == nil {
                loadingCard("Loading your Radarr library…")
            } else {
                emptyCard(
                    "No movies in Radarr yet",
                    detail: "Movies you add from RTarr will show up here with their download state."
                )
            }
        } else {
            LazyVStack(spacing: 0) {
                ForEach(movies) { movie in
                    Button {
                        onOpenServer(ServerDetailRoute(service: .radarr, libraryID: movie.id, title: movie.displayTitle))
                    } label: {
                        LibraryMovieRow(movie: movie)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("library-movie-\(movie.id)")
                    if movie.id != movies.last?.id {
                        Rectangle()
                            .fill(Color.rtarrSeparator)
                            .frame(height: 1)
                            .padding(.leading, 68)
                    }
                }
            }
            .rtCard()
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private var seriesContent: some View {
        if !settings.sonarrConfigured {
            connectCard(service: .sonarr)
        } else if series.isEmpty {
            if let error = appModel.sonarrLibraryError {
                errorCard(service: .sonarr, message: error)
            } else if appModel.sonarrLibrarySyncedAt == nil {
                loadingCard("Loading your Sonarr library…")
            } else {
                emptyCard(
                    "No shows in Sonarr yet",
                    detail: "Shows you add from RTarr will show up here with season and episode progress."
                )
            }
        } else {
            LazyVStack(spacing: 0) {
                ForEach(series) { show in
                    LibrarySeriesRow(
                        series: show,
                        isExpanded: expandedSeriesIDs.contains(show.id),
                        onToggle: { toggle(show.id) },
                        onOpenServer: {
                            onOpenServer(ServerDetailRoute(service: .sonarr, libraryID: show.id, title: show.displayTitle))
                        }
                    )
                    if show.id != series.last?.id {
                        Rectangle()
                            .fill(Color.rtarrSeparator)
                            .frame(height: 1)
                            .padding(.leading, 68)
                    }
                }
            }
            .rtCard()
            .padding(.horizontal, 16)
        }
    }

    private func toggle(_ id: Int) {
        withAnimation(.snappy(duration: 0.22)) {
            if expandedSeriesIDs.contains(id) {
                expandedSeriesIDs.remove(id)
            } else {
                expandedSeriesIDs.insert(id)
            }
        }
    }

    // MARK: - Cards

    private func connectCard(service: ArrService) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "externaldrive.badge.questionmark")
                .font(.system(size: 26))
                .foregroundStyle(Color.rtarrSecondaryText)
            Text("Connect \(service.displayName) in Settings")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
            Text("Your \(service.displayName) library and download progress will show up here.")
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .multilineTextAlignment(.center)
            Button("Open Settings") {
                appModel.selectedTab = .settings
            }
            .buttonStyle(RTPrimaryButtonStyle())
            .frame(maxWidth: 180)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .rtCard()
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func errorCard(service: ArrService, message: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 26))
                .foregroundStyle(Color.rtarrSecondaryText)
            Text("Couldn't load your \(service.displayName) library")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task { await appModel.refreshLibrary(service) }
            }
            .buttonStyle(RTPrimaryButtonStyle())
            .frame(maxWidth: 170)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .rtCard()
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func loadingCard(_ text: String) -> some View {
        VStack(spacing: 10) {
            ProgressView().tint(.rtarrAccent)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private func emptyCard(_ title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 30)
        .rtCard()
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }
}

// MARK: - Rows

private struct LibraryMovieRow: View {
    let movie: RadarrLibraryMovie

    var body: some View {
        let badge = LibraryFormat.movieBadge(movie)
        HStack(spacing: 12) {
            PosterArtView(
                url: nil,
                title: movie.title,
                seed: "radarr-\(movie.id)",
                width: 44,
                height: 66,
                showsTitle: false,
                cornerRadius: 8
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(movie.displayTitle)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                    .lineLimit(1)
                Text(LibraryFormat.movieSubtitle(movie))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            LibraryBadge(text: badge.text, style: badge.style, icon: badge.icon)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

private struct LibrarySeriesRow: View {
    let series: SonarrLibrarySeries
    let isExpanded: Bool
    let onToggle: () -> Void
    let onOpenServer: () -> Void

    var body: some View {
        let badge = LibraryFormat.seriesBadge(series)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    PosterArtView(
                        url: nil,
                        title: series.title,
                        seed: "sonarr-\(series.id)",
                        width: 44,
                        height: 66,
                        showsTitle: false,
                        cornerRadius: 8
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(series.displayTitle)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Color.rtarrInk)
                            .lineLimit(1)
                        Text(LibraryFormat.seriesSummary(series))
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.rtarrSecondaryText)
                            .lineLimit(1)
                        if series.airedEpisodes > 0 {
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.rtarrSegmentTrack)
                                    Capsule()
                                        .fill(series.isComplete ? Color.rtarrGreen : Color.rtarrAccent)
                                        .frame(
                                            width: max(
                                                0,
                                                geometry.size.width * min(1, Double(series.downloadedEpisodes) / Double(series.airedEpisodes))
                                            )
                                        )
                                }
                            }
                            .frame(height: 4)
                            .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 6) {
                        LibraryBadge(text: badge.text, style: badge.style, icon: badge.icon)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.rtarrChevron)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("library-series-\(series.id)")
            .accessibilityLabel("\(series.displayTitle), \(LibraryFormat.seriesSummary(series)), \(badge.text)")

            if isExpanded {
                librarySeasons
                    .padding(.top, 12)
                    .padding(.leading, 56)
                    .padding(.trailing, 4)
                    .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var librarySeasons: some View {
        let seasons = series.visibleSeasons
        VStack(alignment: .leading, spacing: 9) {
            if seasons.isEmpty {
                Text("Sonarr hasn't reported any episodes for this show yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 8) {
                    ForEach(seasons, id: \.seasonNumber) { season in
                        SeasonProgressRow(season: season)
                    }
                }
            }
            Button {
                onOpenServer()
            } label: {
                HStack(spacing: 4) {
                    Text("Episodes & files")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(Color.rtarrAccent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("library-series-detail-\(series.id)")
        }
    }
}
