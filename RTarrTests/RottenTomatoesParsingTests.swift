import XCTest
@testable import RTarr

final class RottenTomatoesParsingTests: XCTestCase {

    private func fixtureData(_ name: String, _ ext: String) throws -> Data {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: ext), "Missing fixture \(name).\(ext)")
        return try Data(contentsOf: url)
    }

    // MARK: - Browse JSON

    func testBrowseResponseDecodesScoresCursorAndMissingScores() throws {
        let data = try fixtureData("browse_movies_in_theaters", "json")
        let page = try JSONDecoder().decode(RTBrowseResponse.self, from: data)

        XCTAssertEqual(page.grid.list.count, 30)
        XCTAssertEqual(page.pageInfo?.hasNextPage, true)
        XCTAssertEqual(page.pageInfo?.endCursor, "NTc=")

        let first = try XCTUnwrap(page.grid.list.first)
        XCTAssertEqual(first.title, "Rose")
        XCTAssertEqual(first.mediaUrl, "/m/rose_2026")
        XCTAssertEqual(first.kind, .movie)
        XCTAssertEqual(first.criticScore, 92)
        XCTAssertTrue(first.isCertifiedFresh)
        XCTAssertEqual(first.year, 2026)
        XCTAssertEqual(first.subtitle, "Opened Dec 11, 2026")
        XCTAssertNotNil(first.posterURL)
        // Empty scorePercent strings must decode as nil, not 0.
        XCTAssertNil(first.audienceScoreValue)

        // Items with an empty critics score also decode without throwing.
        XCTAssertTrue(page.grid.list.contains { $0.criticsScore?.scorePercent == "" })
    }

    func testTVBrowseItemHasNoYearAndKeepsLabelInSubtitle() throws {
        let json = """
        {"title":"Severance","type":"TvSeries","mediaUrl":"/tv/severance","releaseDateText":"Latest Episode: Dec 25","criticsScore":{"scorePercent":"95%"},"audienceScore":{"scorePercent":"80%"}}
        """.data(using: .utf8)!
        let item = try JSONDecoder().decode(RTBrowseItem.self, from: json)

        XCTAssertEqual(item.kind, .tvSeries)
        XCTAssertNil(item.year, "A latest-episode label is not a show year")
        XCTAssertEqual(item.subtitle, "TV series · Latest Episode: Dec 25")
        XCTAssertEqual(item.criticScore, 95)
        XCTAssertEqual(item.audienceScoreValue, 80)
    }

    // MARK: - Search HTML

    func testSearchHTMLParsesMoviesAndTVRows() throws {
        let html = String(decoding: try fixtureData("search_inception", "html"), as: UTF8.self)
        let results = try RTHTMLParser.parseSearch(html: html)

        XCTAssertEqual(results.count, 20)
        XCTAssertEqual(Set(results.map(\.path)).count, results.count, "Results are de-duplicated by path")

        let first = try XCTUnwrap(results.first)
        XCTAssertEqual(first.path, "/m/inception")
        XCTAssertEqual(first.kind, .movie)
        XCTAssertEqual(first.title, "Inception")
        XCTAssertEqual(first.year, 2010)
        XCTAssertEqual(first.criticScore, 86)
        XCTAssertTrue(first.isCertifiedFresh)
        XCTAssertNotNil(first.posterURL)
        XCTAssertEqual(first.cast.first, "Leonardo DiCaprio")
        XCTAssertEqual(first.subtitle, "Movie · 2010")

        // A movie row with no Tomatometer reads as nil.
        let cobolJob = try XCTUnwrap(results.first { $0.path == "/m/inception_the_cobol_job" })
        XCTAssertNil(cobolJob.criticScore)
        XCTAssertFalse(cobolJob.isCertifiedFresh)

        // TV rows use un-hyphenated attributes (startyear / tomatometerscore) on the same page.
        let tv = try XCTUnwrap(results.first { $0.kind == .tvSeries })
        XCTAssertEqual(tv.path, "/tv/cruel_intentions")
        XCTAssertEqual(tv.title, "Cruel Intentions")
        XCTAssertEqual(tv.year, 2024)
        XCTAssertEqual(tv.criticScore, 24)
        XCTAssertEqual(tv.subtitle, "TV series · 2024")
    }

    // MARK: - Detail HTML

    func testInceptionDetailParsesJSONLDAndScorecard() throws {
        let html = String(decoding: try fixtureData("title_inception", "html"), as: UTF8.self)
        let detail = try RTHTMLParser.parseDetail(html: html, path: "/m/inception")

        XCTAssertEqual(detail.kind, .movie)
        XCTAssertEqual(detail.title, "Inception")
        XCTAssertEqual(detail.year, 2010)
        XCTAssertEqual(detail.contentRating, "PG-13")
        XCTAssertEqual(detail.runtime, "2h 28m")
        XCTAssertTrue(detail.genres.contains("Sci-Fi"))
        XCTAssertEqual(detail.directors, ["Christopher Nolan"])
        XCTAssertEqual(detail.cast.first, "Leonardo DiCaprio")
        XCTAssertEqual(detail.criticScore, 86)
        XCTAssertEqual(detail.criticReviews, "364 Reviews")
        XCTAssertTrue(detail.isCertifiedFresh)
        XCTAssertEqual(detail.audienceScore, 91)
        XCTAssertEqual(detail.audienceReviews, "250,000+ Ratings")
        XCTAssertNotNil(detail.posterURL)
        XCTAssertTrue(detail.synopsis?.hasPrefix("Dom Cobb (Leonardo DiCaprio)") == true)
        XCTAssertFalse(detail.synopsis?.contains("&#39;") == true, "HTML entities should be decoded")
        XCTAssertTrue(detail.seasons.isEmpty)

        XCTAssertEqual(detail.metaLine, "2010 · PG-13 · 2h 28m")
        XCTAssertEqual(detail.creditLine, "Directed by Christopher Nolan")

        // Hero primaryVideo → clear-HLS MPX URL for the trailer.
        let trailer = try XCTUnwrap(detail.trailer)
        XCTAssertEqual(trailer.title, "Inception: Trailer 1")
        XCTAssertEqual(trailer.durationText, "2:17")
        XCTAssertEqual(
            trailer.playbackURL.absoluteString,
            "https://link.theplatform.com/s/NGweTC/media/Fe35v5adCCgL?formats=M3U+none"
        )
        XCTAssertEqual(
            trailer.thumbnailURL?.absoluteString,
            "https://statcdn.fandango.com/MPX/image/NBCU_Fandango/783/639/thumb_FAC161CF-2EC9-46E3-81D2-A6766AC0D231.jpg"
        )
    }

    func testSeveranceDetailParsesTVSeriesSeasons() throws {
        let html = String(decoding: try fixtureData("title_severance", "html"), as: UTF8.self)
        let detail = try RTHTMLParser.parseDetail(html: html, path: "/tv/severance")

        XCTAssertEqual(detail.kind, .tvSeries)
        XCTAssertEqual(detail.title, "Severance")
        XCTAssertEqual(detail.year, 2022)
        XCTAssertEqual(detail.numberOfSeasons, 2)
        XCTAssertEqual(detail.seasons, ["Season 1", "Season 2"], "Seasons should be in ascending order")
        XCTAssertEqual(detail.criticScore, 95)
        XCTAssertEqual(detail.criticReviews, "242 Reviews")
        XCTAssertEqual(detail.audienceScore, 80)
        XCTAssertEqual(detail.audienceReviews, "5,000+ Ratings")
        XCTAssertFalse(detail.isCertifiedFresh, "The live page marks this scorecard certified=false")
        XCTAssertNil(detail.runtime)
        XCTAssertEqual(detail.metaLine, "2022 · TV-MA · 2 seasons")
        XCTAssertTrue(detail.synopsis?.hasPrefix("Mark leads a team of office workers") == true)

        let trailer = try XCTUnwrap(detail.trailer)
        XCTAssertEqual(trailer.title, "Severance: Season 2 'CCXP' Trailer")
        XCTAssertEqual(trailer.durationText, "2:34")
        XCTAssertEqual(
            trailer.playbackURL.absoluteString,
            "https://link.theplatform.com/s/NGweTC/media/6J_HkPbrHNe3?formats=M3U+none"
        )
    }

    func testDetailWithoutPrimaryVideoHasNoTrailer() throws {
        // Some titles ship an empty stub (observed on /tv/the_body live) — must not fabricate a trailer.
        let html = """
        <html><head><script type="application/ld+json">{"@type":"Movie","name":"No Trailer Movie","dateCreated":"2001-01-01"}</script></head>
        <body><script id="media-hero-json" data-json="mediaHero" type="application/json">{"content":{"title":"No Trailer Movie","primaryVideo":{"runtime":""}}}</script></body></html>
        """
        let detail = try RTHTMLParser.parseDetail(html: html, path: "/m/no_trailer_movie")
        XCTAssertNil(detail.trailer)

        let noVideo = """
        <html><head><script type="application/ld+json">{"@type":"Movie","name":"No Video Movie","dateCreated":"2001-01-01"}</script></head>
        <body><script id="media-hero-json" data-json="mediaHero" type="application/json">{"content":{"title":"No Video Movie"}}</script></body></html>
        """
        XCTAssertNil(try RTHTMLParser.parseDetail(html: noVideo, path: "/m/no_video_movie").trailer)
    }

    func testTextHelpers() {
        XCTAssertEqual(RTTextParsing.year(in: "Opened Dec 18, 2026"), 2026)
        XCTAssertNil(RTTextParsing.year(in: "Latest Episode: Dec 25"))
        XCTAssertEqual(RTTextParsing.percent("86%"), 86)
        XCTAssertNil(RTTextParsing.percent(""))
        XCTAssertEqual(RTTextParsing.htmlUnescape("Harry Potter &#39;n&#x27; stuff &amp; more"), "Harry Potter 'n' stuff & more")
        XCTAssertEqual(RTTextParsing.collapseWhitespace("  a \n b\tc "), "a b c")
    }
}
