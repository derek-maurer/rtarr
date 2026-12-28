import XCTest
@testable import RTarr

final class LibraryMatcherTests: XCTestCase {

    private func series(
        _ title: String, _ year: Int, tvdb: Int, libraryID: Int? = nil,
        originalTitle: String? = nil, alternateTitles: [String] = []
    ) -> SonarrLibrarySeries {
        SonarrLibrarySeries(
            id: libraryID ?? tvdb, tvdbId: tvdb, title: title, year: year, status: nil, monitored: true,
            path: nil, seasons: [], statistics: nil,
            originalTitle: originalTitle,
            alternateTitles: alternateTitles.isEmpty ? nil : alternateTitles.map { ArrAlternateTitle(title: $0) }
        )
    }

    private func movie(
        _ title: String, _ year: Int, tmdb: Int, libraryID: Int? = nil,
        originalTitle: String? = nil, alternateTitles: [String] = []
    ) -> RadarrLibraryMovie {
        RadarrLibraryMovie(
            id: libraryID ?? tmdb, tmdbId: tmdb, imdbId: nil, title: title, year: year, hasFile: true,
            movieFileId: 1, monitored: true, status: nil, sizeOnDisk: 0, path: nil,
            originalTitle: originalTitle,
            alternateTitles: alternateTitles.isEmpty ? nil : alternateTitles.map { ArrAlternateTitle(title: $0) }
        )
    }

    private func matchedMovie(_ status: LibraryItemStatus?) -> RadarrLibraryMovie? {
        guard case .movie(let movie) = status else { return nil }
        return movie
    }

    private func matchedSeries(_ status: LibraryItemStatus?) -> SonarrLibrarySeries? {
        guard case .series(let series) = status else { return nil }
        return series
    }

    func testSingleExactTitleMatchesEvenWhenRTReleaseYearDiffers() {
        // RT labels streaming/re-release dates, e.g. "Streaming Nov 28, 2023" for a 2023 film is fine,
        // but an older film re-released later must still match the only library entry with that title.
        let library = [movie("The Holdovers", 2023, tmdb: 840430)]
        let match = matchedMovie(LibraryMatcher.match(title: "The Holdovers", year: 2026, kind: .movie, sonarr: [], radarr: library))
        XCTAssertEqual(match?.tmdbId, 840430)
    }

    func testTitleNormalizationMatchesPunctuationAndCase() {
        let library = [movie("Spider-Man: Brand New Day", 2026, tmdb: 969681)]
        let match = matchedMovie(LibraryMatcher.match(title: "spider man brand new day", year: 2026, kind: .movie, sonarr: [], radarr: library))
        XCTAssertEqual(match?.tmdbId, 969681)
    }

