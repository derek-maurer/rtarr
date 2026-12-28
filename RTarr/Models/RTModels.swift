import Foundation

enum RTMediaKind: String, Codable, Sendable, Hashable {
    case movie
    case tvSeries

    init?(mediaPath: String) {
        if mediaPath.hasPrefix("/tv/") {
            self = .tvSeries
        } else if mediaPath.hasPrefix("/m/") {
            self = .movie
        } else {
            return nil
        }
    }

    var displayName: String { self == .movie ? "Movie" : "TV series" }
    var browseTitle: String { self == .movie ? "Movies" : "TV Shows" }
}

// MARK: - Browse (RT's /cnapi/browse JSON)

struct RTBrowsePage: Sendable {
    let items: [RTBrowseItem]
    let nextCursor: String?
    let hasMore: Bool
}

struct RTBrowseResponse: Decodable, Sendable {
    let title: String?
    let grid: RTBrowseGrid
    let pageInfo: RTBrowsePageInfo?
}

struct RTBrowseGrid: Decodable, Sendable {
    let id: String?
    let list: [RTBrowseItem]
}

struct RTBrowsePageInfo: Decodable, Sendable {
    let startCursor: String?
    let endCursor: String?
    let hasNextPage: Bool?
    let hasPreviousPage: Bool?
}

struct RTBrowseItem: Decodable, Sendable, Hashable, Identifiable {
    let title: String
    let type: String?
    let mediaUrl: String
    let releaseDateText: String?
    let posterUri: String?
    let criticsScore: RTScore?
    let audienceScore: RTScore?

    var id: String { mediaUrl }
    var kind: RTMediaKind { RTMediaKind(mediaPath: mediaUrl) ?? .movie }
    var criticScore: Int? { criticsScore?.percent }
    var audienceScoreValue: Int? { audienceScore?.percent }
    var isCertifiedFresh: Bool { criticsScore?.certified == true }
    var posterURL: URL? { posterUri.flatMap(URL.init(string:)) }
    /// Release/re-release year parsed from labels like "Opened Dec 18, 2026". Nil for TV ("Latest Episode: Dec 25").
    var year: Int? { RTTextParsing.year(in: releaseDateText) }

    var subtitle: String {
        switch kind {
        case .movie:
            return releaseDateText ?? "Movie"
        case .tvSeries:
            if let releaseDateText, !releaseDateText.isEmpty { return "TV series · \(releaseDateText)" }
            return "TV series"
        }
    }
}

struct RTScore: Decodable, Sendable, Hashable {
    let scorePercent: String?
    let score: String?
    let certified: Bool?
    let sentiment: String?

    var percent: Int? {
        let raw = (scorePercent ?? score ?? "")
            .replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Int(raw)
    }

    private enum CodingKeys: String, CodingKey {
        case scorePercent, score, certified, sentiment
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        scorePercent = try? container.decodeIfPresent(String.self, forKey: .scorePercent)
        certified = try? container.decodeIfPresent(Bool.self, forKey: .certified)
        sentiment = try? container.decodeIfPresent(String.self, forKey: .sentiment)
        if let string = try? container.decodeIfPresent(String.self, forKey: .score) {
            score = string
        } else if let int = try? container.decodeIfPresent(Int.self, forKey: .score) {
            score = String(int)
        } else {
            score = nil
        }
    }
}

// MARK: - Search

struct RTSearchResult: Sendable, Hashable, Identifiable {
    let path: String
    let kind: RTMediaKind
    let title: String
    let year: Int?
    let criticScore: Int?
    let isCertifiedFresh: Bool
    let posterURL: URL?
    let cast: [String]

    var id: String { path }

    var subtitle: String {
        if let year { return "\(kind.displayName) · \(year)" }
        return kind.displayName
    }
}

// MARK: - Title detail

/// A playable trailer/video from the title's hero data. RT embeds Fandango/MPX videos; the
/// publicId resolves to a clear HLS stream via `link.theplatform.com`, which AVPlayer plays natively.
struct RTTrailer: Sendable, Hashable, Identifiable {
    let title: String
    let playbackURL: URL
    let thumbnailURL: URL?
    let durationText: String?

    var id: String { playbackURL.absoluteString }
}

struct RTMediaDetail: Sendable, Hashable {
    let path: String
    let kind: RTMediaKind
    let title: String
    let year: Int?
    let contentRating: String?
    let runtime: String?
    let genres: [String]
    let synopsis: String?
    let posterURL: URL?
    let cast: [String]
    let directors: [String]
    let criticScore: Int?
    let criticReviews: String?
    let isCertifiedFresh: Bool
    let audienceScore: Int?
    let audienceReviews: String?
    let numberOfSeasons: Int?
    let seasons: [String]
    let trailer: RTTrailer?

    var metaLine: String {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        if let contentRating, !contentRating.isEmpty { parts.append(contentRating) }
        if kind == .movie {
            if let runtime, !runtime.isEmpty { parts.append(runtime) }
        } else if let numberOfSeasons, numberOfSeasons > 0 {
            parts.append(numberOfSeasons == 1 ? "1 season" : "\(numberOfSeasons) seasons")
        }
        return parts.joined(separator: " · ")
    }

    var genresLine: String {
        genres.joined(separator: ", ")
    }

    var creditLine: String? {
        guard !directors.isEmpty else { return nil }
        let prefix = kind == .movie ? "Directed by " : "Created by "
        return prefix + directors.joined(separator: ", ")
    }
}

// MARK: - Navigation

struct MediaRoute: Hashable, Sendable {
    let path: String
    let kind: RTMediaKind
    let title: String
    let posterURL: URL?
    /// Label for the detail screen's back button ("Movies", "TV Shows", or "Search").
    var backTitle: String?

    init(path: String, kind: RTMediaKind, title: String, posterURL: URL?, backTitle: String? = nil) {
        self.path = path
        self.kind = kind
        self.title = title
        self.posterURL = posterURL
        self.backTitle = backTitle
    }

    var resolvedBackTitle: String { backTitle ?? kind.browseTitle }
}
