import XCTest

/// End-to-end smoke test against live Rotten Tomatoes and the local mock Sonarr/Radarr server
/// (`tools/mock_arr_server.py` on 127.0.0.1:8787). Run with `scripts/uitest.sh` or:
///   python3 tools/mock_arr_server.py & xcodebuild test ... -only-testing:RTarrUITests
@MainActor
final class RTarrUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testBrowseSearchSettingsAndAddFlow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-rtarrResetSettings"]
        app.launch()

        // 1. Movies list loads real RT data (newest/popular list starts with Avengers: Doomsday).
        XCTAssertTrue(app.staticTexts["Movies"].waitForExistence(timeout: 15))
        let avengersAdd = app.buttons["quick-add-/m/avengers_doomsday"]
        XCTAssertTrue(avengersAdd.waitForExistence(timeout: 25), "Movies list should load from Rotten Tomatoes")
        snapshot(app, "01-movies")

        // 2. TV tab loads the show list.
        tapTab("TV", app: app)
        XCTAssertTrue(app.staticTexts["TV Shows"].waitForExistence(timeout: 5))
        let firstTVAdd = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'quick-add-/tv/'")).firstMatch
        XCTAssertTrue(firstTVAdd.waitForExistence(timeout: 25), "TV list should load from Rotten Tomatoes")
        snapshot(app, "02-tv")

        // 3. Search finds a movie, and its detail renders scores + match card.
        tapTab("Search", app: app)
        let searchField = app.textFields["Movies & TV shows"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("inception\n")
        let inceptionRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inception, Movie'")).firstMatch
        XCTAssertTrue(inceptionRow.waitForExistence(timeout: 20), "Search should return Inception")
        snapshot(app, "03-search")
        inceptionRow.tap()
        XCTAssertTrue(app.staticTexts["Synopsis"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Tomatometer"].exists)
        XCTAssertTrue(app.buttons["Set Up Radarr"].waitForExistence(timeout: 10), "Unconfigured Radarr should offer setup instead of Add")
        snapshot(app, "04-detail-unconfigured")
        tapBack(app: app)
        XCTAssertTrue(inceptionRow.waitForExistence(timeout: 5))

        // 4. Settings: connect Radarr and Sonarr to the mock server.
        tapTab("Settings", app: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        snapshot(app, "05-settings")

        connect(service: "Radarr", placeholder: "http://radarr.home:7878", path: "radarr", app: app, snapshotName: "06-radarr-connected")
        connect(service: "Sonarr", placeholder: "http://sonarr.home:8989", path: "sonarr", app: app, snapshotName: "07-sonarr-connected")
        snapshot(app, "08-settings-connected")

        // 5. Library checkmarks come from the synced server library, before any detail is opened.
        tapTab("Movies", app: app)
        XCTAssertTrue(avengersAdd.waitForExistence(timeout: 20))
        app.buttons["At Home"].tap()
        let spideyAdd = app.buttons["quick-add-/m/spider_man_brand_new_day"]
        XCTAssertTrue(spideyAdd.waitForExistence(timeout: 25), "At Home list should load")
        waitForLabel("Added", on: spideyAdd, timeout: 5)
        XCTAssertEqual(spideyAdd.label, "Added", "A downloaded movie should show ✓ straight from the synced library")
        snapshot(app, "09-movies-library-checkmarks")

        // 5b. "New only" hides titles already added/in the library so only unadded ones remain.
        let newOnly = app.buttons["toggle-new-only"]
        XCTAssertTrue(newOnly.waitForExistence(timeout: 5), "Browse header should offer the New only filter")
        XCTAssertEqual(newOnly.value as? String, "Off")
        newOnly.tap()
        XCTAssertTrue(spideyAdd.waitForNonExistence(timeout: 5), "New only should hide a movie already in the library")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'new of'")).firstMatch.waitForExistence(timeout: 5))
        snapshot(app, "09-movies-new-only")
        newOnly.tap()
        XCTAssertTrue(spideyAdd.waitForExistence(timeout: 5), "Turning New only off should bring added titles back")
        XCTAssertEqual(newOnly.value as? String, "Off")

        app.buttons["In Theaters"].tap()
        XCTAssertTrue(avengersAdd.waitForExistence(timeout: 20))
        // Quick-add from the Movies list: auto-match → POST → ✓ + snackbar.
        avengersAdd.tap()
        waitForLabel("Added", on: avengersAdd, timeout: 20)
        snapshot(app, "09-movies-quick-add-success")

        // 6. Ambiguous lookup from the list opens the match picker; pick the 2021 Dune and add it.
        let duneAdd = app.buttons["quick-add-/m/dune_part_three"]
        XCTAssertTrue(duneAdd.waitForExistence(timeout: 10))
        duneAdd.tap()
        XCTAssertTrue(app.staticTexts["Choose the right movie"].waitForExistence(timeout: 20), "Ambiguous lookup should open the match picker")
        let pickerProfile = app.buttons["picker-quality-profile"]
        XCTAssertTrue(pickerProfile.waitForExistence(timeout: 5), "Match picker should expose the quality profile")
        XCTAssertTrue(pickerProfile.label.contains("HD-1080p"), "Settings default quality profile should be preselected")
        snapshot(app, "10-match-picker")
        let candidate = app.buttons["candidate-radarr-TMDB 438631-2021-Dune"]
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        candidate.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Dune (2021) to Radarr'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        waitForLabel("Added", on: duneAdd, timeout: 20)
        snapshot(app, "11-movies-picker-added")

        // 7. Quick-add from the TV tab (Sonarr) — use a row other than Harry Potter (covered in 7b).
        tapTab("TV", app: app)
        let tvState = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH 'quick-add-/tv/' AND identifier != %@",
            "quick-add-/tv/harry_potter_and_the_philosophers_stone"
        )).firstMatch
        XCTAssertTrue(tvState.waitForExistence(timeout: 20))
        if tvState.label == "Add" {
            tvState.tap()
            waitForLabel("Added", on: tvState, timeout: 20)
        }
        snapshot(app, "12-tv-quick-add-success")

        // 7b. RT calls the show "Harry Potter and the Philosopher's Stone" while Sonarr's library
        // entry is "Harry Potter" — no title-based checkmark. Opening the detail resolves the
        // lookup to the library show (already in Sonarr, no "Choose Match & Add"), and the mapping
        // is remembered so the list row shows ✓ even after a cold relaunch.
        let hpRow = app.buttons.matching(NSPredicate(
            format: "label BEGINSWITH %@",
            "Harry Potter and the Philosopher's Stone, TV series"
        )).firstMatch
        XCTAssertTrue(hpRow.waitForExistence(timeout: 20), "TV Popular list should include Harry Potter")
        let hpAdd = app.buttons["quick-add-/tv/harry_potter_and_the_philosophers_stone"]
        XCTAssertTrue(hpAdd.waitForExistence(timeout: 5))
        XCTAssertNotEqual(hpAdd.label, "Added", "A differently-named Sonarr show can't be matched by title alone")
        hpRow.tap()
        XCTAssertTrue(app.staticTexts["Already in Sonarr"].waitForExistence(timeout: 20), "Detail should recognise the show in Sonarr without asking to pick")
        XCTAssertTrue(app.staticTexts["Harry Potter (2026)"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["2 of 2 episodes"].waitForExistence(timeout: 10))
        snapshot(app, "12b-detail-sonarr-title-mismatch")
        tapBack(app: app)
        waitForLabel("Added", on: hpAdd, timeout: 10)

        // Cold relaunch (settings/Keychain/cache kept): the learned alias is persisted with the
        // library cache, so the list row still shows ✓ without opening the detail again.
        app.terminate()
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.staticTexts["Movies"].waitForExistence(timeout: 15))
        tapTab("TV", app: app)
        let hpAddAfterLaunch = app.buttons["quick-add-/tv/harry_potter_and_the_philosophers_stone"]
        XCTAssertTrue(hpAddAfterLaunch.waitForExistence(timeout: 25), "TV list should load after relaunch")
        waitForLabel("Added", on: hpAddAfterLaunch, timeout: 10)
        snapshot(app, "12b-tv-alias-checkmark")

        // 8. Configured detail screen: auto-match card + Add to Radarr → Added state.
        tapTab("Search", app: app)
        let inceptionRow2 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Inception, Movie'")).firstMatch
        if !inceptionRow2.waitForExistence(timeout: 5) {
            // The search tab was recreated — type the query again.
            let searchField2 = app.textFields["Movies & TV shows"]
            XCTAssertTrue(searchField2.waitForExistence(timeout: 5))
            searchField2.tap()
            searchField2.typeText("inception\n")
        }
        XCTAssertTrue(inceptionRow2.waitForExistence(timeout: 20))
        inceptionRow2.tap()
        XCTAssertTrue(app.staticTexts["Synopsis"].waitForExistence(timeout: 20))
        let addButton = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Add to Radarr'")).firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 15), "Configured Radarr should auto-match Inception")

        // 8a. Trailer: scraped from the RT detail page and played full-screen with AVPlayer.
        let watchTrailer = app.buttons["watch-trailer"]
        XCTAssertTrue(watchTrailer.waitForExistence(timeout: 5), "Detail should offer the trailer parsed from the RT page")
        watchTrailer.tap()
        let closeTrailer = app.buttons["trailer-close"]
        XCTAssertTrue(closeTrailer.waitForExistence(timeout: 10), "Trailer player should present full screen")
        Thread.sleep(forTimeInterval: 2)
        snapshot(app, "13-detail-trailer")
        closeTrailer.tap()
        XCTAssertTrue(watchTrailer.waitForExistence(timeout: 10), "Closing the trailer should return to the detail screen")

        // Pick a quality profile for this add (default comes from Settings; profiles come from Radarr).
        let qualityPicker = app.buttons["quality-profile-picker"]
        XCTAssertTrue(qualityPicker.waitForExistence(timeout: 10), "Detail should offer a quality profile picker")
        XCTAssertTrue(qualityPicker.label.contains("HD-1080p"), "Settings default quality profile should be preselected")
        qualityPicker.tap()
        let ultraHD = app.buttons["Ultra-HD"]
        XCTAssertTrue(ultraHD.waitForExistence(timeout: 5), "Quality profiles from Radarr should be listed")
        ultraHD.tap()
        waitForLabelContaining("Ultra-HD", on: qualityPicker, timeout: 5)
        snapshot(app, "13-detail-auto-matched")

        addButton.tap()
        XCTAssertTrue(app.staticTexts["Added to Radarr"].waitForExistence(timeout: 20), "Detail button should flip to the added state")
        XCTAssertTrue(app.staticTexts["Ultra-HD"].exists, "The chosen quality profile should be shown on the added match card")
        snapshot(app, "14-detail-added")

        // 9. After the add, the library refresh surfaces the new movie's server status.
        XCTAssertTrue(app.staticTexts["ON YOUR SERVER"].waitForExistence(timeout: 15), "Freshly added movie should show its server status")
        XCTAssertTrue(app.staticTexts["Not downloaded"].exists)
        snapshot(app, "15-detail-added-on-server")

        // 10. A show already in Sonarr: detail shows Already in Sonarr + season/episode progress.
        tapBack(app: app)
        let searchField3 = app.textFields["Movies & TV shows"]
        XCTAssertTrue(searchField3.waitForExistence(timeout: 5))
        if app.buttons["Clear search"].exists {
            app.buttons["Clear search"].tap()
        }
        searchField3.tap()
        searchField3.typeText("severance\n")
        let severanceRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Severance, TV series'")).firstMatch
        XCTAssertTrue(severanceRow.waitForExistence(timeout: 20), "Search should return Severance")
        severanceRow.tap()
        XCTAssertTrue(app.staticTexts["Synopsis"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Already in Sonarr"].waitForExistence(timeout: 15), "Detail should show the show is already in Sonarr")
        XCTAssertTrue(app.staticTexts["ON YOUR SERVER"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["13 of 19 episodes"].exists)
        XCTAssertTrue(app.staticTexts["9/9 episodes"].exists)
        XCTAssertTrue(app.staticTexts["4/10 episodes"].exists)
        snapshot(app, "16-detail-already-in-library")

        // 10b. Drill into the On Your Server card → episode list; expand S1E1 for file details.
        let serverCard = app.buttons["server-status-card"]
        XCTAssertTrue(serverCard.waitForExistence(timeout: 5))
        serverCard.tap()
        XCTAssertTrue(app.navigationBars["On Your Server"].waitForExistence(timeout: 10), "Server detail screen should push")
        XCTAssertTrue(app.staticTexts["Good News About Hell"].waitForExistence(timeout: 15), "Episodes should load from Sonarr")
        // Mock Sonarr ids: Severance is series 201; S1E1 has episode id 201000 (file id 201001).
        let episodeRow = app.buttons["episode-row-201000"]
        XCTAssertTrue(episodeRow.waitForExistence(timeout: 5))
        episodeRow.tap()
        XCTAssertTrue(app.staticTexts["Quality"].waitForExistence(timeout: 5), "Expanded episode should show file details")
        XCTAssertTrue(app.staticTexts["WEBDL-1080p"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'H.264'")).firstMatch.exists)
        let episodeFilePath = app.descendants(matching: .any).matching(identifier: "server-file-path").firstMatch
        XCTAssertTrue(episodeFilePath.waitForExistence(timeout: 3), "File name should be shown")
        XCTAssertTrue(episodeFilePath.label.contains("Severance - S01E01"), "File name should be shown")
        snapshot(app, "17-server-detail-episode")
        tapBack(app: app)
        XCTAssertTrue(app.staticTexts["ON YOUR SERVER"].waitForExistence(timeout: 8))
        tapBack(app: app)

        // Let the add snackbar auto-dismiss before the Activity screenshots.
        Thread.sleep(forTimeInterval: 5)

        // 11. Activity tab → Queue: Radarr + Sonarr downloads with live progress.
        tapTab("Activity", app: app)
        XCTAssertTrue(app.staticTexts["Activity"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Dune: Part Three (2026)"].waitForExistence(timeout: 15), "Radarr queue item should appear")
        XCTAssertTrue(app.staticTexts["Downloading"].exists)
        XCTAssertTrue(app.staticTexts["Severance (2022)"].exists)
        XCTAssertTrue(app.staticTexts["S02E05 · Trojan's Horse"].exists)
        XCTAssertTrue(app.staticTexts["Queued"].exists)
        snapshot(app, "18-activity-queue")

        // 12. Schedule: upcoming TV episodes and movie releases grouped by day.
        app.buttons["Schedule"].tap()
        XCTAssertTrue(app.staticTexts["TOMORROW"].waitForExistence(timeout: 15), "Schedule should group releases by day")
        XCTAssertTrue(app.staticTexts["Severance"].exists)
        XCTAssertTrue(app.staticTexts["S02E06 · Attila"].exists)
        XCTAssertTrue(app.staticTexts["The Debut (2026)"].exists)
        snapshot(app, "19-activity-schedule")

        // 13. Library: downloaded movies, movie file drill-down, and TV with expandable seasons.
        app.buttons["Library"].tap()
        XCTAssertTrue(app.staticTexts["Dune: Part Two (2024)"].waitForExistence(timeout: 15), "Radarr library should list downloaded movies")
        XCTAssertTrue(app.staticTexts["Downloaded"].exists)
        snapshot(app, "20-library-movies")

        let duneMovieRow = app.buttons["library-movie-101"]
        XCTAssertTrue(duneMovieRow.waitForExistence(timeout: 5))
        // Tap toward the leading edge of the row: on the iPhone Duo simulator a centre tap lands in
        // the system hinge/rail dead zone of the embedded library, while a leading tap activates the row.
        duneMovieRow.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["On Your Server"].waitForExistence(timeout: 10), "Movie file drill-down should push")
        XCTAssertTrue(app.staticTexts["FILE ON DISK"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Quality"].exists)
        XCTAssertTrue(app.staticTexts["WEBDL-1080p"].exists, "Movie file quality should be shown")
        let movieFilePath = app.descendants(matching: .any).matching(identifier: "server-file-path").firstMatch
        XCTAssertTrue(movieFilePath.waitForExistence(timeout: 3), "Movie file name should be shown")
        XCTAssertTrue(movieFilePath.label.contains("NTb.mkv"), "Movie file name should be shown")
        snapshot(app, "21-server-detail-movie")
        tapBack(app: app)
        XCTAssertTrue(app.staticTexts["Dune: Part Two (2024)"].waitForExistence(timeout: 8))

        app.buttons["TV Shows"].tap()
        let severanceLibraryRow = app.buttons["library-series-201"]
        XCTAssertTrue(severanceLibraryRow.waitForExistence(timeout: 10), "Sonarr library should list Severance")
        XCTAssertTrue(app.staticTexts["Bad Monkey (2022)"].exists)
        snapshot(app, "22-library-tv")

        severanceLibraryRow.tap()
        XCTAssertTrue(app.staticTexts["Season 1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["9/9 episodes"].exists)
        XCTAssertTrue(app.staticTexts["4/10 episodes"].exists)
        snapshot(app, "23-library-tv-seasons")
    }

    // MARK: - Helpers

    private func tapTab(_ name: String, app: XCUIApplication) {
        // Standard tab bar on iPhone; on iPhone Duo unfolded the tabs render in a trailing rail,
        // which can surface either as a tab bar or as plain buttons.
        let tab = app.tabBars.buttons[name]
        if tab.exists {
            tab.tap()
        } else {
            app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch.tap()
        }
    }

    private func connect(service: String, placeholder: String, path: String, app: XCUIApplication, snapshotName: String) {
        // Wait until the Settings list is settled (pop animation finished) before opening the service.
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let serviceRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(service),")).firstMatch
        XCTAssertTrue(serviceRow.waitForExistence(timeout: 5), "\(service) row in Settings")
        serviceRow.tap()

        let urlField = app.textFields[placeholder]
        XCTAssertTrue(urlField.waitForExistence(timeout: 8), "\(service) URL field")
        urlField.tap()
        urlField.typeText("http://127.0.0.1:8787/\(path)")

        let keyField = app.textFields["API key"]
        keyField.tap()
        keyField.typeText("test-key")

        let done = app.buttons["Done"]
        if done.waitForExistence(timeout: 2) {
            done.tap()
        }

        let testButton = app.buttons["Test Connection"]
        if !testButton.isHittable {
            app.swipeUp()
        }
        testButton.tap()
        XCTAssertTrue(app.staticTexts["Connected"].waitForExistence(timeout: 10), "\(service) should report Connected")
        snapshot(app, snapshotName)
        tapBack(app: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        Thread.sleep(forTimeInterval: 0.5)
    }

    private func tapBack(app: XCUIApplication) {
        // iPhone: the system back button lives in the navigation bar. On iPhone Duo unfolded it is
        // exposed as a standalone "BackButton" button outside the navigation bar element.
        let navBack = app.navigationBars.buttons.element(boundBy: 0)
        if navBack.exists {
            navBack.tap()
            return
        }
        let standaloneBack = app.buttons["BackButton"]
        XCTAssertTrue(standaloneBack.waitForExistence(timeout: 3), "Back button")
        standaloneBack.tap()
    }

    private func waitForLabelContaining(_ text: String, on element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "Expected label of \(element) to contain \(text)")
    }

    private func waitForLabel(_ label: String, on element: XCUIElement, timeout: TimeInterval) {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "Expected \(element) to become \(label)")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
