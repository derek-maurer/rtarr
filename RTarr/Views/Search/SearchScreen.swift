import SwiftUI

enum SearchFilter: String, CaseIterable, Identifiable {
    case all
    case movies
    case tv

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .movies: return "Movies"
        case .tv: return "TV Shows"
        }
    }
}

/// Search tab: debounced RT search across movies and TV shows, with quick-add on every row.
struct SearchScreen: View {
    @Environment(AppModel.self) private var appModel

    @State private var path: [MediaRoute] = []
    @State private var query = ""
    @State private var filter: SearchFilter = .all
    @State private var results: [RTSearchResult] = []
    @State private var isSearching = false
    @State private var searchError: String?
    @FocusState private var isFieldFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredResults: [RTSearchResult] {
        switch filter {
        case .all: return results
        case .movies: return results.filter { $0.kind == .movie }
        case .tv: return results.filter { $0.kind == .tvSeries }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color.rtarrBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    searchRow
                    RTSegmentedControl(options: SearchFilter.allCases, selection: $filter) { $0.title }
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                    content
                }
                // Fixed-height column: fills the screen (idle/results/error states all keep the full background)
                // and centres to a readable width on wide layouts like iPhone Duo unfolded.
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("Search")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaRoute.self) { route in
                MediaDetailView(route: route)
            }
            .task(id: trimmedQuery) {
                await runSearch()
            }
        }
        .tint(.rtarrAccent)
    }

    // MARK: - Search field

    private var searchRow: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.rtarrTertiaryText)
                TextField("Movies & TV shows", text: $query)
                    .font(.system(size: 16))
                    .foregroundStyle(Color.rtarrInk)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .focused($isFieldFocused)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Color.rtarrGlyphMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 38)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.rtarrSegmentTrack))

            if isFieldFocused || !query.isEmpty {
                Button("Cancel") {
                    query = ""
                    filter = .all
                    isFieldFocused = false
                }
                .font(.system(size: 16))
                .foregroundStyle(Color.rtarrAccent)
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 16)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    // MARK: - Content states

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            idleState
        } else if isSearching && results.isEmpty {
            VStack(spacing: 10) {
                ProgressView().tint(.rtarrAccent)
                Text("Searching Rotten Tomatoes…")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 70)
        } else if let searchError {
            VStack(spacing: 8) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 26))
                    .foregroundStyle(Color.rtarrSecondaryText)
                Text("Search failed")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                Text(searchError)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
                    .multilineTextAlignment(.center)
                Button("Try Again") {
                    Task { await runSearch() }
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
        } else if filteredResults.isEmpty {
            VStack(spacing: 6) {
                Text("No results for “\(trimmedQuery)”")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.rtarrInk)
                    .multilineTextAlignment(.center)
                Text("Try a different title or switch the filter.")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.rtarrSecondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 30)
            .rtCard()
            .padding(.horizontal, 16)
            .padding(.top, 8)
        } else {
            resultsList
        }
    }

    private var idleState: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 34))
                .foregroundStyle(Color.rtarrSecondaryText)
            Text("Search Rotten Tomatoes")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.rtarrInk)
            Text("Find a movie or TV show to add to Radarr or Sonarr.")
                .font(.system(size: 13))
                .foregroundStyle(Color.rtarrSecondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .padding(.top, 90)
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(filteredResults) { result in
                    let model = MediaRowModel(result: result)
                    MediaRow(
                        model: model,
                        state: appModel.rowState(for: result),
                        onOpen: {
                            var route = model.route
                            route.backTitle = "Search"
                            path.append(route)
                        },
                        onAdd: {
                            appModel.quickAdd(
                                AddRequest(mediaURL: result.path, title: result.title, year: result.year, kind: result.kind)
                            )
                        }
                    )
                    if result.id != filteredResults.last?.id {
                        Rectangle()
                            .fill(Color.rtarrSeparator)
                            .frame(height: 1)
                            .padding(.leading, 76)
                    }
                }
            }
            .rtCard()
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.immediately)
    }

    // MARK: - Debounced search

    private func runSearch() async {
        let text = trimmedQuery
        guard !text.isEmpty else {
            results = []
            isSearching = false
            searchError = nil
            return
        }
        isSearching = true
        searchError = nil
        do {
            try await Task.sleep(for: .milliseconds(350))
            let found = try await appModel.rt.search(query: text)
            guard !Task.isCancelled, trimmedQuery == text else { return }
            results = found
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, trimmedQuery == text else { return }
            results = []
            searchError = AppModel.describe(error)
        }
        if !Task.isCancelled {
            isSearching = false
        }
    }
}
