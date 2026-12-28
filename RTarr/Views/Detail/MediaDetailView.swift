import SwiftUI

/// Movie or TV detail screen: RT scores, the Radarr/Sonarr match preview, primary add action,
/// synopsis, cast and (for TV) seasons.
struct MediaDetailView: View {
    let route: MediaRoute

    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings

    @State private var detail: RTMediaDetail?
    @State private var loadError: String?
    @State private var isLoading = true
    @State private var preview: MatchPreviewState = .loading
    @State private var serverRoute: ServerDetailRoute?
    @State private var trailerToPlay: RTTrailer?

    private var service: ArrService { route.kind == .movie ? .radarr : .sonarr }
    private var addedRecord: AddedRecord? { appModel.added[route.path] }
    private var isAdding: Bool { appModel.adding.contains(route.path) }
    private var addRequest: AddRequest? { detail.map { AddRequest(detail: $0) } }

    /// The candidate whose server status the "On your server" card reflects: the confident match,
    /// or the top suggestion while the picker is pending.
    private var matchedCandidate: ArrCandidate? {
        switch preview {
        case .ready(let candidate): return candidate
        case .ambiguous(let candidates): return candidates.first
        default: return nil
        }
    }

    private var libraryStatus: LibraryItemStatus? {
        guard let matchedCandidate else { return nil }
        return appModel.libraryStatus(for: matchedCandidate)
    }

