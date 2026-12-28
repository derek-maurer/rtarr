import XCTest
@testable import RTarr

final class MatchResolverTests: XCTestCase {

    private func candidate(_ title: String, _ year: Int?, service: ArrService = .radarr) -> ArrCandidate {
        ArrCandidate(
            id: "\(service.rawValue)-\(title)-\(year ?? 0)",
            service: service,
            title: title,
            year: year,
            externalID: nil,
            externalIDLabel: service == .sonarr ? "TVDB 1" : "TMDB 1",
            overview: nil,
            libraryID: nil,
            raw: [:]
        )
    }

    func testSingleExactTitleMatchesEvenWhenRTYearLooksLikeAReRelease() {
        let candidates = [candidate("Inception: The Cobol Job", 2010), candidate("Inception", 2010)]
        let decision = MatchResolver.decide(title: "Inception", year: 2027, candidates: candidates)
        guard case .matched(let match) = decision else { return XCTFail("Expected a confident match") }
        XCTAssertEqual(match.title, "Inception")
    }

    func testYearBreaksTieBetweenSameTitleRemakes() {
        let candidates = [candidate("Dune", 1984), candidate("Dune", 2021), candidate("Dune: Part Two", 2024)]
        let decision = MatchResolver.decide(title: "Dune", year: 2021, candidates: candidates)
        guard case .matched(let match) = decision else { return XCTFail("Expected the 2021 Dune") }
        XCTAssertEqual(match.year, 2021)
    }

    func testSameTitleWithoutYearIsAmbiguous() {
        let candidates = [
            candidate("The Office", 2005, service: .sonarr),
            candidate("The Office", 2001, service: .sonarr)
        ]
        let decision = MatchResolver.decide(title: "The Office", year: nil, candidates: candidates)
        guard case .ambiguous(let list) = decision else { return XCTFail("Expected the picker") }
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list.first?.year, 2005, "Server relevance order is kept when no year is known")
    }

    func testNoExactTitleFallsBackToPickerAndNeverAutoMatches() {
        let candidates = [candidate("Dune: Part Two", 2024), candidate("Dune", 2021)]
        let decision = MatchResolver.decide(title: "Dune: Part Three", year: 2026, candidates: candidates)
        guard case .ambiguous(let list) = decision else { return XCTFail("Expected the picker, not a wrong match") }
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(Set(list.map(\.title)), Set(["Dune: Part Two", "Dune"]))
    }

    func testEmptyLookupReturnsNone() {
        guard case .none = MatchResolver.decide(title: "Anything", year: 2026, candidates: []) else {
            return XCTFail("Expected .none")
        }
    }

    func testAmbiguousListIsCappedAtEight() {
        let candidates = (0..<12).map { candidate("The Office", 1990 + $0, service: .sonarr) }
        let decision = MatchResolver.decide(title: "The Office", year: nil, candidates: candidates)
        guard case .ambiguous(let list) = decision else { return XCTFail("Expected the picker") }
        XCTAssertEqual(list.count, 8)
    }

    func testNormalizeTitle() {
        XCTAssertEqual(MatchResolver.normalize("Dune: Part Three"), "dune part three")
        XCTAssertEqual(MatchResolver.normalize("The Åre Murders"), "the are murders")
        XCTAssertEqual(MatchResolver.normalize("AT&T"), "at and t")
        XCTAssertEqual(MatchResolver.normalize("  Spider-Man: Brand New Day  "), "spider man brand new day")
    }

    func testLookupTermIncludesYearWhenKnown() {
        XCTAssertEqual(MatchResolver.lookupTerm(title: "Inception", year: 2010), "Inception 2010")
        XCTAssertEqual(MatchResolver.lookupTerm(title: "The Office", year: nil), "The Office")
    }

    func testRankPutsExactTitlesBeforeFuzzyMatchesAndClosestYearFirst() {
        let candidates = [candidate("Dune: Part Two", 2024), candidate("Dune", 1984), candidate("Dune", 2021)]
        let ranked = MatchResolver.rank(title: "Dune", year: 2021, candidates: candidates)
        XCTAssertEqual(ranked.prefix(2).map(\.year), [2021, 1984])
        XCTAssertEqual(ranked.last?.title, "Dune: Part Two")
    }
}
