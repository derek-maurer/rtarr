import SwiftUI
import Observation

enum MovieCategory: String, CaseIterable, Identifiable {
    case inTheaters = "movies_in_theaters"
    case atHome = "movies_at_home"
    case comingSoon = "movies_coming_soon"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .inTheaters: return "In Theaters"
        case .atHome: return "At Home"
        case .comingSoon: return "Coming Soon"
        }
    }

    /// RT browse filters appended to the vanity path. Coming Soon has no sort filter.
    func pathFilter(sort: MovieSort) -> String? {
        switch self {
        case .inTheaters, .atHome: return sort.pathFilter
        case .comingSoon: return nil
        }
    }

    func metaLabel(sort: MovieSort) -> String {
        switch self {
        case .inTheaters, .atHome: return sort.metaLabel
        case .comingSoon: return "Opening soon"
        }
    }
}

/// Sort for the movie lists, chosen from the header button. Popular is the default so the list
/// leads with current releases rather than re-releases.
enum MovieSort: String, CaseIterable, Identifiable {
    case popular
    case newest

    var id: String { rawValue }
    var title: String { self == .popular ? "Popular" : "Newest" }
    var pathFilter: String { self == .popular ? "sort:popular" : "sort:newest" }
    var metaLabel: String { self == .popular ? "Popular this week" : "Newest first" }
}

enum TVSort: String, CaseIterable, Identifiable {
    case popular
    case newest

    var id: String { rawValue }
    var title: String { self == .popular ? "Popular" : "Newest" }
    var pathFilter: String { self == .popular ? "sort:popular" : "sort:newest" }
    var metaLabel: String { self == .popular ? "Popular this week" : "Newest first" }
}

/// Paged feed for one RT browse list (30 titles per page, cursor-paginated via `pageInfo.endCursor`).
@MainActor
@Observable
final class BrowseFeedModel {
    private(set) var items: [RTBrowseItem] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = false
    private(set) var errorMessage: String?

    private var nextCursor: String?
    private var page = 1
    private var activeKey = ""

    private static func key(vanity: String, filters: String?) -> String {
        "\(vanity)|\(filters ?? "")"
    }

    func reload(client: RottenTomatoesClient, vanity: String, filters: String?, bypassCache: Bool = false) async {
        let key = Self.key(vanity: vanity, filters: filters)
        if key != activeKey {
            activeKey = key
            items = []
            nextCursor = nil
            hasMore = false
            page = 1
        }
        isLoading = true
        errorMessage = nil
        defer {
            if activeKey == key { isLoading = false }
        }

        do {
            let result = try await client.browse(
                vanity: vanity,
                pathFilters: filters,
                cursor: nil,
                page: 1,
                bypassCache: bypassCache
            )
            guard !Task.isCancelled, activeKey == key else { return }
            items = result.items
            nextCursor = result.nextCursor
            hasMore = result.hasMore
            page = 1
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, activeKey == key else { return }
            errorMessage = AppModel.describe(error)
        }
    }

    func loadMore(client: RottenTomatoesClient, vanity: String, filters: String?) async {
        let key = Self.key(vanity: vanity, filters: filters)
        guard activeKey == key, !isLoading, !isLoadingMore, hasMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        let nextPage = page + 1
        do {
            let result = try await client.browse(
                vanity: vanity,
                pathFilters: filters,
                cursor: cursor,
                page: nextPage
            )
            guard activeKey == key, !Task.isCancelled else { return }
            let existing = Set(items.map(\.mediaUrl))
            items.append(contentsOf: result.items.filter { !existing.contains($0.mediaUrl) })
            nextCursor = result.nextCursor
            hasMore = result.hasMore && result.nextCursor != nil
            page = nextPage
        } catch is CancellationError {
            return
        } catch {
            // Keep the pages already loaded; scrolling to the bottom again retries.
        }
    }
}

/// Movies or TV browse tab: Direction B's score-led list with inline quick-add.
struct BrowseScreen: View {
    let kind: RTMediaKind
    @Environment(AppModel.self) private var appModel
    @Environment(SettingsStore.self) private var settings

    @State private var path: [MediaRoute] = []
    @State private var movieCategory: MovieCategory = .inTheaters
    @State private var movieSort: MovieSort = .popular
    @State private var tvSort: TVSort = .popular
    @State private var feed = BrowseFeedModel()