    var body: some View {
        ScrollView {
            if isLoading && detail == nil {
                loadingView
            } else if let loadError, detail == nil {
                errorView(loadError)
            } else if let detail {
                content(detail)
            }
        }
        .background(Color.rtarrBackground.ignoresSafeArea())
        .navigationTitle(detail?.title ?? route.title)
        .navigationBarTitleDisplayMode(.inline)
        // System back button on purpose: iPhone shows the standard top-bar back button, and
        // iPhone Duo renders it in its trailing rail alongside the status cluster.
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $serverRoute) { serverRoute in
            ServerDetailView(route: serverRoute)
        }
        .fullScreenCover(item: $trailerToPlay) { trailer in
            TrailerPlayerView(trailer: trailer)
        }
        .task(id: route.path) {
            await load()
        }
    }

    // MARK: - Loading

    private func load() async {
        isLoading = true
        loadError = nil
        if detail == nil { preview = .loading }

        do {
            let loaded = try await appModel.rt.detail(path: route.path)
            guard !Task.isCancelled else { return }
            detail = loaded
            isLoading = false
            await refreshPreview()
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            loadError = AppModel.describe(error)
            isLoading = false
        }
    }

    private func refreshPreview() async {
        guard let request = addRequest else { return }
        // Already in the cached server library? Show "Already in …" + the server card instantly,
        // with no Sonarr/Radarr lookup request on this screen.
        if let cached = appModel.libraryCandidate(for: request) {
            appModel.recordAlreadyInLibrary(cached, request: request)
            preview = .ready(cached)
            return
        }
        preview = .loading
        let resolution = await appModel.resolve(request)
        guard !Task.isCancelled else { return }
        switch resolution {
        case .matched(let candidate):
            if candidate.libraryID != nil {
                appModel.recordAlreadyInLibrary(candidate, request: request)
            }
            preview = .ready(candidate)
        case .ambiguous(let candidates):
            if let first = candidates.first, appModel.isConfidentLibraryMatch(first, request: request) {
                appModel.recordAlreadyInLibrary(first, request: request)
                preview = .ready(first)
            } else {
                preview = .ambiguous(candidates)
            }
        case .none:
            preview = .notFound
        case .needsSetup(let service, let message):
            preview = .needsSetup(service: service, message: message)
        case .failed(let message):
            preview = .failed(message)
        }
    }

    // MARK: - Content

    private func content(_ detail: RTMediaDetail) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(detail)

            ScoreCard(
                criticScore: detail.criticScore,
                criticReviews: detail.criticReviews,
                isCertifiedFresh: detail.isCertifiedFresh,
                audienceScore: detail.audienceScore,
                audienceReviews: detail.audienceReviews
            )
            .padding(.top, 12)

            MatchCardView(
                kind: route.kind,
                state: preview,
                added: addedRecord,
                settings: settings,
                qualityName: appModel.effectiveQualityProfileName(for: service, mediaURL: route.path) ?? "—",
                qualityOptions: appModel.qualityProfiles(for: service),
                selectedQualityProfileID: appModel.effectiveQualityProfileID(for: service, mediaURL: route.path),
                onSelectQualityProfile: { profileID in
                    appModel.setQualityProfileOverride(profileID, for: route.path)
                },
                onChange: {
                    guard let request = addRequest else { return }
                    Task { await appModel.showPicker(for: request) }
                },
                onRetry: {
                    Task { await refreshPreview() }
                }
            )
            .padding(.top, 12)

            if let libraryStatus {
                LibraryStatusCard(status: libraryStatus) {
                    serverRoute = ServerDetailRoute(
                        service: libraryStatus.service,
                        libraryID: libraryStatus.libraryID,
                        title: libraryStatus.displayTitle
                    )
                }
                .padding(.top, 12)
            }

            actionButton
                .padding(.top, 12)

            if showsCaption {
                Text("Defaults from Settings · tap Quality to change this title")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 7)
            }

            if let synopsis = detail.synopsis, !synopsis.isEmpty {
                sectionTitle("Synopsis")
                Text(synopsis)
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .foregroundStyle(Color.rtarrBodyText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !detail.cast.isEmpty {
                castChips(detail.cast)
            }

            if route.kind == .tvSeries, !detail.seasons.isEmpty {
                sectionTitle("Seasons")
                seasonsCard(detail.seasons)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 36)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
    }

    private var showsCaption: Bool {
        if addedRecord != nil { return true }
        switch preview {
        case .ready, .ambiguous, .loading, .notFound:
            return true
        case .needsSetup, .failed:
            return false
        }
    }

    private func header(_ detail: RTMediaDetail) -> some View {
        HStack(alignment: .top, spacing: 14) {
            PosterArtView(
                url: route.posterURL ?? detail.posterURL,
                title: detail.title,
                seed: route.path,
                width: 98,
                height: 147,
                showsTitle: true,
                cornerRadius: 13
            )
            .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 5)

            VStack(alignment: .leading, spacing: 0) {
                Text(detail.title)
                    .font(.system(size: 23, weight: .bold))
                    .tracking(-0.5)
                    .foregroundStyle(Color.rtarrInk)
                    .fixedSize(horizontal: false, vertical: true)
                if !detail.metaLine.isEmpty {
                    Text(detail.metaLine)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.rtarrBodyText)
                        .padding(.top, 4)
                }
                if !detail.genresLine.isEmpty {
                    Text(detail.genresLine)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 5)
                }
                if let credit = detail.creditLine {
                    Text(credit)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                if let trailer = detail.trailer {
                    trailerButton(trailer)
                        .padding(.top, 8)
                }
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    /// Opens the trailer parsed from the RT page in a full-screen AVPlayer cover.
    private func trailerButton(_ trailer: RTTrailer) -> some View {
        Button {
            trailerToPlay = trailer
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "play.fill")
                    .font(.system(size: 9.5, weight: .bold))
                Text("Watch Trailer")
                    .font(.system(size: 12.5, weight: .semibold))
                if let duration = trailer.durationText {
                    Text(duration)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.rtarrFreshText.opacity(0.8))
                }
            }
            .foregroundStyle(Color.rtarrFreshText)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Capsule(style: .continuous).fill(Color.rtarrFreshBackground))
            .overlay(Capsule(style: .continuous).stroke(Color.rtarrAccent.opacity(0.22), lineWidth: 1))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("watch-trailer")
        .accessibilityLabel(trailer.durationText.map { "Watch trailer, \($0)" } ?? "Watch trailer")
    }

    // MARK: - Primary action

    @ViewBuilder
    private var actionButton: some View {
        if let record = addedRecord {
            statusBanner(
                record.alreadyInLibrary ? "Already in \(service.displayName)" : "Added to \(service.displayName)",
                icon: record.alreadyInLibrary ? "checkmark.seal.fill" : "checkmark"
            )
        } else {
            switch preview {
            case .loading:
                Button {} label: {
                    HStack(spacing: 8) {
                        ProgressView().tint(.white)
                        Text("Matching…")
                    }
                }
                .buttonStyle(RTPrimaryButtonStyle())
                .disabled(true)
                .opacity(0.85)

            case .ready(let candidate):
                if candidate.libraryID != nil {
                    statusBanner("Already in \(service.displayName)", icon: "checkmark.seal.fill")
                } else {
                    Button {
                        guard let request = addRequest else { return }
                        Task { await appModel.performAdd(candidate, request: request) }
                    } label: {
                        if isAdding {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("Adding…")
                            }
                        } else {
                            Label("Add to \(service.displayName)", systemImage: "plus")
                        }
                    }
                    .buttonStyle(RTPrimaryButtonStyle())
                    .disabled(isAdding)
                }

            case .ambiguous(let candidates):
                Button {
                    guard let request = addRequest else { return }
                    appModel.presentPicker(for: request, candidates: candidates)
                } label: {
                    Label("Choose Match & Add", systemImage: "plus")
                }
                .buttonStyle(RTPrimaryButtonStyle())

            case .needsSetup:
                Button {
                    appModel.selectedTab = .settings
                } label: {
                    Label("Set Up \(service.displayName)", systemImage: "gearshape")
                }
                .buttonStyle(RTPrimaryButtonStyle())

            case .failed:
                Button {
                    Task { await refreshPreview() }
                } label: {
                    Label("Retry Match", systemImage: "arrow.clockwise")
                }
                .buttonStyle(RTPrimaryButtonStyle())

            case .notFound:
                Button {
                    guard let request = addRequest else { return }
                    Task { await appModel.showPicker(for: request) }
                } label: {
                    Label("Choose Match", systemImage: "magnifyingglass")
                }
                .buttonStyle(RTPrimaryButtonStyle())
            }
        }
    }

    private func statusBanner(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.system(size: 16.5, weight: .bold))
            .foregroundStyle(Color.rtarrRottenText)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color.rtarrRottenBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(Color.rtarrGreen.opacity(0.45), lineWidth: 1)
            )
    }

    // MARK: - Sections

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .bold))
            .tracking(1.0)
            .textCase(.uppercase)
            .foregroundStyle(Color.rtarrTertiaryText)
            .padding(.horizontal, 4)
            .padding(.top, 16)
            .padding(.bottom, 6)
    }

    private func castChips(_ cast: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(cast.prefix(8), id: \.self) { name in
                    Text(name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.rtarrBodyText)
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(Capsule(style: .continuous).fill(Color.rtarrChip))
                        .fixedSize()
                }
            }
            .padding(.horizontal, 4)
        }
        .padding(.top, 9)
    }

    private func seasonsCard(_ seasons: [String]) -> some View {
        VStack(spacing: 0) {
            ForEach(seasons, id: \.self) { season in
                HStack(spacing: 8) {
                    Text(season)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                    Spacer()
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                        Text("Monitored")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color.rtarrRottenText)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 40)

                if season != seasons.last {
                    Rectangle()
                        .fill(Color.rtarrSeparator)
                        .frame(height: 1)
                        .padding(.leading, 12)
                }
            }
        }
        .rtCard()
    }

    // MARK: - Loading & error states

    private var loadingView: some View {
        VStack(spacing: 10) {
            ProgressView().tint(.rtarrAccent)
            Text("Loading from Rotten Tomatoes…")
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 140)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 28))
                .foregroundStyle(Color.rtarrSecondaryText)
            Text("Couldn't load this title")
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
            .frame(maxWidth: 180)
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 32)
        .padding(.top, 120)
    }
}