    func testTwoSameTitleMoviesNeedYearToDisambiguate() {
        let library = [movie("Dune", 1984, tmdb: 841), movie("Dune", 2021, tmdb: 438631)]
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(title: "Dune", year: 2021, kind: .movie, sonarr: [], radarr: library))?.tmdbId, 438631)
        XCTAssertNil(LibraryMatcher.match(title: "Dune", year: nil, kind: .movie, sonarr: [], radarr: library), "Two remakes and no year: decline to guess")
        XCTAssertNil(LibraryMatcher.match(title: "Dune", year: 2027, kind: .movie, sonarr: [], radarr: library), "Year outside ±1 of both remakes: no match")
    }

    func testTVMatchesSingleTitleWithoutYear() {
        let library = [series("Severance", 2022, tvdb: 371980)]
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(title: "Severance", year: nil, kind: .tvSeries, sonarr: library, radarr: []))?.tvdbId, 371980)
    }

    func testTVRemakesNeedYearToDisambiguate() {
        let library = [series("The Office", 2005, tvdb: 73244), series("The Office", 2001, tvdb: 78107)]
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(title: "The Office", year: 2005, kind: .tvSeries, sonarr: library, radarr: []))?.tvdbId, 73244)
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(title: "The Office", year: 2001, kind: .tvSeries, sonarr: library, radarr: []))?.tvdbId, 78107)
        XCTAssertNil(LibraryMatcher.match(title: "The Office", year: nil, kind: .tvSeries, sonarr: library, radarr: []))
    }

    func testKindsDoNotCrossMatch() {
        let movies = [movie("Severance", 2006, tmdb: 100)]
        XCTAssertNil(LibraryMatcher.match(title: "Severance", year: 2006, kind: .tvSeries, sonarr: [], radarr: movies))
        XCTAssertNotNil(LibraryMatcher.match(title: "Severance", year: 2006, kind: .movie, sonarr: [], radarr: movies))
        XCTAssertNil(LibraryMatcher.match(title: "Nonexistent", year: nil, kind: .movie, sonarr: [], radarr: movies))
    }

    // MARK: Alternate titles, original titles and learned aliases

    func testAlternateTitleMatchesWhenServerTitleDiffers() {
        // Radarr/Sonarr `alternateTitles` (e.g. UK/US or original titles) link an RT title to a
        // differently-named library item without any lookup.
        let library = [series("Harry Potter", 2026, tvdb: 433637, alternateTitles: ["Harry Potter and the Philosopher's Stone"])]
        let match = matchedSeries(LibraryMatcher.match(
            title: "Harry Potter and the Philosopher's Stone", year: 2026, kind: .tvSeries, sonarr: library, radarr: []
        ))
        XCTAssertEqual(match?.tvdbId, 433637)
        // TV browse rows carry no year; a single alternate-title match still works.
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(
            title: "Harry Potter and the Philosopher's Stone", year: nil, kind: .tvSeries, sonarr: library, radarr: []
        ))?.tvdbId, 433637)
    }

    func testOriginalAndAlternateTitlesMatchMovies() {
        let library = [movie("Spirited Away", 2001, tmdb: 129, originalTitle: "Sen to Chihiro no kamikakushi", alternateTitles: ["Spirited Away: Hayao Miyazaki"])]
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(
            title: "Sen to Chihiro no kamikakushi", year: 2001, kind: .movie, sonarr: [], radarr: library
        ))?.tmdbId, 129)
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(
            title: "Spirited Away: Hayao Miyazaki", year: 2001, kind: .movie, sonarr: [], radarr: library
        ))?.tmdbId, 129)
    }

    func testPrimaryTitleMatchWinsOverAnotherEntryAlternateTitle() {
        // "The Office" (US, 2005) is titled exactly that; "The Office UK" lists "The Office" as an
        // alternate. The primary-title match must win instead of turning into an ambiguous pair.
        let library = [
            series("The Office", 2005, tvdb: 73244, libraryID: 202),
            series("The Office UK", 2001, tvdb: 78107, libraryID: 203, alternateTitles: ["The Office"])
        ]
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(
            title: "The Office", year: 2005, kind: .tvSeries, sonarr: library, radarr: []
        ))?.id, 202)
    }

    func testLearnedAliasMatchesDifferentlyNamedShow() {
        // What Sonarr returns for TVDB 433637 is titled "Harry Potter" with no alternate titles;
        // after a lookup confirmed the library show, the alias lets list rows show ✓.
        let library = [series("Harry Potter", 2026, tvdb: 433637, libraryID: 205)]
        let aliases = [LibraryAlias(
            titleKey: MatchResolver.normalize("Harry Potter and the Philosopher's Stone"),
            kind: .tvSeries, rtYear: 2026, libraryID: 205
        )]
        // TV browse row: no year.
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(
            title: "Harry Potter and the Philosopher's Stone", year: nil, kind: .tvSeries, sonarr: library, radarr: [], aliases: aliases
        ))?.tvdbId, 433637)
        // Detail / search row: year known and compatible.
        XCTAssertEqual(matchedSeries(LibraryMatcher.match(
            title: "Harry Potter and the Philosopher's Stone", year: 2026, kind: .tvSeries, sonarr: library, radarr: [], aliases: aliases
        ))?.tvdbId, 433637)
        // Wrong kind never uses the alias.
        XCTAssertNil(LibraryMatcher.match(
            title: "Harry Potter and the Philosopher's Stone", year: 2026, kind: .movie, sonarr: library, radarr: [], aliases: aliases
        ))
    }

    func testAliasYearMustAgreeSoRemakesDoNotInheritCheckmarks() {
        let library = [
            movie("Dune", 1984, tmdb: 841, libraryID: 301),
            movie("Dune", 2021, tmdb: 438631, libraryID: 302)
        ]
        let aliases = [LibraryAlias(titleKey: "dune", kind: .movie, rtYear: 2021, libraryID: 302)]
        // 2021 RT row → alias picks the 2021 movie.
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(
            title: "Dune", year: 2021, kind: .movie, sonarr: [], radarr: library, aliases: aliases
        ))?.tmdbId, 438631)
        // 1984 RT row must not use the 2021 alias; direct title matching picks 1984 instead.
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(
            title: "Dune", year: 1984, kind: .movie, sonarr: [], radarr: library, aliases: aliases
        ))?.tmdbId, 841)
        // A 2024 RT release has no alias/remake match.
        XCTAssertNil(LibraryMatcher.match(
            title: "Dune", year: 2024, kind: .movie, sonarr: [], radarr: library, aliases: aliases
        ))
        // No RT year but two different library ids across aliases → decline.
        let conflicting = [
            LibraryAlias(titleKey: "dune", kind: .movie, rtYear: 1984, libraryID: 301),
            LibraryAlias(titleKey: "dune", kind: .movie, rtYear: 2021, libraryID: 302)
        ]
        XCTAssertNil(matchedMovie(LibraryMatcher.match(
            title: "Dune", year: nil, kind: .movie, sonarr: [], radarr: library, aliases: conflicting
        )))
    }

    func testRepeatedAlternateTitlesDoNotDuplicateTheSameLibraryEntry() {
        // A movie whose originalTitle / alternateTitles repeat its own title (or each other) must
        // appear once in the index — duplicates would look like two same-title entries and make
        // the year tie-break decline the match.
        let library = [movie(
            "Dune", 2021, tmdb: 438631, originalTitle: "Dune",
            alternateTitles: ["Dune", "Dune: Part One", "Dune: Part One"]
        )]
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(
            title: "Dune: Part One", year: 2021, kind: .movie, sonarr: [], radarr: library
        ))?.tmdbId, 438631)
        XCTAssertEqual(matchedMovie(LibraryMatcher.match(
            title: "Dune", year: 2021, kind: .movie, sonarr: [], radarr: library
        ))?.tmdbId, 438631)
    }

    func testStaleAliasIsIgnoredWhenLibraryItemIsGone() {
        let library = [series("Severance", 2022, tvdb: 371980, libraryID: 201)]
        let aliases = [LibraryAlias(titleKey: "some other name", kind: .tvSeries, rtYear: 2022, libraryID: 999)]
        XCTAssertNil(LibraryMatcher.match(
            title: "Some Other Name", year: 2022, kind: .tvSeries, sonarr: library, radarr: [], aliases: aliases
        ))
    }
}

