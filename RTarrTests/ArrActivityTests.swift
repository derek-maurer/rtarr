import XCTest
@testable import RTarr

final class ArrActivityTests: XCTestCase {

    // MARK: - Queue

    private func queueItem(_ json: String, service: ArrService = .sonarr) throws -> QueueItem {
        let record = try JSONDecoder().decode(ArrQueueRecord.self, from: Data(json.utf8))
        return QueueItem(id: "\(service.rawValue)-\(record.id)", service: service, record: record)
    }

    func testSonarrQueueRecordDecodingAndProgress() throws {
        let item = try queueItem("""
        {
          "id": 9101, "title": "Severance.S02E05.1080p.WEB-DL.DDP5.1.H.264-NTb", "status": "downloading",
          "trackedDownloadStatus": "ok", "trackedDownloadState": "downloading",
          "downloadClient": "qBittorrent", "indexer": "NZBgeek", "protocol": "usenet",
          "size": 3200000000, "sizeleft": 1280000000, "timeleft": "00:06:45",
          "seriesId": 201, "episodeId": 201019,
          "series": {"title": "Severance", "year": 2022},
          "episode": {"seasonNumber": 2, "episodeNumber": 5, "title": "Trojan's Horse"},
          "quality": {"quality": {"name": "WEBDL-1080p"}}
        }
        """)

        XCTAssertEqual(item.displayTitle, "Severance")
        XCTAssertEqual(item.displayTitleWithYear, "Severance (2022)")
        XCTAssertEqual(item.episodeLine, "S02E05 · Trojan's Horse")
        XCTAssertEqual(item.releaseTitle, "Severance.S02E05.1080p.WEB-DL.DDP5.1.H.264-NTb")
        XCTAssertEqual(try XCTUnwrap(item.progress), 0.6, accuracy: 0.001)
        XCTAssertEqual(item.progressPercentText, "60%")
        XCTAssertEqual(item.etaText, "6 min left")
        XCTAssertTrue(item.leftText?.hasSuffix("GB left") == true)
        XCTAssertEqual(item.clientLine, "qBittorrent · NZBgeek")
        XCTAssertEqual(item.statusDisplay.label, "Downloading")
        XCTAssertEqual(item.statusDisplay.style, .downloading)
        XCTAssertEqual(item.sortRank, 0)
        XCTAssertEqual(item.statsLine?.contains("60%"), true)
        XCTAssertEqual(item.statsLine?.contains("6 min left"), true)
    }

    func testQueueStatusMappingAndOrdering() throws {
        let importing = try queueItem("""
        {"id": 1, "title": "Release.Name", "status": "completed", "trackedDownloadState": "importPending",
         "size": 1000, "sizeleft": 0, "movie": {"title": "Some Movie", "year": 2026}}
        """, service: .radarr)
        XCTAssertEqual(importing.displayTitleWithYear, "Some Movie (2026)")
        XCTAssertEqual(importing.statusDisplay.label, "Importing")
        XCTAssertEqual(importing.statusDisplay.style, .downloading)
        XCTAssertNil(importing.episodeLine)

        let queued = try queueItem("""
        {"id": 2, "title": "Other.Release", "status": "queued", "size": 1000, "sizeleft": 1000,
         "series": {"title": "Some Show", "year": 2020}, "episode": {"seasonNumber": 1, "episodeNumber": 2}}
        """)
        XCTAssertEqual(queued.statusDisplay.label, "Queued")
        XCTAssertEqual(queued.episodeLine, "S01E02")
        XCTAssertEqual(queued.progress, 0)
        XCTAssertGreaterThan(queued.sortRank, importing.sortRank, "Downloading/importing sorts before queued")

        let failed = try queueItem("""
        {"id": 3, "title": "Bad.Release", "status": "failed", "errorMessage": "Import failed",
         "series": {"title": "Some Show", "year": 2020}}
        """)
        XCTAssertEqual(failed.statusDisplay.label, "Failed")
        XCTAssertEqual(failed.statusDisplay.style, .failed)
        XCTAssertEqual(failed.errorText, "Import failed")
        XCTAssertEqual(failed.etaText, nil)
    }

    // MARK: - File-level details

    func testEpisodeAndFileDecoding() throws {
        let episode = try JSONDecoder().decode(SonarrEpisode.self, from: Data("""
        {"id": 201001, "seasonNumber": 1, "episodeNumber": 1, "title": "Good News About Hell",
         "airDateUtc": "2022-02-18T02:00:00Z", "hasFile": true, "monitored": true, "episodeFileId": 201001}
        """.utf8))
        XCTAssertTrue(episode.isDownloaded)
        XCTAssertEqual(episode.displayCode, "S01E01")
        XCTAssertEqual(episode.displayTitle, "Good News About Hell")

        let missing = try JSONDecoder().decode(SonarrEpisode.self, from: Data("""
        {"id": 201019, "seasonNumber": 2, "episodeNumber": 5, "title": "", "hasFile": false, "monitored": true, "episodeFileId": 0}
        """.utf8))
        XCTAssertFalse(missing.isDownloaded)
        XCTAssertEqual(missing.displayTitle, "Episode 5")

        let file = try JSONDecoder().decode(SonarrEpisodeFile.self, from: Data("""
        {"id": 201001, "seriesId": 201, "seasonNumber": 1,
         "relativePath": "Season 1/Severance - S01E01 - Good News About Hell WEBDL-1080p.mkv",
         "size": 1337000000, "dateAdded": "2026-12-11T18:30:00Z", "releaseGroup": "NTb",
         "quality": {"quality": {"id": 1, "name": "WEBDL-1080p"}},
         "mediaInfo": {"videoCodec": "H.264", "audioCodec": "AAC", "audioChannels": 5.1, "subtitles": "English", "videoBitDepth": 8}}
        """.utf8))
        XCTAssertEqual(file.qualityName, "WEBDL-1080p")
        XCTAssertEqual(file.size, 1_337_000_000)
        XCTAssertEqual(file.mediaInfo?.videoCodec, "H.264")
        XCTAssertEqual(file.mediaInfo?.audioChannels, 5.1)
        XCTAssertEqual(file.releaseGroup, "NTb")
        XCTAssertEqual(ArrDateFormat.shortDate(file.dateAdded), "Dec 11, 2026")
    }

