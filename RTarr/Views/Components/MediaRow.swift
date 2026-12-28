import SwiftUI

/// Row view model shared by browse lists and search results.
struct MediaRowModel: Identifiable, Hashable {
    let path: String
    let kind: RTMediaKind
    let title: String
    let subtitle: String
    let criticScore: Int?
    let audienceScore: Int?
    let posterURL: URL?

    var id: String { path }

    init(item: RTBrowseItem) {
        self.path = item.mediaUrl
        self.kind = item.kind
        self.title = item.title
        self.subtitle = item.subtitle
        self.criticScore = item.criticScore
        self.audienceScore = item.audienceScoreValue
        self.posterURL = item.posterURL
    }

    init(result: RTSearchResult) {
        self.path = result.path
        self.kind = result.kind
        self.title = result.title
        self.subtitle = result.subtitle
        self.criticScore = result.criticScore
        self.audienceScore = nil
        self.posterURL = result.posterURL
    }

    var route: MediaRoute {
        MediaRoute(path: path, kind: kind, title: title, posterURL: posterURL)
    }
}

/// A list row: tapping the left side opens the title, the trailing ⊕ quick-adds it.
struct MediaRow: View {
    let model: MediaRowModel
    let state: RowAddState
    let onOpen: () -> Void
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    PosterArtView(
                        url: model.posterURL,
                        title: model.title,
                        seed: model.path,
                        width: 52,
                        height: 78,
                        showsTitle: false,
                        cornerRadius: 9
                    )

                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.title)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(Color.rtarrInk)
                            .lineLimit(1)
                        Text(model.subtitle)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.rtarrSecondaryText)
                            .lineLimit(1)
                            .padding(.top, 1)
                            .padding(.bottom, 6)
                        ScoreChipsRow(criticScore: model.criticScore, audienceScore: model.audienceScore)
                    }

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(model.title), \(model.subtitle)")

            QuickAddButton(state: state, action: onAdd)
                .accessibilityIdentifier("quick-add-\(model.path)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
