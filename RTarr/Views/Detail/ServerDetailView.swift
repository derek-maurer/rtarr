import SwiftUI

/// Drill-down from the "On Your Server" card: what Sonarr/Radarr have on disk for one title —
/// the folder, disk usage, and every downloaded file (quality, size, codecs, path, date added).
struct ServerDetailView: View {
    let route: ServerDetailRoute

    @Environment(AppModel.self) private var appModel

    @State private var episodes: [SonarrEpisode] = []
    @State private var episodeFiles: [Int: SonarrEpisodeFile] = [:]
    @State private var movieFiles: [RadarrMovieFile] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var expandedEpisodeIDs: Set<Int> = []

    private struct SeasonGroup: Identifiable {
        let id: Int
        let episodes: [SonarrEpisode]
    }

    private var seasonGroups: [SeasonGroup] {
        Dictionary(grouping: episodes, by: \.seasonNumber)
            .map { SeasonGroup(id: $0.key, episodes: $0.value.sorted { $0.episodeNumber < $1.episodeNumber }) }
            .sorted { $0.id < $1.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if isLoading {
                    loadingView
                } else if let loadError {
                    errorView(loadError)
                } else {
                    switch route.service {
                    case .sonarr:
                        sonarrContent
                    case .radarr:
                        radarrContent
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 36)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Color.rtarrBackground.ignoresSafeArea())
        .refreshable { await load() }
        .navigationTitle("On Your Server")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task(id: route) {
            await load()
        }
    }

    // MARK: - Loading

    private func load() async {
        isLoading = true
        loadError = nil
        do {
            switch route.service {
            case .sonarr:
                let details = try await appModel.loadSonarrDetails(seriesID: route.libraryID)
                guard !Task.isCancelled else { return }
                episodes = details.episodes
                episodeFiles = Dictionary(details.files.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            case .radarr:
                let files = try await appModel.loadRadarrFiles(movieID: route.libraryID)
                guard !Task.isCancelled else { return }
                movieFiles = files
            }
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadError = AppModel.describe(error)
            isLoading = false
        }
    }

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView().tint(.rtarrAccent)
            Text("Reading files from \(route.service.displayName)…")
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 110)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 26))
                .foregroundStyle(Color.rtarrSecondaryText)
            Text("Couldn't load files")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
            Text(message)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .multilineTextAlignment(.center)
            Button("Try Again") {
                Task { await load() }
            }
            .buttonStyle(RTPrimaryButtonStyle())
            .frame(maxWidth: 170)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
        .padding(.horizontal, 16)
    }

    // MARK: - Sonarr (TV series)

    @ViewBuilder
    private var sonarrContent: some View {
        if let series = appModel.sonarrLibrary.first(where: { $0.id == route.libraryID }) {
            let badge = LibraryFormat.seriesBadge(series)
            ServerHeaderCard(
                service: .sonarr,
                title: series.displayTitle,
                subtitle: "TVDB \(series.tvdbId.map(String.init) ?? "—")",
                badgeText: badge.text,
                badgeStyle: badge.style,
                badgeIcon: badge.icon,
                summaryLine: LibraryFormat.seriesSummary(series),
                progress: series.airedEpisodes > 0 ? (series.downloadedEpisodes, series.airedEpisodes) : nil,
                facts: seriesFacts(series),
                folder: series.path
            )

            if seasonGroups.isEmpty {
                messageCard(
                    "No episodes yet",
                    detail: "Sonarr hasn't reported any episodes for this series yet."
                )
            } else {
                ForEach(seasonGroups) { group in
                    let downloaded = group.episodes.filter(\.isDownloaded).count
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(group.id == 0 ? "SPECIALS" : "SEASON \(group.id)")
                                .font(.system(size: 10.5, weight: .bold))
                                .tracking(1.0)
                                .foregroundStyle(Color.rtarrTertiaryText)
                            Spacer()
                            Text("\(downloaded) of \(group.episodes.count) downloaded")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.rtarrSecondaryText)
                        }
                        .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(group.episodes) { episode in
                                EpisodeRow(
                                    episode: episode,
                                    file: episodeFiles[episode.episodeFileId ?? -1],
                                    isExpanded: expandedEpisodeIDs.contains(episode.id),
                                    onToggle: { toggleEpisode(episode.id) }
                                )
                                if episode.id != group.episodes.last?.id {
                                    Rectangle()
                                        .fill(Color.rtarrSeparator)
                                        .frame(height: 1)
                                        .padding(.leading, 12)
                                }
                            }
                        }
                        .rtCard()
                    }
                    .padding(.top, 4)
                }
            }
        } else {
            messageCard(
                "Not in your synced library",
                detail: "Refresh the library in Activity to see this series again."
            )
        }
    }

    private func seriesFacts(_ series: SonarrLibrarySeries) -> [(String, String)] {
        var facts: [(String, String)] = []
        facts.append(("Size on disk", series.sizeBytes > 0 ? LibraryFormat.bytes(series.sizeBytes) : "—"))
        facts.append(("Monitored", (series.monitored ?? false) ? "Yes" : "No"))
        if let status = series.status, !status.isEmpty {
            facts.append(("Status", status.capitalized))
        }
        return facts
    }

    // MARK: - Radarr (movie)

    @ViewBuilder
    private var radarrContent: some View {
        if let movie = appModel.radarrLibrary.first(where: { $0.id == route.libraryID }) {
            let badge = LibraryFormat.movieBadge(movie)
            ServerHeaderCard(
                service: .radarr,
                title: movie.displayTitle,
                subtitle: "TMDB \(movie.tmdbId.map(String.init) ?? "—")",
                badgeText: badge.text,
                badgeStyle: badge.style,
                badgeIcon: badge.icon,
                summaryLine: LibraryFormat.movieSubtitle(movie),
                progress: nil,
                facts: movieFacts(movie),
                folder: movie.path
            )

            if let file = movieFiles.first {
                VStack(alignment: .leading, spacing: 9) {
                    Text("FILE ON DISK")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(Color.rtarrTertiaryText)
                    FileDetailsView(
                        facts: fileFacts(
                            quality: file.qualityName,
                            size: file.size,
                            media: file.mediaInfo,
                            releaseGroup: file.releaseGroup,
                            dateAdded: file.dateAdded,
                            edition: file.edition
                        ),
                        relativePath: file.relativePath
                    )
                }
                .padding(13)
                .rtCard()
            } else {
                fileMissingCard(downloaded: movie.isDownloaded, monitored: movie.isMonitored, service: .radarr)
            }
        } else {
            messageCard(
                "Not in your synced library",
                detail: "Refresh the library in Activity to see this movie again."
            )
        }
    }

    private func movieFacts(_ movie: RadarrLibraryMovie) -> [(String, String)] {
        var facts: [(String, String)] = []
        facts.append(("Size on disk", movie.sizeBytes > 0 ? LibraryFormat.bytes(movie.sizeBytes) : "—"))
        facts.append(("Monitored", movie.isMonitored ? "Yes" : "No"))
        if let status = movie.status, !status.isEmpty {
            facts.append(("Status", status.capitalized))
        }
        return facts
    }

    private func fileMissingCard(downloaded: Bool, monitored: Bool, service: ArrService) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("FILE ON DISK")
                .font(.system(size: 10.5, weight: .bold))
                .tracking(1.0)
                .foregroundStyle(Color.rtarrTertiaryText)
            Text(
                downloaded
                    ? "\(service.displayName) reports a file, but didn't return its details."
                    : "No file on disk yet.\(monitored ? " \(service.displayName) is monitoring this title and will download a release when one is available." : "")"
            )
            .font(.system(size: 13))
            .foregroundStyle(Color.rtarrSecondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rtCard()
    }

    private func messageCard(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rtCard()
    }

    private func toggleEpisode(_ id: Int) {
        withAnimation(.snappy(duration: 0.2)) {
            if expandedEpisodeIDs.contains(id) {
                expandedEpisodeIDs.remove(id)
            } else {
                expandedEpisodeIDs.insert(id)
            }
        }
    }
}