    func testMovieFileDecoding() throws {
        let file = try JSONDecoder().decode(RadarrMovieFile.self, from: Data("""
        {"id": 1101, "movieId": 101, "relativePath": "Dune: Part Two (2024) {tmdb-693134} [WEBDL-1080p][H.264]-NTb.mkv",
         "size": 4200000000, "dateAdded": "2026-12-18T20:15:00Z", "releaseGroup": "NTb", "edition": "IMAX",
         "quality": {"quality": {"name": "WEBDL-1080p"}},
         "mediaInfo": {"videoCodec": "H.264", "audioCodec": "EAC3", "audioChannels": 5.1, "videoDynamicRangeType": "HDR10", "videoBitDepth": 10}}
        """.utf8))
        XCTAssertEqual(file.qualityName, "WEBDL-1080p")
        XCTAssertEqual(file.edition, "IMAX")
        XCTAssertEqual(file.size, 4_200_000_000)
        XCTAssertEqual(file.mediaInfo?.videoBitDepth, 10)
        XCTAssertEqual(file.movieId, 101)
    }

    // MARK: - Calendar / schedule

    func testScheduleBuilderFiltersWindowAndMapsReleases() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)))
        let end = try XCTUnwrap(calendar.date(byAdding: .day, value: 60, to: start))

        let episodes = try JSONDecoder().decode([SonarrCalendarEpisode].self, from: Data("""
        [
          {"id": 1, "seriesId": 201, "seasonNumber": 2, "episodeNumber": 6, "title": "Attila",
           "airDateUtc": "2026-12-29T02:00:00Z", "hasFile": false, "monitored": true,
           "series": {"title": "Severance", "year": 2022}},
          {"id": 2, "seriesId": 201, "seasonNumber": 2, "episodeNumber": 9, "title": "Too Far",
           "airDateUtc": "2027-06-01T02:00:00Z", "hasFile": false, "monitored": true,
           "series": {"title": "Severance", "year": 2022}}
        ]
        """.utf8))
        let episodeEvents = ScheduleBuilder.events(fromEpisodes: episodes, start: start, end: end, calendar: calendar)
        XCTAssertEqual(episodeEvents.count, 1)
        guard case .tvEpisode(let seriesTitle, let season, let number, let title, let hasFile) = episodeEvents[0].kind else {
            return XCTFail("Expected a TV episode event")
        }
        XCTAssertEqual(seriesTitle, "Severance")
        XCTAssertEqual(season, 2)
        XCTAssertEqual(number, 6)
        XCTAssertEqual(title, "Attila")
        XCTAssertFalse(hasFile)
        XCTAssertEqual(episodeEvents[0].service, .sonarr)

        let movies = try JSONDecoder().decode([RadarrCalendarMovie].self, from: Data("""
        [
          {"id": 104, "title": "Jumanji: Open World", "year": 2026,
           "inCinemas": "2026-12-01T00:00:00Z", "digitalRelease": "2027-01-01T00:00:00Z", "physicalRelease": "2027-01-15T00:00:00Z"},
          {"id": 302, "title": "The Debut", "year": 2026, "inCinemas": "2026-12-26T00:00:00Z", "digitalRelease": "2026-12-30T00:00:00Z"},
          {"id": 303, "title": "Too Far Movie", "year": 2027, "digitalRelease": "2027-08-01T00:00:00Z"}
        ]
        """.utf8))
        let movieEvents = ScheduleBuilder.events(fromMovies: movies, start: start, end: end, calendar: calendar)
        // Jumanji: inCinemas is before the window; digital + physical are inside → 2 events.
        // The Debut: inCinemas before the window; digital inside → 1 event. Too Far Movie excluded.
        XCTAssertEqual(movieEvents.count, 3)
        XCTAssertEqual(movieEvents.filter { $0.id == "movie-104-Digital" }.count, 1)
        XCTAssertEqual(movieEvents.filter { $0.id == "movie-104-Physical" }.count, 1)
        let debut = try XCTUnwrap(movieEvents.first { $0.id == "movie-302-Digital" })
        guard case .movieRelease(let title, let year, let label) = debut.kind else {
            return XCTFail("Expected a movie release event")
        }
        XCTAssertEqual(title, "The Debut")
        XCTAssertEqual(year, 2026)
        XCTAssertEqual(label, "Digital")
        XCTAssertEqual(debut.service, .radarr)
    }

    func testAPIDateAndLocalDayHelpers() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        // Radarr's date-only value keeps its calendar day regardless of timezone.
        let day = try XCTUnwrap(ArrDateFormat.localDay(fromAPIDateString: "2026-12-25T00:00:00Z", calendar: calendar))
        let components = calendar.dateComponents([.year, .month, .day], from: day)
        XCTAssertEqual(components.year, 2026)
        XCTAssertEqual(components.month, 12)
        XCTAssertEqual(components.day, 25)
        XCTAssertNil(ArrDateFormat.localDay(fromAPIDateString: nil, calendar: calendar))
    }
}