    private var vanity: String {
        switch kind {
        case .movie: return movieCategory.rawValue
        case .tvSeries: return "tv_series_browse"
        }
    }

    private var filters: String? {
        kind == .movie ? movieCategory.pathFilter(sort: movieSort) : tvSort.pathFilter
    }

    private var feedKey: String { "\(vanity)|\(filters ?? "")" }

    private var metaLeft: String {
        kind == .movie ? movieCategory.metaLabel(sort: movieSort) : tvSort.metaLabel
    }

    private var showsMovieSort: Bool {
        kind == .movie && movieCategory != .comingSoon
    }

    /// Titles shown in the list: with "New only" on, anything already added to Sonarr/Radarr
    /// (including items just added in this session and cached library matches) is hidden.
    private var visibleItems: [RTBrowseItem] {
        guard settings.hideAddedTitles else { return feed.items }
        return feed.items.filter { appModel.rowState(for: $0) != .added }
    }

    var body: some View {
        // Compute the filtered list once per body pass (never inside the row loop): matching
        // against a 500+ title library used to re-run per row and froze the app with New only on.
        let visible = visibleItems
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    segmentedControl
                        .padding(.horizontal, 20)
                    metaRow(visible: visible)
                    content(visible: visible)
                }
                .rtReadableWidth()
                .padding(.bottom, 28)
            }
            .background(Color.rtarrBackground.ignoresSafeArea())
            .refreshable {
                await feed.reload(client: appModel.rt, vanity: vanity, filters: filters, bypassCache: true)
            }
            // Hidden on the root so the iPhone Duo tab rail stays clean (it can't take extra toolbar
            // items without colliding with the tabs); pushed detail screens show the system back.
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaRoute.self) { route in
                MediaDetailView(route: route)
            }
            .task(id: feedKey) {
                await feed.reload(client: appModel.rt, vanity: vanity, filters: filters)
            }
        }
        .tint(.rtarrAccent)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            Text(kind.browseTitle)
                .font(.system(size: 32, weight: .bold))
                .tracking(-0.6)
                .foregroundStyle(Color.rtarrInk)
            Spacer()
            newOnlyButton
            if showsMovieSort {
                Menu {
                    ForEach(MovieSort.allCases) { option in
                        Button {
                            movieSort = option
                        } label: {
                            if option == movieSort {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                } label: {
                    circleIcon("arrow.up.arrow.down")
                }
                .accessibilityLabel("Sort movies")
            } else {
                Button {
                    Task { await feed.reload(client: appModel.rt, vanity: vanity, filters: filters, bypassCache: true) }
                } label: {
                    circleIcon("arrow.clockwise")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var newOnlyButton: some View {
        let isOn = settings.hideAddedTitles
        return Button {
            settings.hideAddedTitles.toggle()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 11.5, weight: .bold))
                Text("New only")
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(isOn ? Color.white : Color.rtarrInk)
            .padding(.horizontal, 11)
            .frame(height: 34)
            .background(
                Capsule(style: .continuous)
                    .fill(isOn ? Color.rtarrAccent : Color.rtarrControlFill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(isOn ? Color.clear : Color.rtarrCardBorder, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 1.5, x: 0, y: 1)
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("toggle-new-only")
        .accessibilityLabel(isOn ? "New only, hiding titles already added" : "New only, show new titles only")
        .accessibilityValue(isOn ? "On" : "Off")
    }

    private func circleIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Color.rtarrInk)
            .frame(width: 34, height: 34)
            .background(Circle().fill(Color.rtarrControlFill))
            .overlay(Circle().stroke(Color.rtarrCardBorder, lineWidth: 1))
            .shadow(color: .black.opacity(0.05), radius: 1.5, x: 0, y: 1)
    }

    @ViewBuilder
    private var segmentedControl: some View {
        switch kind {
        case .movie:
            RTSegmentedControl(options: MovieCategory.allCases, selection: $movieCategory) { $0.title }
        case .tvSeries:
            RTSegmentedControl(options: TVSort.allCases, selection: $tvSort) { $0.title }
        }
    }

    private func metaRight(visible: [RTBrowseItem]) -> String {
        if feed.isLoading && feed.items.isEmpty { return "Loading…" }
        if feed.items.isEmpty { return "" }
        if settings.hideAddedTitles {
            return "\(visible.count) new of \(feed.items.count)"
        }
        return "\(feed.items.count) titles"
    }

    private func metaRow(visible: [RTBrowseItem]) -> some View {
        HStack {
            Text(metaLeft)
            Spacer()
            Text(metaRight(visible: visible))
        }
        .font(.system(size: 12.5))
        .foregroundStyle(Color.rtarrSecondaryText)
        .padding(.horizontal, 22)
        .padding(.top, 11)
        .padding(.bottom, 9)
    }

    // MARK: - Content states

    @ViewBuilder
    private func content(visible: [RTBrowseItem]) -> some View {
        if feed.isLoading && feed.items.isEmpty {
            VStack(spacing: 10) {
                ProgressView().tint(.rtarrAccent)
                Text("Loading Rotten Tomatoes…")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 70)
        } else if let message = feed.errorMessage, feed.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 26))
                    .foregroundStyle(Color.rtarrSecondaryText)
                Text("Couldn't load Rotten Tomatoes")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .multilineTextAlignment(.center)
                Button("Try Again") {
                    Task { await feed.reload(client: appModel.rt, vanity: vanity, filters: filters, bypassCache: true) }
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
        } else if feed.items.isEmpty {
            VStack(spacing: 6) {
                Text("Nothing here yet")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                Text("Rotten Tomatoes didn't return any titles for this list. Pull down to try again.")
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
        } else if settings.hideAddedTitles && visible.isEmpty {
            // Every loaded title is already on the server. Never auto-chain page loads from here:
            // with the filter on, an always-visible sentinel could re-fire on every layout pass and
            // spin (loading page after page, or retrying forever on an error). Offer one explicit
            // button instead; the next page replaces this card as soon as it has new titles.
            VStack(spacing: 8) {
                if feed.hasMore {
                    if feed.isLoadingMore {
                        ProgressView().tint(.rtarrAccent)
                        Text("Checking more titles…")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.rtarrSecondaryText)
                    } else {
                        Text("Nothing new in the first \(feed.items.count)")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.rtarrInk)
                        Text("Every title loaded so far is already added on your server.")
                            .font(.system(size: 13))
                            .foregroundStyle(Color.rtarrSecondaryText)
                            .multilineTextAlignment(.center)
                        Button("Check More Titles") {
                            Task { await feed.loadMore(client: appModel.rt, vanity: vanity, filters: filters) }
                        }
                        .buttonStyle(RTPrimaryButtonStyle())
                        .frame(maxWidth: 210)
                        .padding(.top, 6)
                    }
                } else {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Color.rtarrRottenText)
                        .padding(.bottom, 2)
                    Text("Nothing new here")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.rtarrInk)
                    Text("Every title in this list is already added on your server. Turn off New only to see them again.")
                        .font(.system(size: 13))
                        .foregroundStyle(Color.rtarrSecondaryText)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 30)
            .rtCard()
            .padding(.horizontal, 16)
            .padding(.top, 8)
        } else {
            listContent(visible: visible)
        }
    }

    private func listContent(visible: [RTBrowseItem]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(visible) { item in
                let model = MediaRowModel(item: item)
                MediaRow(
                    model: model,
                    state: appModel.rowState(for: item),
                    onOpen: { path.append(model.route) },
                    onAdd: { appModel.quickAdd(AddRequest(item: item)) }
                )
                if item.id != visible.last?.id {
                    Rectangle()
                        .fill(Color.rtarrSeparator)
                        .frame(height: 1)
                        .padding(.leading, 76)
                }
            }
            // Infinite scroll: only rendered alongside visible rows, so it appears when the user
            // scrolls near the end of the list.
            if feed.hasMore, !visible.isEmpty {
                Color.clear
                    .frame(height: 1)
                    .onAppear {
                        Task { await feed.loadMore(client: appModel.rt, vanity: vanity, filters: filters) }
                    }
            }
            if feed.isLoadingMore {
                ProgressView()
                    .tint(.rtarrAccent)
                    .padding(.vertical, 12)
            }
        }
        .rtCard()
        .padding(.horizontal, 16)
    }
}