// MARK: - Header card

private struct ServerHeaderCard: View {
    let service: ArrService
    let title: String
    let subtitle: String
    let badgeText: String
    let badgeStyle: LibraryBadgeStyle
    let badgeIcon: String?
    let summaryLine: String
    let progress: (downloaded: Int, total: Int)?
    let facts: [(String, String)]
    let folder: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                PosterArtView(
                    url: nil,
                    title: title,
                    seed: "\(service.rawValue)-server-\(title)",
                    width: 54,
                    height: 81,
                    showsTitle: true,
                    cornerRadius: 10
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 17, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(Color.rtarrInk)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.rtarrTertiaryText)
                    LibraryBadge(text: badgeText, style: badgeStyle, icon: badgeIcon)
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
            }

            if let progress, progress.total > 0 {
                HStack(spacing: 8) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.rtarrSegmentTrack)
                            Capsule()
                                .fill(progress.downloaded >= progress.total ? Color.rtarrGreen : Color.rtarrAccent)
                                .frame(
                                    width: max(
                                        0,
                                        geometry.size.width * min(1, Double(progress.downloaded) / Double(progress.total))
                                    )
                                )
                        }
                    }
                    .frame(height: 5)
                    Text("\(progress.downloaded)/\(progress.total)")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.rtarrSecondaryText)
                }
                .padding(.top, 12)
            }

            Text(summaryLine)
                .font(.system(size: 12))
                .foregroundStyle(Color.rtarrSecondaryText)
                .padding(.top, 10)

            if !facts.isEmpty {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.rtarrHairline)
                        .frame(height: 1)
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 12, alignment: .leading),
                            GridItem(.flexible(), spacing: 12, alignment: .leading)
                        ],
                        alignment: .leading,
                        spacing: 7
                    ) {
                        ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                            HStack(spacing: 4) {
                                Text(fact.0).foregroundStyle(Color.rtarrTertiaryText)
                                Spacer(minLength: 4)
                                Text(fact.1)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(Color.rtarrInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .font(.system(size: 12))
                        }
                    }
                    .padding(.top, 10)
                }
                .padding(.top, 12)
            }

            if let folder, !folder.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.rtarrTertiaryText)
                    Text(folder)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rtCard()
    }
}

