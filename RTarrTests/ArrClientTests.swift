import XCTest
@testable import RTarr

final class ArrClientTests: XCTestCase {

    // MARK: - Normalize base URL

    func testNormalizeBaseURL() {
        XCTAssertEqual(ArrHTTPClient.normalizeBaseURL("sonarr.home:8989/"), "http://sonarr.home:8989")
        XCTAssertEqual(ArrHTTPClient.normalizeBaseURL("  http://192.168.1.20:7878// "), "http://192.168.1.20:7878")
        XCTAssertEqual(ArrHTTPClient.normalizeBaseURL("https://arr.example.com/sonarr/api/v3/"), "https://arr.example.com/sonarr")
        XCTAssertNil(ArrHTTPClient.normalizeBaseURL(""))
        XCTAssertNil(ArrHTTPClient.normalizeBaseURL("   "))
    }

    // MARK: - Candidate mapping

    func testSonarrCandidateMapping() throws {
        let raw: [String: Any] = [
            "id": 0, "title": "Severance", "year": 2022, "tvdbId": 371980,
            "overview": "Mark leads a team...", "seasons": []
        ]
        let candidate = try XCTUnwrap(ArrClient.candidate(from: raw, service: .sonarr))
        XCTAssertEqual(candidate.title, "Severance")
        XCTAssertEqual(candidate.year, 2022)
        XCTAssertEqual(candidate.externalIDLabel, "TVDB 371980")
        XCTAssertEqual(candidate.externalID, 371980, "TVDB id is kept so the synced Sonarr library can be matched")
        XCTAssertNil(candidate.libraryID)
        XCTAssertEqual(candidate.displayTitle, "Severance (2022)")
        XCTAssertEqual(candidate.subtitleLine, "2022 · TVDB 371980")

        var existing = raw
        existing["id"] = 42
        XCTAssertEqual(ArrClient.candidate(from: existing, service: .sonarr)?.libraryID, 42, "A non-zero lookup id means it's already in the library")
    }

    func testRadarrCandidateMapping() throws {
        let raw: [String: Any] = [
            "id": 0, "title": "Inception", "year": 2010, "tmdbId": 27205, "imdbId": "tt1375666"
        ]
        let candidate = try XCTUnwrap(ArrClient.candidate(from: raw, service: .radarr))
        XCTAssertEqual(candidate.externalIDLabel, "TMDB 27205")
        XCTAssertEqual(candidate.externalID, 27205, "TMDB id is kept so the synced Radarr library can be matched")
        XCTAssertNil(candidate.libraryID)
        XCTAssertNil(candidate.overview)

        let imdbOnly: [String: Any] = ["title": "Rare Film", "year": 1999, "imdbId": "tt0000001"]
        XCTAssertEqual(ArrClient.candidate(from: imdbOnly, service: .radarr)?.externalIDLabel, "IMDb tt0000001")

        let noTitle: [String: Any] = ["year": 2020, "tmdbId": 1]
        XCTAssertNil(ArrClient.candidate(from: noTitle, service: .radarr))
    }

    // MARK: - Add payloads

    func testSonarrAddPayloadLayersDefaultsAndStripsID() throws {
        let raw: [String: Any] = [
            "id": 0, "title": "The Office", "year": 2005, "tvdbId": 73244,
            "qualityProfileId": 0, "rootFolderPath": "", "monitored": false,
            "addOptions": ["monitor": "all", "searchForMissingEpisodes": false] as [String: Any]
        ]
        let candidate = try XCTUnwrap(ArrClient.candidate(from: raw, service: .sonarr))
        let payload = ArrClient.sonarrAddPayload(
            candidate: candidate,
            qualityProfileId: 3,
            rootFolderPath: "/tv",
            monitor: .firstSeason,
            searchMissing: true
        )

        XCTAssertNil(payload["id"])
        XCTAssertEqual(payload["qualityProfileId"] as? Int, 3)
        XCTAssertEqual(payload["rootFolderPath"] as? String, "/tv")
        XCTAssertEqual(payload["monitored"] as? Bool, true)
        XCTAssertEqual(payload["seasonFolder"] as? Bool, true)
        XCTAssertEqual(payload["tvdbId"] as? Int, 73244)

        let options = try XCTUnwrap(payload["addOptions"] as? [String: Any])
        XCTAssertEqual(options["monitor"] as? String, "firstSeason")
        XCTAssertEqual(options["searchForMissingEpisodes"] as? Bool, true)
        XCTAssertEqual(options["ignoreEpisodesWithFiles"] as? Bool, false)
        XCTAssertEqual(options["ignoreEpisodesWithoutFiles"] as? Bool, false)

        // The candidate's raw lookup object is untouched.
        XCTAssertEqual(candidate.raw["id"] as? Int, 0)
        XCTAssertEqual(candidate.raw["rootFolderPath"] as? String, "")
    }

