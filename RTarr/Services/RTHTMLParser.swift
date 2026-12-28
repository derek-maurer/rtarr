import Foundation

enum RTTextParsing {
    static func year(in text: String?) -> Int? {
        guard let text, !text.isEmpty else { return nil }
        guard let range = text.range(of: "\\b(?:19|20)\\d{2}\\b", options: .regularExpression) else { return nil }
        return Int(text[range])
    }

    static func percent(_ text: String?) -> Int? {
        guard let text else { return nil }
        let digits = text.filter { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    static func collapseWhitespace(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func stripTags(_ text: String) -> String {
        collapseWhitespace(text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression))
    }

    static func htmlUnescape(_ input: String) -> String {
        var result = input
        result = replacingNumericEntities(in: result, pattern: "&#x([0-9A-Fa-f]+);", radix: 16)
        result = replacingNumericEntities(in: result, pattern: "&#([0-9]+);", radix: 10)
        let named: [(String, String)] = [
            ("&quot;", "\""), ("&apos;", "'"), ("&nbsp;", " "),
            ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")
        ]
        for (entity, value) in named {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        return result
    }

    private static func replacingNumericEntities(in input: String, pattern: String, radix: Int) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let ns = input as NSString
        var result = input
        for match in regex.matches(in: input, range: NSRange(location: 0, length: ns.length)).reversed() {
            let digits = ns.substring(with: match.range(at: 1))
            guard let code = UInt32(digits, radix: radix), let scalar = Unicode.Scalar(code) else { continue }
            if let fullRange = Range(match.range(at: 0), in: result) {
                result.replaceSubrange(fullRange, with: String(Character(scalar)))
            }
        }
        return result
    }
}

/// Regex-based parsers for Rotten Tomatoes' server-rendered HTML. RT exposes no public API and
/// no external IDs on its pages, so the app reads the same markup a browser sees.
enum RTHTMLParser {

    // MARK: - Search results page

    static func parseSearch(html: String) throws -> [RTSearchResult] {
        let rows = regexMatches("<search-page-media-row\\b([^>]*)>(.*?)</search-page-media-row>", in: html)
        var results: [RTSearchResult] = []
        var seen = Set<String>()

        for groups in rows where groups.count >= 3 {
            let attributes = groups[1]
            let body = groups[2]

            guard
                let pathMatch = firstMatch("href=\"https?://www\\.rottentomatoes\\.com(/(?:m|tv)/[^\"#?]+)\"", in: body),
                pathMatch.count > 1,
                let kind = RTMediaKind(mediaPath: pathMatch[1])
            else { continue }
            let path = pathMatch[1]

            guard
                let titleMatch = firstMatch("data-qa=\"info-name\"[^>]*>(.*?)</a>", in: body),
                titleMatch.count > 1
            else { continue }
            let title = RTTextParsing.htmlUnescape(RTTextParsing.stripTags(titleMatch[1]))
            guard !title.isEmpty, !seen.contains(path) else { continue }
            seen.insert(path)

            // Movie rows use hyphenated attributes ("release-year", "tomatometer-score");
            // TV rows on the same page use the un-hyphenated variants ("releaseyear",
            // "startyear", "tomatometerscore"). Accept both.
            let year = RTTextParsing.year(in: attribute(["release-year", "releaseyear", "start-year", "startyear"], in: attributes))
            let criticScore = RTTextParsing.percent(attribute(["tomatometer-score", "tomatometerscore"], in: attributes))
            let certified = attribute(["tomatometer-is-certified", "tomatometeriscertified"], in: attributes)?.lowercased() == "true"
            let cast = (attribute(["cast"], in: attributes) ?? "")
                .split(separator: ",")
                .map { RTTextParsing.htmlUnescape($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                .filter { !$0.isEmpty }

            var posterURL: URL?
            if let imageMatch = firstMatch("<img[^>]*src=\"([^\"]+)\"", in: body), imageMatch.count > 1 {
                posterURL = URL(string: RTTextParsing.htmlUnescape(imageMatch[1]))
            }

            results.append(
                RTSearchResult(
                    path: path,
                    kind: kind,
                    title: title,
                    year: year,
                    criticScore: criticScore,
                    isCertifiedFresh: certified,
                    posterURL: posterURL,
                    cast: cast
                )
            )
        }

        return results
    }

    // MARK: - Title detail page

    static func parseDetail(html: String, path: String) throws -> RTMediaDetail {
        let kind = RTMediaKind(mediaPath: path) ?? .movie
        guard let ld = firstJSONLDObject(in: html) else {
            throw RTError.parsing("Couldn't find title data on the Rotten Tomatoes page.")
        }

        let rawTitle = (ld["name"] as? String) ?? ""
        let title = RTTextParsing.htmlUnescape(RTTextParsing.collapseWhitespace(rawTitle))
        guard !title.isEmpty else {
            throw RTError.parsing("The Rotten Tomatoes page didn't include a title.")
        }

        let year = RTTextParsing.year(in: ld["dateCreated"] as? String)
        let contentRating = (ld["contentRating"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let genres = stringArray(ld["genre"])
        let cast = namedPeople(ld["actor"])
        let directors = namedPeople(ld["director"])
        let numberOfSeasons = jsonInt(ld["numberOfSeasons"])
        let seasons = parseSeasons(ld["containsSeason"])
        let ldCriticScore = jsonInt((ld["aggregateRating"] as? [String: Any])?["ratingValue"])

        let synopsis: String? = firstMatch("data-qa=\"synopsis-value\"[^>]*>(.*?)</rt-text>", in: html).flatMap { match in
            guard match.count > 1 else { return nil }
            let text = RTTextParsing.htmlUnescape(RTTextParsing.stripTags(match[1]))
            return text.isEmpty ? nil : text
        }

        let runtime: String? = firstMatch(
            "data-qa=\"item-label\"[^>]*>\\s*Runtime\\s*</rt-text>.*?data-qa=\"item-value\"[^>]*>\\s*([^<]+?)\\s*</rt-text>",
            in: html
        ).flatMap { match in
            guard match.count > 1 else { return nil }
            let text = RTTextParsing.htmlUnescape(match[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }

        // The hero scorecard is the first `media-scorecard` block on the page; cards below it repeat
        // the same slot names for related titles, so limit extraction to this block.
        var scorecard = ""
        if let range = html.range(of: "class=\"media-scorecard") {
            scorecard = String(html[range.lowerBound...].prefix(16000))
        }

        let criticScore = scorecardSlot("critics-score", in: scorecard).flatMap(RTTextParsing.percent) ?? ldCriticScore
        let audienceScore = scorecardSlot("audience-score", in: scorecard).flatMap(RTTextParsing.percent)
        let criticReviews = nonEmpty(scorecardSlot("critics-reviews", in: scorecard).map(RTTextParsing.collapseWhitespace))
        let audienceReviews = nonEmpty(scorecardSlot("audience-reviews", in: scorecard).map(RTTextParsing.collapseWhitespace))
        let certified = firstMatch("<score-icon-critics[^>]*certified=\"true\"", in: String(scorecard.prefix(4000))) != nil

        var posterString: String?
        if let hero = firstMatch("<rt-img[^>]*slot=\"poster-image\"[^>]*src=\"([^\"]+)\"", in: html), hero.count > 1 {
            posterString = RTTextParsing.htmlUnescape(hero[1])
        } else if let ldImage = ld["image"] as? String {
            posterString = ldImage
        }
        let posterURL = posterString.flatMap { URL(string: $0) }

        return RTMediaDetail(
            path: path,
            kind: kind,
            title: title,
            year: year,
            contentRating: contentRating,
            runtime: runtime,
            genres: genres,
            synopsis: synopsis,
            posterURL: posterURL,
            cast: cast,
            directors: directors,
            criticScore: criticScore,
            criticReviews: criticReviews,
            isCertifiedFresh: certified,
            audienceScore: audienceScore,
            audienceReviews: audienceReviews,
            numberOfSeasons: numberOfSeasons,
            seasons: seasons,
            trailer: parseTrailer(in: html)
        )
    }

    /// The hero's primary video comes from the page's `media-hero-json` block (`content.primaryVideo`):
    /// title, runtime and MPX `publicId`. Some titles carry an empty stub instead, which yields nil.
    private static func parseTrailer(in html: String) -> RTTrailer? {
        guard
            let match = firstMatch("<script[^>]*id=\"media-hero-json\"[^>]*>(.*?)</script>", in: html),
            match.count > 1,
            let data = match[1].data(using: .utf8),
            let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            let content = root["content"] as? [String: Any],
            let video = content["primaryVideo"] as? [String: Any],
            let publicId = (video["publicId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !publicId.isEmpty,
            let encodedId = publicId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
        else { return nil }

        // Fandango's MPX account id appears in the page's video config (escaped `/` slashes);
        // fall back to Rotten Tomatoes' account if the page ever omits it.
        let account = firstMatch("link\\.theplatform\\.com(?:\\\\u002F|/)+s(?:\\\\u002F|/)+([A-Za-z0-9]+)", in: html)
            .flatMap { $0.count > 1 ? $0[1] : nil } ?? "NGweTC"
        // Ask for the unencrypted HLS variant only: AVPlayer plays it directly, no FairPlay or web view.
        guard let playbackURL = URL(string: "https://link.theplatform.com/s/\(account)/media/\(encodedId)?formats=M3U+none") else {
            return nil
        }

        let title = nonEmpty((video["title"] as? String).map(RTTextParsing.collapseWhitespace)) ?? "Trailer"
        let duration = nonEmpty((video["runtime"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
        let thumbnail = ((video["thumbnail"] as? [String: Any])?["url"] as? String).flatMap { URL(string: $0) }
        return RTTrailer(title: title, playbackURL: playbackURL, thumbnailURL: thumbnail, durationText: duration)
    }

    // MARK: - Helpers

    private static func firstJSONLDObject(in html: String) -> [String: Any]? {
        let scripts = regexMatches("<script[^>]*type=\"application/ld\\+json\"[^>]*>(.*?)</script>", in: html)
        for match in scripts where match.count > 1 {
            let body = match[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = body.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) else { continue }
            if let dict = object as? [String: Any] {
                if let type = dict["@type"] as? String, type == "Movie" || type == "TVSeries" {
                    return dict
                }
                if let graph = dict["@graph"] as? [[String: Any]],
                   let found = graph.first(where: { ($0["@type"] as? String) == "Movie" || ($0["@type"] as? String) == "TVSeries" }) {
                    return found
                }
            } else if let array = object as? [[String: Any]] {
                if let found = array.first(where: {
                    let type = $0["@type"] as? String
                    return type == "Movie" || type == "TVSeries"
                }) {
                    return found
                }
            }
        }
        return nil
    }

    private static func scorecardSlot(_ slot: String, in scorecard: String) -> String? {
        guard let match = firstMatch("slot=\"\(slot)\"[^>]*>\\s*([^<]+?)\\s*<", in: scorecard), match.count > 1 else {
            return nil
        }
        return match[1].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func attribute(_ names: [String], in attributes: String) -> String? {
        for name in names {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: name))=\"([^\"]*)\""
            if let match = firstMatch(pattern, in: attributes), match.count > 1, !match[1].isEmpty {
                return match[1]
            }
        }
        return nil
    }

    private static func stringArray(_ value: Any?) -> [String] {
        if let array = value as? [String] { return array.filter { !$0.isEmpty } }
        if let single = value as? String, !single.isEmpty { return [single] }
        return []
    }

    private static func namedPeople(_ value: Any?) -> [String] {
        var result: [String] = []
        if let array = value as? [[String: Any]] {
            result = array.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }
        } else if let dict = value as? [String: Any], let name = dict["name"] as? String, !name.isEmpty {
            result = [name]
        }
        return result
    }

    private static func parseSeasons(_ value: Any?) -> [String] {
        var items: [Any] = []
        if let array = value as? [Any] {
            items = array
        } else if let dict = value as? [String: Any] {
            items = [dict]
        }
        var names: [String] = []
        for item in items {
            if let dict = item as? [String: Any], let name = dict["name"] as? String, !name.isEmpty {
                names.append(RTTextParsing.htmlUnescape(name))
            } else if let name = item as? String, !name.isEmpty {
                names.append(name)
            }
        }
        var unique: [String] = []
        for name in names where !unique.contains(name) { unique.append(name) }
        return unique.sorted { seasonNumber($0) < seasonNumber($1) }
    }

    private static func seasonNumber(_ name: String) -> Int {
        let digits = name.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
        return Int(digits) ?? Int.max
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func regexMatches(
        _ pattern: String,
        in text: String,
        options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]
    ) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            (0..<match.numberOfRanges).map { index in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
        }
    }

    private static func firstMatch(
        _ pattern: String,
        in text: String,
        options: NSRegularExpression.Options = [.dotMatchesLineSeparators, .caseInsensitive]
    ) -> [String]? {
        regexMatches(pattern, in: text, options: options).first
    }
}