// MARK: - Episode row

private struct EpisodeRow: View {
    let episode: SonarrEpisode
    let file: SonarrEpisodeFile?
    let isExpanded: Bool
    let onToggle: () -> Void

    private var subtitle: String {
        var parts: [String] = []
        if let aired = ArrDateFormat.shortDate(episode.airDateUtc) {
            parts.append("Aired \(aired)")
        }
        if let quality = file?.qualityName {
            parts.append(quality)
        }
        if let size = file?.size, size > 0 {
            parts.append(LibraryFormat.bytes(size))
        }
        if parts.isEmpty {
            return episode.isDownloaded ? "Downloaded" : "Not downloaded"
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(episode.displayCode)
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Color.rtarrTertiaryText)
                            Text(episode.displayTitle)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(Color.rtarrInk)
                                .lineLimit(1)
                        }
                        Text(subtitle)
                            .font(.system(size: 11.8))
                            .foregroundStyle(Color.rtarrSecondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if episode.isDownloaded {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.rtarrGreen)
                            .accessibilityLabel("Downloaded")
                    } else {
                        LibraryBadge(
                            text: episode.isMonitored ? "Missing" : "Not monitored",
                            style: episode.isMonitored ? .partial : .neutral,
                            icon: nil
                        )
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.rtarrChevron)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("episode-row-\(episode.id)")

            if isExpanded {
                expandedDetails
                    .padding(.top, 10)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var expandedDetails: some View {
        if let file {
            FileDetailsView(
                facts: fileFacts(
                    quality: file.qualityName,
                    size: file.size,
                    media: file.mediaInfo,
                    releaseGroup: file.releaseGroup,
                    dateAdded: file.dateAdded
                ),
                relativePath: file.relativePath
            )
        } else {
            Text(
                episode.isDownloaded
                    ? "Sonarr didn't return the file details for this episode."
                    : "No file on disk for this episode yet.\(episode.isMonitored ? " Sonarr is monitoring it and will grab a release when one is available." : "")"
            )
            .font(.system(size: 12))
            .foregroundStyle(Color.rtarrSecondaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.rtarrCandidateBackground)
            )
        }
    }
}

// MARK: - File details

private struct FileDetailsView: View {
    let facts: [(String, String)]
    let relativePath: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !facts.isEmpty {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 12, alignment: .leading),
                        GridItem(.flexible(), spacing: 12, alignment: .leading)
                    ],
                    alignment: .leading,
                    spacing: 7
                ) {
                    ForEach(Array(facts.enumerated()), id: \.offset) { _, fact in
                        HStack(spacing: 4) {
                            Text(fact.0).foregroundStyle(Color.rtarrTertiaryText)
                            Spacer(minLength: 4)
                            Text(fact.1)
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.rtarrInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .font(.system(size: 12))
                    }
                }
            }

            if let relativePath, !relativePath.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("FILE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.0)
                        .foregroundStyle(Color.rtarrTertiaryText)
                    Text(relativePath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("server-file-path")
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.rtarrCandidateBackground)
        )
    }
}

/// Builds the label/value grid for a Sonarr episode file or Radarr movie file.
private func fileFacts(
    quality: String?,
    size: Int64?,
    media: ArrMediaInfo?,
    releaseGroup: String?,
    dateAdded: String?,
    edition: String? = nil
) -> [(String, String)] {
    var facts: [(String, String)] = []
    if let quality, !quality.isEmpty {
        facts.append(("Quality", quality))
    }
    if let size, size > 0 {
        facts.append(("Size", LibraryFormat.bytes(size)))
    }
    if let codec = media?.videoCodec, !codec.isEmpty {
        var value = codec
        if let depth = media?.videoBitDepth, depth > 0 {
            value += " · \(depth)-bit"
        }
        facts.append(("Video", value))
    }
    if let audio = media?.audioCodec, !audio.isEmpty {
        var value = audio
        if let channels = media?.audioChannels, channels > 0 {
            value += " · \(String(format: "%.1f", channels))"
        }
        facts.append(("Audio", value))
    }
    if let subtitles = media?.subtitles, !subtitles.isEmpty, subtitles.lowercased() != "unknown" {
        facts.append(("Subtitles", subtitles))
    }
    if let edition, !edition.isEmpty {
        facts.append(("Edition", edition))
    }
    if let group = releaseGroup, !group.isEmpty {
        facts.append(("Release group", group))
    }
    if let added = ArrDateFormat.shortDate(dateAdded) {
        facts.append(("Added", added))
    }
    return facts
}
