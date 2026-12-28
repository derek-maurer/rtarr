import Foundation

enum MatchDecision: Sendable {
    case matched(ArrCandidate)
    case ambiguous([ArrCandidate])
    case none
}

/// Decides which Sonarr/Radarr lookup candidate corresponds to an RT title.
///
/// RT exposes no IMDb/TMDB/TVDB ids, so matching is title-based:
/// 1. Only candidates whose normalized title exactly equals the RT title are confident matches.
/// 2. One exact-title candidate → matched (even if RT's release-date label is a re-release year).
/// 3. Several exact-title candidates → the RT year (when known) breaks the tie; otherwise the user picks.
/// 4. No exact title → the user picks from the closest lookup results (or "None of these").
enum MatchResolver {

    static func lookupTerm(title: String, year: Int?) -> String {
        if let year { return "\(title) \(year)" }
        return title
    }

    static func normalize(_ title: String) -> String {
        let folded = title
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "&", with: " and ")
        var cleaned = ""
        cleaned.reserveCapacity(folded.count)
        for character in folded {
            if character.isLetter || character.isNumber {
                cleaned.append(character)
            } else {
                cleaned.append(" ")
            }
        }
        return cleaned.split(separator: " ").joined(separator: " ")
    }

    static func decide(title: String, year: Int?, candidates: [ArrCandidate]) -> MatchDecision {
        guard !candidates.isEmpty else { return .none }
        let target = normalize(title)
        let exact = candidates.filter { normalize($0.title) == target }

        if exact.count == 1 {
            return .matched(exact[0])
        }
        if exact.count > 1 {
            if let year {
                let yearMatches = exact.filter { candidate in
                    guard let candidateYear = candidate.year else { return false }
                    return abs(candidateYear - year) <= 1
                }
                if yearMatches.count == 1 {
                    return .matched(yearMatches[0])
                }
            }
            return .ambiguous(Array(rank(title: title, year: year, candidates: exact).prefix(8)))
        }
        return .ambiguous(Array(rank(title: title, year: year, candidates: candidates).prefix(8)))
    }

    /// Exact-title candidates first (server order, or closest year first when a year is known),
    /// then remaining candidates by token similarity + year proximity.
    static func rank(title: String, year: Int?, candidates: [ArrCandidate]) -> [ArrCandidate] {
        let target = normalize(title)
        let exact = candidates.filter { normalize($0.title) == target }
        let others = candidates.filter { normalize($0.title) != target }

        let sortedExact: [ArrCandidate]
        if let year {
            sortedExact = exact.enumerated().sorted { lhs, rhs in
                let left = abs((lhs.element.year ?? -9999) - year)
                let right = abs((rhs.element.year ?? -9999) - year)
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }.map(\.element)
        } else {
            sortedExact = exact
        }

        let sortedOthers = others.enumerated().sorted { lhs, rhs in
            let left = similarity(target, normalize(lhs.element.title), year: year, candidateYear: lhs.element.year)
            let right = similarity(target, normalize(rhs.element.title), year: year, candidateYear: rhs.element.year)
            if left != right { return left > right }
            return lhs.offset < rhs.offset
        }.map(\.element)

        return sortedExact + sortedOthers
    }

    static func similarity(_ target: String, _ candidate: String, year: Int?, candidateYear: Int?) -> Double {
        let targetTokens = Set(target.split(separator: " "))
        let candidateTokens = Set(candidate.split(separator: " "))
        guard !targetTokens.isEmpty, !candidateTokens.isEmpty else { return 0 }
        let overlap = Double(targetTokens.intersection(candidateTokens).count) / Double(targetTokens.union(candidateTokens).count)
        let prefixBonus = (target.hasPrefix(candidate) || candidate.hasPrefix(target)) ? 0.25 : 0
        var yearBonus = 0.0
        if let year, let candidateYear {
            yearBonus = abs(year - candidateYear) <= 1 ? 0.2 : 0
        }
        return overlap + prefixBonus + yearBonus
    }
}