final class LibraryCacheTests: XCTestCase {

    func testSnapshotRoundTripAndClear() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rtarr-cache-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        XCTAssertNil(LibraryCache.load(from: directory))

        let sonarrSynced = Date(timeIntervalSince1970: 1_700_000_000)
        let radarrSynced = Date(timeIntervalSince1970: 1_700_003_600)
        let snapshot = LibraryCacheSnapshot(
            sonarr: [SonarrLibrarySeries(
                id: 201, tvdbId: 371980, title: "Severance", year: 2022, status: "continuing", monitored: true,
                path: "F:\\TVShows\\Severance (2022)",
                seasons: [SonarrLibrarySeason(seasonNumber: 1, monitored: true, statistics: SonarrLibraryStatistics(episodeFileCount: 9, episodeCount: 9, totalEpisodeCount: 9, sizeOnDisk: 9_000_000_000))],
                statistics: SonarrLibraryStatistics(episodeFileCount: 9, episodeCount: 9, totalEpisodeCount: 9, sizeOnDisk: 9_000_000_000),
                alternateTitles: [ArrAlternateTitle(title: "Severance (US)")]
            )],
            radarr: [RadarrLibraryMovie(
                id: 101, tmdbId: 693134, imdbId: nil, title: "Dune: Part Two", year: 2024, hasFile: true,
                movieFileId: 1101, monitored: true, status: "released", sizeOnDisk: 4_200_000_000, path: "F:\\Movies\\Dune: Part Two (2024)",
                originalTitle: "Dune: Part Two"
            )],
            sonarrSyncedAt: sonarrSynced,
            radarrSyncedAt: radarrSynced,
            aliases: [LibraryAlias(titleKey: "harry potter and the philosophers stone", kind: .tvSeries, rtYear: 2026, libraryID: 201)]
        )
        LibraryCache.save(snapshot, to: directory)

        let loaded = try XCTUnwrap(LibraryCache.load(from: directory))
        XCTAssertEqual(loaded, snapshot)
        XCTAssertEqual(loaded.sonarr.first?.tvdbId, 371980)
        XCTAssertEqual(loaded.sonarr.first?.alternateTitles?.first?.title, "Severance (US)")
        XCTAssertEqual(loaded.radarr.first?.tmdbId, 693134)
        XCTAssertEqual(loaded.radarr.first?.isDownloaded, true)
        XCTAssertEqual(loaded.sonarrSyncedAt, sonarrSynced)
        XCTAssertEqual(loaded.aliases?.first?.libraryID, 201)
        XCTAssertEqual(loaded.aliases?.first?.rtYear, 2026)

        LibraryCache.clear(directory: directory)
        XCTAssertNil(LibraryCache.load(from: directory))
    }

    func testOlderCacheFileWithoutAliasesStillDecodes() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rtarr-cache-legacy-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let legacy = """
        {"sonarr":[{"id":201,"tvdbId":371980,"title":"Severance","year":2022,"seasons":[],"statistics":{"episodeFileCount":9,"episodeCount":9,"totalEpisodeCount":9,"sizeOnDisk":100}}],"radarr":[{"id":101,"tmdbId":693134,"title":"Dune: Part Two","year":2024,"hasFile":true,"movieFileId":1,"monitored":true,"sizeOnDisk":10}],"sonarrSyncedAt":0,"radarrSyncedAt":0}
        """
        try Data(legacy.utf8).write(to: directory.appendingPathComponent("library-cache.json"))

        let loaded = try XCTUnwrap(LibraryCache.load(from: directory))
        XCTAssertEqual(loaded.sonarr.first?.title, "Severance")
        XCTAssertNil(loaded.aliases)
        XCTAssertNil(loaded.sonarr.first?.alternateTitles)
    }
}
