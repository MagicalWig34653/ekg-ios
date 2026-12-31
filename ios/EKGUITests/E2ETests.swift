import XCTest

/**
 * iPhone app E2E with replayed H10 packets (the simulator has no Bluetooth). Real app, real core, real files;
 * states the simulator cannot produce come in through launch arguments (debug build only).
 * A run is either light or dark (LOOK); the screenshots go to SHOTS_DIR/<look>.
 */
final class E2ETests: XCTestCase {
    private var app = XCUIApplication()
    private let hapticLog = NSTemporaryDirectory() + "haptics.log"
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Main success path

    func testFirstStartRecordListExportDelete() {
        // Picture 03 has to show the marker and no gap. When the machine hangs for seconds, the sample data get a gap and
        // the marker is off the paper: start over, at most twice.
        var attempts = 1
        while !recordWithMarker() {
            print("03-recording: the machine was too slow, attempt \(attempts)")
            attempts += 1
            if attempts > 3 { return XCTFail("no recording without a gap in 3 attempts") }
        }

        app.buttons["Stopp"].tap()
        XCTAssertTrue(app.buttons["Stopp bestätigen"].waitForExistence(timeout: 3), "one tap must not stop")
        shows("Noch [1-5] s\\. Ohne zweites Tippen läuft die Aufzeichnung weiter\\.")
        shot("04-confirm-stop") // expires after 5 s
        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 8), "without a second tap the recording keeps running")
        XCTAssertFalse(app.buttons["Stopp bestätigen"].exists)
        label("displayLeft", contains: "Aufzeichnung läuft")
        gone("Ohne zweites Tippen")
        shot("32-confirm-expired")
        XCTAssertTrue(app.buttons["Stopp"].isHittable && app.buttons["Marker setzen"].isHittable, "buttons must not be covered")
        // taking it back at once; the next tap has to ask again instead of stopping
        app.buttons["Stopp"].tap()
        app.buttons["Weiter aufzeichnen"].tap()
        XCTAssertTrue(app.buttons["Marker setzen"].waitForExistence(timeout: 3))
        app.buttons["Stopp"].tap()
        XCTAssertTrue(app.buttons["Stopp bestätigen"].waitForExistence(timeout: 3), "must ask again after taking it back")
        app.buttons["Stopp bestätigen"].tap()
        if app.buttons["Stopp bestätigen"].waitForExistence(timeout: 1) { app.buttons["Stopp bestätigen"].tap() } // had just expired
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 5))
        label("displayLeft", contains: "gestoppt")
        shows("Weiter aufzeichnen geht noch [45]:[0-5][0-9] min, in derselben Aufzeichnung\\.")
        shows("Dauer (?!0:00:00)[0-9]:[0-5][0-9]:[0-5][0-9]") // what has been saved, not a running clock or nothing
        shot("05-stopped")
        app.buttons["Weiter aufzeichnen"].tap()
        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 5), "recording keeps running")
        stop() // the strip goes to the tray, the list opens by itself

        see("Gerade eben")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "recording").count, 1, "continue recording: same file")
        // the pause between STOP and "continue recording" is shown honestly as a gap
        for part in ["Lücken", "noch nicht exportiert", "1 Marker", "Beispieldaten"] {
            XCTAssertTrue(row.label.contains(part), "\(part) missing in: \(row.label)")
        }
        shot("06-list")

        row.tap()
        values("recordedTrace", atLeast: 390)
        label("displayRight", contains: "Beispieldaten")
        shot("07-detail")
        // swiping sideways pages, swiping up scrolls the page, even when the finger starts on the trace
        let trace = app.descendants(matching: .any)["recordedTrace"].firstMatch
        trace.swipeLeft()
        label("windowLabel", contains: "0:06 –")
        trace.swipeRight()
        label("windowLabel", contains: "0:00 –")
        app.buttons["next"].tap()
        label("windowLabel", contains: "0:06 –")
        app.buttons["previous"].tap()
        label("windowLabel", contains: "0:00 –")
        app.buttons["marker1"].tap()
        XCTAssertFalse(app.staticTexts["windowLabel"].label.hasPrefix("0:00"), "the marker is not in the first 6 s")
        app.buttons["Exportieren"].tap()
        see("✓ Exportiert", timeout: 30)
        gone("Export läuft")
        for end in [".pdf", ".edf", ".csv", ".ereignisse.csv", ".sha256"] { // the app only wraps before the extension
            let name = "_Beispiel\u{200B}" + end
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", name)).firstMatch.exists, "\(end) missing")
        }
        XCTAssertTrue(app.buttons["Teilen"].exists)
        let view = app.buttons["viewReport"]
        XCTAssertTrue(view.isHittable, "the report cannot be opened without scrolling")
        shot("08-exported")

        view.tap() // the report opens in the system's preview, which can share it alone
        let done = app.buttons.matching(NSPredicate(format: "label ==[c] 'Done' OR label ==[c] 'Close' OR identifier == 'QLOverlayDoneButtonAccessibilityIdentifier'")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15), "the preview does not open:\n\(app.debugDescription)")
        rendered()
        shot("40-report", checkLook: false)
        let share = app.buttons.matching(NSPredicate(format: "label ==[c] 'Share' OR label ==[c] 'Teilen' OR identifier == 'QLOverlayDefaultActionButtonAccessibilityIdentifier'")).firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 10), "the preview cannot share:\n\(app.debugDescription)")
        shareSheet(share, "41-report-share")
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 15), "the preview stays open")
        shareSheet(app.buttons["Teilen"], "42-share-all")

        // the finished export must still be shareable after leaving the recording and opening it again;
        // back works with a swipe from the edge as well as with the key
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(row.waitForExistence(timeout: 5), "swiping back from the edge does not work")
        row.tap()
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 5))
        app.buttons["back"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("exportiert") && !row.label.contains("noch nicht"), row.label)
        row.tap()
        XCTAssertTrue(app.buttons["Teilen"].waitForExistence(timeout: 5), "share is gone after reopening")
        see("✓ Exportiert")
        shot("24-reopened")

        delete()
        see("Schon exportiert", contains: true)
        shot("09-delete")
        XCTAssertTrue(app.buttons["Abbrechen"].waitForExistence(timeout: 3), "the way back must be visible")
        app.buttons["Abbrechen"].tap()
        delete()
        app.buttons["Endgültig löschen"].tap()
        see("Noch keine Aufzeichnung.")
    }

    /** First start up to a running recording with one marker; false if the machine was too slow for the picture. */
    private func recordWithMarker() -> Bool {
        launch("-reset")
        see("Kein Medizinprodukt")
        shot("01-notice")
        app.buttons["Verstanden"].tap()

        label("displayLeft", contains: "bereit")
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        XCTAssertEqual(app.buttons["strapKey"].label, "Gurt wählen", "the way to the strap must be visible")
        see("tippe oben links auf „Gurt wählen“", contains: true)
        see("Beispieldaten") // named on the display
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Akku'")).firstMatch.exists, "no strap, no battery")
        see("kein EKG von dir", contains: true)
        see("Kein Medizinprodukt", contains: true)
        XCTAssertFalse(app.buttons["Marker setzen"].isEnabled, "no marker without a recording")
        Thread.sleep(forTimeInterval: 5) // paper full of signal
        shot("02-ready")

        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        XCTAssertEqual(app.buttons["strapKey"].label, "Beispieldaten", "sample data must be named")
        let tapped = Date()
        app.buttons["Marker setzen"].tap()
        var picture = XCUIScreen.main.screenshot().image // the marker comes out of the recorder and is on the paper for 5 s
        while !showsMarker(picture), Date().timeIntervalSince(tapped) < 8 { picture = XCUIScreen.main.screenshot().image }
        shot("03-recording", picture)
        label("displaySummary", contains: "1 Marker", timeout: 30) // a machine that hangs for 20 s is a reason to start over, not to fail
        return showsMarker(picture) && app.staticTexts["displaySummary"].firstMatch.label.contains("keine Lücken")
    }

    /**
     * A finger that goes up on the recorded curve scrolls the page, however fast it moves; sideways it pages. A drag
     * gesture on the curve once kept slow and very fast swipes from scrolling.
     */
    func testSwipeUpOnTheRecordedTraceAlwaysScrolls() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        Thread.sleep(forTimeInterval: 8) // more than one 6 s window
        app.buttons["Marker setzen"].tap()
        stop()

        let row = app.buttons["recording"]
        let trace = app.descendants(matching: .any)["recordedTrace"].firstMatch
        func open() {
            launch() // the page stands at its top
            app.tabBars.buttons["Aufzeichnungen"].tap()
            row.tap()
            XCTAssertTrue(trace.waitForExistence(timeout: 5))
        }
        // the last one is a flick whose first movement is already long
        let speeds: [(String, XCUIGestureVelocity)] = [("slow", .slow), ("default", .default), ("fast", .fast), ("flick", 6000)]
        var stuck: [String] = []
        for (speed, velocity) in speeds {
            open()
            let top = trace.frame.minY
            trace.swipeUp(velocity: velocity)
            if top - trace.frame.minY < 50 { stuck.append(speed) }
            label("windowLabel", contains: "0:00 –") // going up does not page
        }
        XCTAssertEqual(stuck, [], "the page did not scroll")

        open()
        shot("53-detail-top")
        trace.swipeUp(velocity: .slow)
        shot("54-detail-scrolled-from-the-curve")
        trace.swipeLeft(velocity: .slow)
        let windowLabel = app.staticTexts["windowLabel"]
        XCTAssertFalse(windowLabel.label.hasPrefix("0:00"), "a slow finger going left does not page")
        trace.swipeRight(velocity: .slow)
        label("windowLabel", contains: "0:00 –")
        // back from the left edge, at the height of the curve
        let height = CGVector(dx: 0, dy: trace.frame.midY / app.frame.height)
        app.coordinate(withNormalizedOffset: height)
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: height.dy)))
        XCTAssertTrue(row.waitForExistence(timeout: 5), "swiping back from the edge on the curve does not work")
    }

    // MARK: Tab bar

    /** Apple's tab bar is the only way between the two screens, and switching during a recording loses nothing. */
    func testSystemTabBarSwitchesWhileRecordingWithoutGap() {
        // When the machine hangs for seconds, the sample data get a gap: start over, at most twice.
        var attempts = 1
        while !switchTabsWhileRecording() {
            print("36-tabbar: the machine was too slow, attempt \(attempts)")
            attempts += 1
            if attempts > 3 { return XCTFail("no recording without a gap in 3 attempts") }
        }
    }

    /** One recording with tab switches and a look into the running recording; false if it has a gap. */
    private func switchTabsWhileRecording() -> Bool {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.buttons["Aufnahme"].waitForExistence(timeout: 5), "no system tab bar")
        XCTAssertTrue(bar.buttons["Aufnahme"].isSelected)
        XCTAssertFalse(app.buttons["tab.record"].exists, "the drawn bar is gone")

        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        let started = Date()
        for key in ["Stopp", "Marker setzen"] {
            XCTAssertLessThanOrEqual(app.buttons[key].frame.maxY, bar.frame.minY, "\(key) must stay above the tab bar")
        }
        for _ in 1...3 {
            tab("Aufzeichnungen")
            XCTAssertTrue(bar.buttons["Aufzeichnungen"].isSelected)
            Thread.sleep(forTimeInterval: 3)
            tab("Aufnahme")
            XCTAssertTrue(bar.buttons["Aufnahme"].isSelected)
            Thread.sleep(forTimeInterval: 1)
        }
        shot("36-tabbar-recording")

        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.buttons["back"].waitForExistence(timeout: 5))
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "an opened recording hides the tab bar")
        Thread.sleep(forTimeInterval: 2)
        app.buttons["back"].tap()
        XCTAssertTrue(bar.buttons["Aufnahme"].waitForExistence(timeout: 5), "the tab bar must come back")
        tab("Aufnahme")

        Thread.sleep(forTimeInterval: 2)
        let elapsed = Int(Date().timeIntervalSince(started))
        stop()
        // the saved duration covers the whole time, including the time on the other tab and in the recording
        let duration = row.label.firstMatch(of: /Dauer (\d+):(\d\d):(\d\d)/).map {
            Int($0.1)! * 3600 + Int($0.2)! * 60 + Int($0.3)!
        } ?? -1
        XCTAssertGreaterThanOrEqual(duration, elapsed - 2, row.label)
        return !row.label.contains("Lücken")
    }

    /** One count, the one of the core: recorder, key, strap sheet and list agree. */
    func testMarkerCountIsTheSameEverywhere() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        app.buttons["Marker setzen"].tap()
        label("displaySummary", contains: "1 Marker")
        Thread.sleep(forTimeInterval: 2)
        app.buttons["Marker setzen"].tap()
        label("displaySummary", contains: "2 Marker")
        Thread.sleep(forTimeInterval: 1)
        shot("37-markers-recorder")

        app.buttons["strapKey"].tap()
        see("2 Marker · letzter bei", contains: true)
        shot("38-markers-strap-sheet")
        app.buttons["Schließen"].tap()

        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 5))
        stop()
        XCTAssertTrue(app.buttons["recording"].label.contains("2 Marker"), app.buttons["recording"].label)
        shot("39-markers-list")
    }

    // MARK: Haptics (the app writes down every one it plays; the simulator cannot vibrate)

    func testHapticsFollowTheEventsAndNeverTheHeartbeat() {
        launch("-reset", "-outage", "20-32", "-hapticLog", hapticLog)
        app.buttons["Verstanden"].tap()
        // start at once: until then the outage counts from the launch, not from the recording
        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        app.buttons["Marker setzen"].tap()
        // the sample data connecting are no strap, and the two keys add no tap of their own
        var expected = ["keyPress", "recordingStarted", "marker"]
        played(expected)

        see("Kein Signal vom Gurt", contains: true, timeout: 40)
        // once each, not for the 12 s of the outage; the contact readout is no sign of the return, it keeps its last word
        expected += ["strapLost", "strapConnected"]
        played(expected, timeout: 45)
        Thread.sleep(forTimeInterval: 8) // a beating heart and a running recording: nothing
        played(expected)

        app.buttons["Stopp"].tap()
        app.buttons["Stopp bestätigen"].tap()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 5))
        expected += ["keyPress", "recordingSaved"]
        played(expected)
        app.buttons["Fertig"].tap()
        expected += ["keyPress"]
        XCTAssertTrue(app.buttons["recording"].waitForExistence(timeout: 5))
        app.buttons["recording"].tap()
        XCTAssertTrue(app.buttons["more"].waitForExistence(timeout: 5))
        app.buttons["more"].tap()
        app.buttons["Löschen"].tap()
        app.buttons["Endgültig löschen"].tap()
        see("Noch keine Aufzeichnung.")
        let log = haptics()
        print("haptics: \(log)")
        XCTAssertEqual(Array(log.prefix(expected.count)), expected)
        // the strip and the menu entry are silent; "…" opens a system menu, whose press iOS may not report
        let rest = Array(log.dropFirst(expected.count))
        XCTAssertTrue(rest == ["deleted"] || rest == ["keyPress", "deleted"], "after opening: \(rest)")
    }

    // MARK: Strap loss, abort, errors

    func testStrapLossIsShownAndStaysAsGap() {
        launch("-reset", "-outage", "9-21")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        see("Kein Signal vom Gurt", contains: true, timeout: 40)
        label("displayRight", contains: "kein Signal")
        label("displayLeft", contains: "Aufzeichnung läuft") // goes on
        shot("10-strap-lost")
        label("displayRight", contains: "Kontakt gut", timeout: 60)
        label("displaySummary", contains: "Lücken 1")
        gone("Kein Signal vom Gurt")
        shot("25-strap-back")
        stop()
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Lücken"), row.label)
        row.tap()
        app.buttons["next"].tap() // 6 to 12 s: signal first, then the gap
        label("windowLabel", contains: "0:06 –")
        shot("11-detail-gap")
    }

    /** Leaving the app: idle lets go of the strap and comes back by itself, a recording is still running afterwards. */
    func testBackgroundAndReturn() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        background(seconds: 4)
        label("displayLeft", contains: "bereit", timeout: 40)
        label("displayRight", contains: "Kontakt gut", timeout: 30)

        app.buttons["Aufzeichnung starten"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        background(seconds: 4)
        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 5), "the recording must still be running")
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        stop()
        XCTAssertEqual(app.buttons.matching(identifier: "recording").count, 1)
    }

    func testKilledWhileRecordingIsRecovered() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        Thread.sleep(forTimeInterval: 6)
        app.terminate()

        // the next morning: the app says so by itself, not only in the list
        launch()
        let alert = app.alerts["Aufzeichnung abgebrochen"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "nothing tells that the recording was cut off")
        shot("12-aborted")
        alert.buttons["Ansehen"].tap()
        values("recordedTrace", atLeast: 390)
        app.buttons["back"].tap()
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("abgebrochen, gespeichert bis "), row.label)
        shot("12-list-recovered")

        // said once, not at every start
        app.terminate()
        launch()
        XCTAssertTrue(app.buttons["Aufzeichnung starten"].waitForExistence(timeout: 10))
        XCTAssertFalse(alert.waitForExistence(timeout: 2))
    }

    /** A gap and only later the end by iOS: neither the notice nor the list may claim that everything was saved. */
    func testKilledAfterAGapShowsTheGap() {
        launch("-reset", "-outage", "5-12")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        see("Kein Signal vom Gurt", contains: true, timeout: 40)
        label("displayRight", contains: "Kontakt gut", timeout: 60)
        Thread.sleep(forTimeInterval: 6)
        app.terminate()

        launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        let alert = app.alerts["Aufzeichnung abgebrochen"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        shot("43-aborted-gaps-large")
        app.terminate() // not answered, so the next start asks again

        launch()
        XCTAssertTrue(alert.waitForExistence(timeout: 10))
        let missing = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS 'fehlen zusammen 0:'")).firstMatch
        XCTAssertTrue(missing.exists, "the notice hides the gap")
        shot("44-aborted-gaps")
        alert.buttons["Ansehen"].tap()
        label("status", contains: "Lücken 0:")
        app.buttons["back"].tap()
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("abgebrochen, gespeichert bis "), row.label)
        XCTAssertTrue(row.label.contains("Lücken 0:"), row.label)
        shot("45-list-recovered-gaps")
    }

    /** Many short stalls and one long outage: the long one must be found at once, the short ones are counted. */
    func testManyGapsKeepTheLongOnesFindable() {
        launch("-reset", "-night", "2", "-stalls", "42")
        app.buttons["Verstanden"].tap()
        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 600), "the recording was not written")
        row.tap()
        label("displaySummary", contains: "43 Lücken")
        let gaps = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gap'"))
        XCTAssertEqual(gaps.count, 1, "only the long gap has its own key at first")
        XCTAssertTrue(gaps.firstMatch.label.range(of: " um \\d\\d:\\d\\d Uhr", options: .regularExpression) != nil, gaps.firstMatch.label)
        app.swipeUp()
        XCTAssertTrue(gaps.firstMatch.isHittable, "the long gap is covered")
        shot("46-many-gaps")
        gaps.firstMatch.tap()
        see("Uhrzeit ", contains: true)
        app.buttons["shortGaps"].tap()
        XCTAssertEqual(gaps.count, 43)
        shot("47-many-gaps-all")

        app.terminate()
        launch("-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL")
        tab("Aufzeichnungen")
        row.tap()
        values("recordedTrace", atLeast: 390)
        app.swipeUp()
        app.swipeUp()
        shot("48-many-gaps-large")
    }

    /** The strap is gone for good before the stop: the recording must not just end with its last value. */
    func testStrapGoneUntilStopStaysAsGap() {
        launch("-reset", "-outage", "8-900")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        see("Kein Signal vom Gurt", contains: true, timeout: 30)
        Thread.sleep(forTimeInterval: 6)
        stop()
        let row = app.buttons["recording"]
        XCTAssertTrue(row.label.contains("Lücken"), row.label)
        row.tap()
        let gap = app.buttons["gap1"]
        XCTAssertTrue(gap.waitForExistence(timeout: 5), "the gap cannot be found in the recording")
        XCTAssertTrue(gap.label.range(of: "^Lücke 1 um \\d\\d:\\d\\d Uhr", options: .regularExpression) != nil, gap.label)
        app.swipeUp() // the gap keys above the export key
        gap.tap()
        shot("33-detail-gap-at-end")
    }

    /**
     * The long run (card FA8767C8), only with NIGHT=1: ten hours through the real core and the replayed strap in virtual
     * time, then opening, paging and exporting that recording. The times are printed for the report.
     */
    func testTenHourNight() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["NIGHT"] == "1", "long run, only on request")
        launch("-reset", "-night", "10")
        app.buttons["Verstanden"].tap()
        tab("Aufzeichnungen")
        var from = Date()
        func took(_ what: String) {
            print("NIGHT \(what): \(String(format: "%.1f", Date().timeIntervalSince(from))) s")
            from = Date()
        }
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 900), "the night was not written")
        took("written (virtual time)")

        app.terminate()
        from = Date()
        launch()
        tab("Aufzeichnungen")
        XCTAssertTrue(row.waitForExistence(timeout: 60))
        took("app start until the list is there")
        for part in ["10:00:", "Lücken", "Beispieldaten", "2 Marker"] {
            XCTAssertTrue(row.label.contains(part), "\(part) missing in: \(row.label)")
        }
        shot("40-night-list")
        from = Date()
        row.tap()
        values("recordedTrace", atLeast: 390)
        took("open")
        for _ in 1...5 { app.buttons["next"].tap() }
        label("windowLabel", contains: "0:30 –")
        took("page 5 times")
        let gaps = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'gap'"))
        XCTAssertEqual(gaps.count, 5, "every outage of the night is listed")
        app.swipeUp() // the gap keys are below the export key at first
        from = Date()
        app.buttons["gap2"].tap()
        label("windowLabel", contains: "3:04:") // the second outage starts at 3:05:00, shown in the middle
        took("jump to a gap")
        shot("41-night-gap")
        from = Date()
        app.buttons["Exportieren"].tap()
        see("✓ Exportiert", timeout: 600)
        took("export")
        shot("42-night-exported")
    }

    func testRunningRecordingIsLockedAndFailedExportLeavesNothing() {
        launch("-reset", "-exportFails", "-exportSeconds", "8", "-hapticLog", hapticLog)
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("läuft gerade"), row.label)
        row.tap()
        see("Export und Löschen gehen, sobald die Aufzeichnung beendet ist.")
        XCTAssertFalse(app.buttons["more"].exists, "a running recording cannot be deleted")
        shot("13-detail-running")
        app.buttons["Zur Aufnahme"].tap()
        stop()

        row.tap()
        label("status", contains: "noch nicht exportiert")
        app.buttons["Exportieren"].tap()
        see("Export läuft", contains: true)
        shot("14-export-running")
        app.buttons["more"].tap()
        XCTAssertTrue(app.buttons["Löschen"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Löschen"].isEnabled, "delete must be disabled while exporting")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() // close the menu
        see("⚠ Export gescheitert", timeout: 20)
        XCTAssertTrue(app.buttons["Noch einmal versuchen"].exists)
        gone("Export läuft")
        shot("15-export-failed")
        XCTAssertEqual(haptics().filter { $0 == "failure" }.count, 1, "a failed export warns once")
    }

    // MARK: Strap choice

    func testEmptyListAndStrapChoice() {
        launch("-reset", "-bt", "off")
        app.buttons["Verstanden"].tap()
        tab("Aufzeichnungen")
        see("Noch keine Aufzeichnung.")
        see("tippe unter „Aufnahme“ oben links auf „Gurt wählen“", contains: true)
        shot("16-list-empty")
        app.buttons["Zur Aufnahme"].tap()
        app.buttons["strapKey"].tap()
        see("Bluetooth ist aus.")
        noStrapClaimed()
        shot("17-bluetooth-off")

        for (state, text, name) in [("denied", "Die App darf Bluetooth nicht nutzen.", "18-bluetooth-denied"),
                                    ("searching", "Suche läuft …", "19-searching"),
                                    ("none", "Kein Gurt gefunden.", "20-no-strap"),
                                    ("found", "Polar H10 9A3F2B21", "21-strap-found")] {
            app.terminate()
            launch("-bt", state)
            app.buttons["strapKey"].tap()
            if state != "denied" { see("Suche läuft …") }
            see(text, contains: true)
            if state != "searching" { gone("Suche läuft") }
            noStrapClaimed()
            shot(name)
        }
        app.buttons["choice.h10"].tap()
        label("displayLeft", contains: "Gurt wird gesucht")
        label("displayRight", contains: "kein Signal", timeout: 30)
        see("beginnt das EKG erst mit dem Gurt", contains: true)
        shot("22-h10-missing")

        app.terminate()
        launch() // without -bt: the real scan; the simulator has no Bluetooth
        XCTAssertTrue(app.buttons["strapKey"].label.contains("Polar H10"), "the choice persists")
        app.buttons["strapKey"].tap()
        see("nicht verbunden") // a chosen strap has its state on the display: nothing is being searched for
        see("Dieses Gerät hat kein Bluetooth.")
        app.buttons["choice.mitbih"].tap()
        XCTAssertTrue(app.buttons["strapKey"].waitForExistence(timeout: 5))
        see("Beispieldaten MIT-BIH")
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        Thread.sleep(forTimeInterval: 5)
        shot("23-research-ecg")
    }

    /// A chosen H10 while Bluetooth is off or not allowed: the recorder names the reason, not "looking for the strap".
    func testRecorderSaysWhyTheStrapCannotBeReached() {
        let strap = ["-strap", "11111111-2222-3333-4444-555555555555"] // a chosen H10, as saved by the strap choice
        launch("-reset")
        app.buttons["Verstanden"].tap()
        app.terminate()

        for (state, status, title, advice, name) in [
            ("off", "Bluetooth ist aus", "Bluetooth ist aus.",
             "Schalte Bluetooth im Kontrollzentrum oder in den Einstellungen ein.", "40-recorder-bluetooth-off"),
            ("denied", "Bluetooth nicht erlaubt", "Die App darf Bluetooth nicht nutzen.",
             "Erlaube Bluetooth für „EKG“ in den Einstellungen.", "42-recorder-bluetooth-denied")] {
            launch(arguments: strap + ["-bt", state])
            XCTAssertTrue(app.buttons["strapKey"].waitForExistence(timeout: 10))
            Thread.sleep(forTimeInterval: 2)
            shot(name)
            let settings = app.buttons["Einstellungen öffnen"]
            let blocked = { (stage: String) in
                self.label("displayLeft", contains: stage)
                self.see(title, contains: true)
                self.see(advice, contains: true)
                self.gone("Gurt anlegen")
                self.label("displayRight", contains: "kein Signal") // nothing is being checked without Bluetooth
                self.gone("Versuch")
                XCTAssertEqual(settings.exists && settings.isHittable, state == "denied", "settings key")
            }
            blocked(status)
            see("Startest du schon jetzt", contains: true)

            app.buttons["Aufzeichnung starten"].tap()
            Thread.sleep(forTimeInterval: 8) // longer than the core waits before it counts reconnect attempts
            blocked("Aufzeichnung läuft")
            // the reason does not hide that nothing is being recorded right now
            see("Kein Signal vom Gurt, schon", contains: true)
            see("In dieser Zeit geht EKG verloren", contains: true)
            XCTAssertTrue(app.buttons["Stopp"].isHittable && app.buttons["Marker setzen"].isHittable)
            shot(name.replacingOccurrences(of: "recorder", with: "recording"))

            app.buttons["strapKey"].tap()
            see("nicht verbunden")
            XCTAssertFalse(app.staticTexts["wird gesucht"].exists)
            shot(name.replacingOccurrences(of: "recorder", with: "sheet"))
            app.buttons["Schließen"].tap()
            // a tap while the sheet is still going away lands on the sheet
            XCTAssertTrue(app.buttons["Schließen"].waitForNonExistence(timeout: 10))

            if state == "denied" {
                settings.tap()
                XCTAssertTrue(XCUIApplication(bundleIdentifier: "com.apple.Preferences").wait(for: .runningForeground, timeout: 60),
                              "no Settings")
                app.activate()
                // the app is "in front" while it still zooms back in; a tap then lands on the key next to the one meant
                Thread.sleep(forTimeInterval: 3)
            }
            stop()
            app.terminate()
        }
    }

    // MARK: Real, sample or unknown

    /** The same word in list, recording and file name; without the note nobody knows, and the app says just that. */
    func testRealSampleAndUnknownAreToldApartEverywhere() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        for n in 1...3 {
            tab("Aufnahme")
            label("displayRight", contains: "Kontakt gut", timeout: 30)
            app.buttons["Aufzeichnung starten"].tap()
            label("displayLeft", contains: "Aufzeichnung läuft")
            Thread.sleep(forTimeInterval: 7)
            stop()
            XCTAssertTrue(app.buttons.matching(identifier: "recording").element(boundBy: n - 1).waitForExistence(timeout: 5))
        }
        app.terminate()
        // oldest first: as from a real strap, note missing, untouched sample recording
        launch("-strapNotes", "Polar H10,-,keep")
        tab("Aufzeichnungen")
        let rows = app.buttons.matching(identifier: "recording")
        XCTAssertTrue(rows.element(boundBy: 2).waitForExistence(timeout: 5))
        let (sample, unknown, real) = (rows.element(boundBy: 0), rows.element(boundBy: 1), rows.element(boundBy: 2))
        XCTAssertTrue(sample.label.contains("Beispieldaten"), sample.label)
        XCTAssertTrue(unknown.label.contains("Herkunft unbekannt"), unknown.label)
        XCTAssertFalse(unknown.label.contains("Beispiel") || unknown.label.contains("Polar"), unknown.label)
        XCTAssertTrue(real.label.contains("Polar H10"), real.label)
        XCTAssertFalse(real.label.contains("Beispiel") || real.label.contains("unbekannt"), real.label)
        Thread.sleep(forTimeInterval: 2) // the previews are read in the background
        shot("37-list-origins")

        for (row, source, suffix, name) in [(unknown, "Herkunft unbekannt", "_Unbekannt", "38-detail-unknown"),
                                            (real, "Polar H10", "_H10", "39-detail-real")] {
            row.tap()
            values("recordedTrace", atLeast: 390)
            label("displayRight", contains: source)
            shot(name)
            app.buttons["Exportieren"].tap()
            see("✓ Exportiert", timeout: 30)
            let file = suffix + "\u{200B}.edf"
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", file)).firstMatch.exists,
                          "\(suffix) missing")
            app.buttons["back"].tap()
        }

        // the long stamp has to stay readable with larger type and once the date carries the year
        let xxxl = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"]
        let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        for (args, name) in [(xxxl, "40-list-origins-xxxl"), (["-yearAhead"], "41-list-origins-year"),
                             (xxxl + ["-yearAhead"], "42-list-origins-year-xxxl"),
                             (largest + ["-yearAhead"], "43-list-origins-year-largest")] {
            app.terminate()
            app.launchArguments = args + ["-look", look]
            app.launch()
            tab("Aufzeichnungen")
            XCTAssertTrue(rows.element(boundBy: 0).waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 2)
            shot(name)
            if args.first == largest.first { // the strip of unknown origin is below the first screen
                let distance = rows.element(boundBy: 1).frame.minY - rows.element(boundBy: 0).frame.minY
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -distance)),
                           withVelocity: .slow, thenHoldForDuration: 0.5)
                shot("44-list-origins-year-largest-scrolled")
            }
        }
    }

    // MARK: Less common states

    func testBadContactLowStorageAndUnreadableFile() {
        launch("-reset", "-noise", "400", "-freeMB", "150", "-brokenFile", "-hapticLog", hapticLog)
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt schlecht", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        see("Nur noch 150 MB frei", contains: true)
        see("Gurt anfeuchten", contains: true)
        label("displayRight", contains: "Kontakt schlecht", timeout: 30)
        shot("26-poor-contact-low-storage")
        Thread.sleep(forTimeInterval: 12) // long enough for the report to judge the signal
        XCTAssertEqual(haptics().filter { $0 == "poorContact" }.count, 1, "poor before and after the start: one warning")
        XCTAssertEqual(haptics().filter { $0 == "failure" }.count, 1, "low storage warns once")
        app.buttons["Verstanden"].tap()
        XCTAssertTrue(app.buttons["Verstanden"].waitForNonExistence(timeout: 3), "the storage hint must go away")
        gone("Nur noch 150 MB frei")
        shot("33-storage-hint-gone")

        app.buttons["strapKey"].tap() // while recording: values instead of the choice
        see("Aufzeichnung läuft")
        XCTAssertFalse(app.buttons["choice.example"].exists, "no other strap while recording")
        noStrapClaimed()
        shot("27-strap-while-recording")
        app.buttons["Schließen"].tap()
        stop()

        let broken = app.buttons.matching(NSPredicate(format: "identifier == 'recording' AND label CONTAINS 'nicht lesbar'")).firstMatch
        XCTAssertTrue(broken.waitForExistence(timeout: 5))
        shot("35-list-several")
        broken.tap()
        see("lässt sich nicht anzeigen", contains: true)
        XCTAssertFalse(app.buttons["Exportieren"].exists)
        shot("28-unreadable-file")
        delete()
        see("wird vom iPhone gelöscht", contains: true)
        app.buttons["Endgültig löschen"].tap()
        XCTAssertTrue(broken.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "recording").count, 1)

        app.buttons["recording"].tap() // its report, with the poor signal marked, is left in the documents for review
        app.buttons["Exportieren"].tap()
        see("✓ Exportiert", timeout: 30)
        app.buttons["back"].tap()

        tab("Aufnahme") // with a good signal the warning must be gone, also while recording
        label("displayRight", contains: "Kontakt schlecht", timeout: 30)
        app.buttons["strapKey"].tap()
        app.buttons["choice.mitbih"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        gone("Gurt anfeuchten")
        shot("34-contact-good-again")
    }

    /** Under 10 s the signal is not checked; the exported report stays with the screenshots for review. */
    func testAShortRecordingWithAMarkerExportsItsReport() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        label("displayLeft", contains: "Aufzeichnung läuft")
        app.buttons["Marker setzen"].tap()
        Thread.sleep(forTimeInterval: 2)
        stop()
        app.buttons["recording"].tap()
        app.buttons["Exportieren"].tap()
        see("✓ Exportiert", timeout: 30)
        XCTAssertTrue(app.buttons["viewReport"].isHittable)
    }

    func testLargestTypeSizeKeepsEverythingReachable() {
        launch("-reset", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        app.buttons["Marker setzen"].tap()
        label("displaySummary", contains: "1 Marker")
        Thread.sleep(forTimeInterval: 5)
        XCTAssertTrue(app.buttons["Stopp"].isHittable && app.buttons["Marker setzen"].isHittable
                      && app.tabBars.buttons["Aufzeichnungen"].isHittable)
        shot("29-large-type-recording")
        stop()
        shot("30-large-type-list")
        for _ in 1...3 { app.swipeUp() } // the end of the tray must come up above the tab bar, not stay behind it
        let notice = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Kein Medizinprodukt'")).firstMatch
        XCTAssertLessThanOrEqual(notice.frame.maxY, app.tabBars.firstMatch.frame.minY, "the end of the list is behind the tab bar")
        for _ in 1...3 { app.swipeDown() }
        app.buttons["recording"].tap()
        XCTAssertTrue(app.buttons["Exportieren"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Exportieren"].isHittable && app.buttons["back"].isHittable && app.buttons["more"].isHittable)
        shot("31-large-type-detail")
        app.buttons["Exportieren"].tap()
        see("✓ Exportiert", timeout: 30)
        shot("32-large-type-exported")
        let view = app.buttons["viewReport"]
        // "hittable" is not enough: the row must be fully above the bar with the export key
        let share = app.buttons["Teilen"]
        for _ in 1...6 where view.frame.maxY > share.frame.minY - 12 { app.swipeUp(velocity: .slow) }
        XCTAssertLessThanOrEqual(view.frame.maxY, share.frame.minY - 12, "the report row stays behind the bar")
        XCTAssertTrue(view.isHittable && share.isHittable)
        // under the file name, not squeezed beside it
        XCTAssertEqual(view.staticTexts["Ansehen"].frame.minX, view.frame.minX, accuracy: 8, "name and key share one line")
        shot("33-large-type-report-row")
        let cleanedKey = app.buttons["Bereinigt"]
        for _ in 1...6 where !cleanedKey.isHittable { app.swipeUp(velocity: .slow) }
        cleanedKey.tap()
        Thread.sleep(forTimeInterval: 3)
        shot("40-large-type-cleaned")
    }

    // MARK: Cleaned view

    /** Sample data with a disturbed stretch now and then: live and afterwards, raw and cleaned. */
    func testCleanedViewLiveAndSaved() {
        launch("-reset", "-shake", "-cleanSeconds", "10") // long enough to catch "being cleaned" on a slow runner
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        app.buttons["Marker setzen"].tap()
        Thread.sleep(forTimeInterval: 25) // at least one of the disturbed stretches is in the recording
        shot("32-live-raw")
        app.buttons["Bereinigt"].tap()
        values("liveTrace", contains: "Schläge")
        see("Nicht zur Beurteilung geeignet", contains: true)
        shot("33-live-cleaned")
        app.buttons["Roh"].tap()
        stop()

        app.buttons["recording"].tap()
        values("recordedTrace", atLeast: 390)
        shot("34-detail-raw")
        app.buttons["Bereinigt"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Wird bereinigt …"].firstMatch.waitForExistence(timeout: 2))
        shot("35-cleaning")
        values("recordedTrace", contains: "Schläge", timeout: 30)
        label("displaySummary", contains: "gestört")
        see("Nicht zur Beurteilung geeignet", contains: true)
        see("Immer die Rohwerte", contains: true)
        XCTAssertTrue(app.buttons["next"].isHittable, "the paging keys are behind the export key")
        shot("36-detail-cleaned")
        app.buttons["next"].tap()
        app.buttons["next"].tap()
        shot("37-detail-cleaned-later")
        app.buttons["Exportieren"].tap() // the files hold the raw values, the script checks them
        see("✓ Exportiert", timeout: 30)
        app.buttons["Roh"].tap()
        values("recordedTrace", atLeast: 390)
    }

    /** Nothing but noise: no quiet stretch, so nothing is cleaned and the app says so. */
    func testCleanedViewWithoutAQuietStretch() {
        launch("-reset", "-noise", "900")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        Thread.sleep(forTimeInterval: 10)
        app.buttons["Bereinigt"].tap()
        see("Noch kein ruhiges Stück", contains: true)
        shot("38-live-no-quiet-stretch")
        stop()
        app.buttons["recording"].tap()
        app.buttons["Bereinigt"].tap()
        see("lässt sich nicht bereinigen", contains: true, timeout: 30)
        XCTAssertFalse(app.buttons["Bereinigt"].exists, "a switch that cannot work")
        XCTAssertTrue(app.buttons["next"].isHittable || !app.buttons["next"].exists, "the paging keys are behind the export key")
        shot("39-detail-no-quiet-stretch")
    }

    // MARK: Helpers

    private func launch(_ args: String...) {
        launch(arguments: args)
    }

    private func launch(arguments args: [String]) {
        app = XCUIApplication()
        app.launchArguments = args + ["-look", look]
        app.launch()
    }

    /** Waits until the preview has drawn its page: something bright with something dark on it, below the top bar. */
    private func rendered(timeout: TimeInterval = 60) {
        let deadline = Date().addingTimeInterval(timeout)
        var drawn = false
        while !drawn, Date() < deadline {
            Thread.sleep(forTimeInterval: 1)
            guard let cg = XCUIScreen.main.screenshot().image.cgImage,
                  let middle = cg.cropping(to: CGRect(x: 0, y: cg.height / 8, width: cg.width, height: cg.height * 3 / 4))
            else { continue }
            var grey = [UInt8](repeating: 0, count: 300 * 500)
            CGContext(data: &grey, width: 300, height: 500, bitsPerComponent: 8, bytesPerRow: 300,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?
                .draw(middle, in: CGRect(x: 0, y: 0, width: 300, height: 500))
            drawn = grey.filter { $0 > 250 }.count > 5_000 && grey.filter { (40..<200).contains($0) }.count > 300
        }
        XCTAssertTrue(drawn, "the preview stays blank")
    }

    /** Opens the system's share sheet, takes its picture and closes it again. */
    private func shareSheet(_ button: XCUIElement, _ name: String) {
        button.tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 20), "no share sheet:\n\(app.debugDescription)")
        Thread.sleep(forTimeInterval: 2)
        shot(name, checkLook: false)
        let close = app.buttons.matching(NSPredicate(format: "identifier == 'header.closeButton' OR label ==[c] 'Close'")).firstMatch
        // without a close key, a tap above the sheet closes it; the sheet itself reports no frame to swipe on
        if close.exists && close.isHittable { close.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap() }
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 10), "the share sheet stays open")
    }

    private func haptics() -> [String] {
        (try? String(contentsOfFile: hapticLog, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    }

    /// Exactly these haptics since the launch, in this order; the last one may still be on its way.
    private func played(_ expected: [String], timeout: TimeInterval = 5, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while haptics().count < expected.count, Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertEqual(haptics(), expected, file: file, line: line)
    }

    private func background(seconds: TimeInterval) {
        XCUIDevice.shared.press(.home)
        let left = XCTNSPredicateExpectation(predicate: NSPredicate { [app] _, _ in app.state != .runningForeground }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [left], timeout: 30), .completed, "the app is still in front")
        Thread.sleep(forTimeInterval: seconds)
        app.activate()
    }

    private func tab(_ name: String) {
        app.tabBars.buttons[name].tap()
    }

    /** Tap Stopp twice, then "Fertig": the list opens with the new strip. */
    private func stop() {
        app.buttons["Stopp"].tap()
        app.buttons["Stopp bestätigen"].tap()
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.buttons["recording"].firstMatch.waitForExistence(timeout: 5))
    }

    private func delete() {
        app.buttons["more"].tap()
        app.buttons["Löschen"].tap()
    }

    /** With sample data the strap sheet must not look as if a strap were connected. */
    private func noStrapClaimed(file: StaticString = #filePath, line: UInt = #line) {
        see("kein Gurt gewählt", file: file, line: line)
        XCTAssertFalse(app.staticTexts["verbunden"].exists, "connected without a strap", file: file, line: line)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Gurt-Akku ' AND NOT label CONTAINS 'unbekannt'")).count, 0,
                       "battery without a strap", file: file, line: line)
    }

    private func see(_ text: String, contains: Bool = false, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let el = contains
            ? app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            : app.staticTexts[text].firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: timeout), "\"\(text)\" missing", file: file, line: line)
    }

    /** Some element reads exactly like [pattern]. */
    private func shows(_ pattern: String, file: StaticString = #filePath, line: UInt = #line) {
        let el = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", pattern)).firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: 3), "nothing reads like \"\(pattern)\"", file: file, line: line)
    }

    private func gone(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let el = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(el.waitForNonExistence(timeout: 5), "\"\(text)\" must go away", file: file, line: line)
    }

    private func label(_ id: String, contains: String, timeout: TimeInterval = 10,
                       file: StaticString = #filePath, line: UInt = #line) {
        let el = app.staticTexts[id].firstMatch
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", contains), object: el)
        // on a slow machine the waiter can time out although the text is there by then: look once more
        let shown = XCTWaiter().wait(for: [wait], timeout: timeout) == .completed || (el.exists && el.label.contains(contains))
        XCTAssertTrue(shown, "\(id) does not show \"\(contains)\": \(el.exists ? el.label : "missing")", file: file, line: line)
    }

    /** The trace [id] reports how many values it draws. */
    private func values(_ id: String, atLeast: Int, file: StaticString = #filePath, line: UInt = #line) {
        let el = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: 10), "\(id) missing", file: file, line: line)
        let n = Int((el.value as? String ?? "").split(separator: " ").first ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(n, atLeast, "too few values in \(id)", file: file, line: line)
    }

    private func values(_ id: String, contains: String, timeout: TimeInterval = 10,
                        file: StaticString = #filePath, line: UInt = #line) {
        let el = app.descendants(matching: .any)[id].firstMatch
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND value CONTAINS %@", contains), object: el)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: timeout), .completed,
                       "\(id) does not say \"\(contains)\": \(el.value as? String ?? "missing")", file: file, line: line)
    }

    /** Screenshot in the look of this run; also proves that the app really is light or dark. */
    private func shot(_ name: String, _ picture: UIImage? = nil, checkLook: Bool = true) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let image = picture ?? XCUIScreen.main.screenshot().image
        if checkLook { XCTAssertEqual(isDark(image), look == "dark", "\(name): image is not \(look)") } // a page is white
        XCTAssertNoThrow(try image.pngData()?.write(to: url.appendingPathComponent("\(name).png")))
    }

    /** The blue line of a marker in the middle half of the paper: one row of pixels, nothing else there is blue. */
    private func showsMarker(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage,
              let row = cg.cropping(to: CGRect(x: cg.width / 4, y: cg.height * 42 / 100, width: cg.width / 2, height: 1)) else { return false }
        var p = [UInt8](repeating: 0, count: row.width * 4)
        CGContext(data: &p, width: row.width, height: 1, bitsPerComponent: 8, bytesPerRow: p.count, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
            .draw(row, in: CGRect(x: 0, y: 0, width: row.width, height: 1))
        return stride(from: 0, to: p.count, by: 4).contains { Int(p[$0 + 2]) - Int(p[$0]) > 80 }
    }

    /** Left edge, median of several heights: a single dot can hit the curve, which is light on dark paper. */
    private func isDark(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let sums = stride(from: 0.40, through: 0.96, by: 0.07).compactMap { height -> Int? in
            guard let dot = cg.cropping(to: CGRect(x: 8, y: Int(Double(cg.height) * height), width: 1, height: 1)) else { return nil }
            var p = [UInt8](repeating: 0, count: 4)
            CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Int(p[0]) + Int(p[1]) + Int(p[2])
        }.sorted()
        return !sums.isEmpty && sums[sums.count / 2] < 3 * 110
    }
}