    func testRadarrAddPayloadLayersDefaultsAndStripsID() throws {
        let raw: [String: Any] = [
            "id": 7, "title": "Inception", "year": 2010, "tmdbId": 27205,
            "titleSlug": "inception-2010", "qualityProfileId": 0, "rootFolderPath": ""
        ]
        let candidate = try XCTUnwrap(ArrClient.candidate(from: raw, service: .radarr))
        let payload = ArrClient.radarrAddPayload(
            candidate: candidate,
            qualityProfileId: 2,
            rootFolderPath: "/movies",
            availability: .released,
            searchOnAdd: true
        )

        XCTAssertNil(payload["id"])
        XCTAssertEqual(payload["qualityProfileId"] as? Int, 2)
        XCTAssertEqual(payload["rootFolderPath"] as? String, "/movies")
        XCTAssertEqual(payload["monitored"] as? Bool, true)
        XCTAssertEqual(payload["minimumAvailability"] as? String, "released")
        XCTAssertEqual(payload["titleSlug"] as? String, "inception-2010")
        XCTAssertEqual(payload["tmdbId"] as? Int, 27205)

        let options = try XCTUnwrap(payload["addOptions"] as? [String: Any])
        XCTAssertEqual(options["searchForMovie"] as? Bool, true)
    }

    func testArrClientRequiresURLAndKey() {
        XCTAssertNil(ArrClient(service: .sonarr, baseURL: "", apiKey: "abc"))
        XCTAssertNil(ArrClient(service: .sonarr, baseURL: "sonarr.home:8989", apiKey: "   "))
        XCTAssertNotNil(ArrClient(service: .sonarr, baseURL: "sonarr.home:8989", apiKey: "abc"))
    }

    // MARK: - Library decoding

    func testSonarrLibraryDecodingAndProgress() throws {
        let json = """
        [{
          "id": 201, "tvdbId": 371980, "title": "Severance", "year": 2022, "status": "continuing", "monitored": true,
          "seasons": [
            {"seasonNumber": 2, "monitored": true, "statistics": {"episodeFileCount": 4, "episodeCount": 10, "totalEpisodeCount": 10}},
            {"seasonNumber": 0, "monitored": false, "statistics": {"episodeFileCount": 0, "episodeCount": 0, "totalEpisodeCount": 0}},
            {"seasonNumber": 1, "monitored": true, "statistics": {"episodeFileCount": 9, "episodeCount": 9, "totalEpisodeCount": 9}}
          ],
          "statistics": {"episodeFileCount": 13, "episodeCount": 19, "totalEpisodeCount": 19}
        }, {
          "id": 204, "tvdbId": 55502, "title": "The Body", "year": 2026,
          "seasons": [{"seasonNumber": 1, "statistics": {"episodeFileCount": 0, "episodeCount": 0, "totalEpisodeCount": 8}}],
          "statistics": {"episodeFileCount": 0, "episodeCount": 0, "totalEpisodeCount": 8}
        }]
        """.data(using: .utf8)!
        let library = try JSONDecoder().decode([SonarrLibrarySeries].self, from: json)
        XCTAssertEqual(library.count, 2)

        let severance = library[0]
        XCTAssertEqual(severance.displayTitle, "Severance (2022)")
        XCTAssertEqual(severance.downloadedEpisodes, 13)
        XCTAssertEqual(severance.airedEpisodes, 19)
        XCTAssertFalse(severance.isComplete)
        XCTAssertEqual(severance.visibleSeasons.map(\.seasonNumber), [1, 2], "Seasons sorted ascending; empty Specials hidden")
        XCTAssertTrue(severance.visibleSeasons[0].isComplete)
        XCTAssertEqual(severance.visibleSeasons[1].episodeFileCount, 4)
        XCTAssertEqual(severance.visibleSeasons[1].episodeTotalForDisplay, 10)

        let body = library[1]
        XCTAssertEqual(body.downloadedEpisodes, 0)
        // A season that hasn't aired yet falls back to its total episode count.
        XCTAssertEqual(body.visibleSeasons.first?.episodeTotalForDisplay, 8)
        XCTAssertFalse(body.isComplete)
    }

    func testRadarrLibraryDecodingAndDownloadState() throws {
        let json = """
        [{"id": 101, "tmdbId": 693134, "title": "Dune: Part Two", "year": 2024, "hasFile": true, "monitored": true, "status": "released", "sizeOnDisk": 4200000000},
         {"id": 104, "tmdbId": 999001, "title": "Jumanji: Open World", "year": 2026, "hasFile": false, "monitored": true, "status": "released", "sizeOnDisk": 0},
         {"id": 105, "title": "Legacy Entry", "year": 2001, "movieFileId": 12, "monitored": false}]
        """.data(using: .utf8)!
        let library = try JSONDecoder().decode([RadarrLibraryMovie].self, from: json)
        XCTAssertEqual(library.count, 3)
        XCTAssertTrue(library[0].isDownloaded)
        XCTAssertEqual(library[0].sizeBytes, 4_200_000_000)
        XCTAssertEqual(library[0].displayTitle, "Dune: Part Two (2024)")
        XCTAssertFalse(library[1].isDownloaded)
        XCTAssertTrue(library[1].isMonitored)
        XCTAssertTrue(library[2].isDownloaded, "Older responses without hasFile fall back to movieFileId")
        XCTAssertFalse(library[2].isMonitored)
    }
}
