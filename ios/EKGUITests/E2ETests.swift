import XCTest

/**
 * iPhone app E2E with replayed H10 packets (the simulator has no Bluetooth). Real app, real core, real files;
 * states the simulator cannot produce come in through launch arguments (debug build only).
 * Every screenshot is taken in light and dark mode into SHOTS_DIR.
 */
final class E2ETests: XCTestCase {
    private var app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Main success path

    func testFirstStartRecordListExportDelete() {
        launch("-reset")
        see("Kein Medizinprodukt")
        shot("01-hinweis")
        app.buttons["Verstanden"].tap()

        label("strapState", contains: "Beispieldaten bereit")
        see("● Kontakt gut", timeout: 30)
        shot("02-aufnahme-bereit")

        app.buttons["Aufzeichnung starten"].tap()
        label("headline", contains: "Kontakt gut", timeout: 30)
        app.buttons["Marker setzen"].tap()
        see("1 Marker", contains: true)
        shot("03-aufnahme-laeuft")

        app.buttons["STOPP"].tap()
        XCTAssertTrue(app.buttons["STOPP bestätigen"].waitForExistence(timeout: 3), "one tap must not stop")
        // the confirmation expires after 5 s: ask again for each screenshot if needed
        shot("04-stopp-bestaetigen") { if self.app.buttons["STOPP"].exists { self.app.buttons["STOPP"].tap() } }
        XCTAssertTrue(app.buttons["STOPP"].waitForExistence(timeout: 8), "without a second tap the recording keeps running")
        XCTAssertTrue(app.buttons["STOPP"].isHittable && app.buttons["Marker setzen"].isHittable, "buttons must not be covered")
        app.buttons["STOPP"].tap()
        app.buttons["STOPP bestätigen"].tap()
        XCTAssertTrue(app.buttons["Weiter aufzeichnen"].waitForExistence(timeout: 5))
        shot("05-gestoppt")
        app.buttons["Weiter aufzeichnen"].tap()
        XCTAssertTrue(app.buttons["STOPP"].waitForExistence(timeout: 5), "recording keeps running")
        stop()

        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "recording").count, 1, "continue recording: same file")
        // the pause between STOP and "continue recording" is shown honestly as a gap
        for part in ["Lücken", "noch nicht exportiert", "1 Marker", "Beispieldaten"] {
            XCTAssertTrue(row.label.contains(part), "\(part) missing in: \(row.label)")
        }
        shot("06-liste")

        row.tap()
        values("recordedTrace", atLeast: 390)
        shot("07-detail")
        // swiping sideways pages, swiping up scrolls the page, even when the finger starts on the trace
        let trace = app.descendants(matching: .any)["recordedTrace"].firstMatch
        trace.swipeLeft()
        label("windowLabel", contains: "EKG 0:06")
        trace.swipeRight()
        label("windowLabel", contains: "EKG 0:00")
        let top = trace.frame.minY
        trace.swipeUp()
        XCTAssertLessThan(trace.frame.minY, top - 50, "the page does not scroll")
        app.swipeDown()
        app.buttons["marker1"].tap()
        app.buttons["Exportieren (EDF+ und CSV)"].tap()
        see("✓ Exportiert", timeout: 30)
        for end in [".edf", ".csv", ".ereignisse.csv", ".sha256"] { // the app only wraps before the extension
            let name = "_Beispiel\u{200B}" + end
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", name)).firstMatch.exists, "\(end) missing")
        }
        XCTAssertTrue(app.buttons["Teilen"].exists)
        app.swipeUp()
        shot("08-exportiert")

        // the finished export must still be shareable after leaving the recording and opening it again
        app.navigationBars.buttons.element(boundBy: 0).tap()
        row.tap()
        XCTAssertTrue(app.buttons["Teilen"].waitForExistence(timeout: 5), "share is gone after reopening")
        see("✓ Exportiert")
        app.swipeUp()
        shot("24-wieder-geoeffnet")

        app.buttons["Löschen"].tap()
        see("Schon exportiert", contains: true)
        shot("09-loeschen")
        XCTAssertTrue(app.buttons["Abbrechen"].waitForExistence(timeout: 3), "the way back must be visible")
        app.buttons["Abbrechen"].tap()
        app.buttons["Löschen"].tap()
        app.buttons["Endgültig löschen"].tap()
        see("Noch keine Aufzeichnung.")
    }

    // MARK: Strap loss, abort, errors

    func testStrapLossIsShownAndStaysAsGap() {
        launch("-reset", "-outage", "9-21")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("headline", contains: "Kein Signal vom Gurt", timeout: 40)
        shot("10-gurt-weg")
        label("headline", contains: "Kontakt gut", timeout: 60)
        stop()
        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("Lücken"), row.label)
        row.tap()
        app.buttons["Weiter ›"].tap() // 6 to 12 s: signal first, then the gap
        label("windowLabel", contains: "EKG 0:06")
        shot("11-detail-luecke")
    }

    /** Leaving the app: idle lets go of the strap and comes back by itself, a recording is still running afterwards. */
    func testBackgroundAndReturn() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        see("● Kontakt gut", timeout: 30)
        background(seconds: 4)
        label("strapState", contains: "Beispieldaten bereit")
        see("● Kontakt gut", timeout: 30)

        app.buttons["Aufzeichnung starten"].tap()
        label("headline", contains: "Kontakt gut", timeout: 30)
        background(seconds: 4)
        XCTAssertTrue(app.buttons["STOPP"].waitForExistence(timeout: 5), "the recording must still be running")
        label("headline", contains: "Kontakt gut", timeout: 30)
        stop()
        tab("Aufzeichnungen")
        XCTAssertTrue(app.buttons["recording"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "recording").count, 1)
    }

    func testKilledWhileRecordingIsRecovered() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("headline", contains: "Kontakt gut", timeout: 30)
        Thread.sleep(forTimeInterval: 6)
        app.terminate()

        launch()
        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("wiederhergestellt, Ende fehlt"), row.label)
        shot("12-liste-wiederhergestellt")
        row.tap()
        values("recordedTrace", atLeast: 390)
    }

    func testRunningRecordingIsLockedAndFailedExportLeavesNothing() {
        launch("-reset", "-exportFails", "-exportSeconds", "8")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("headline", contains: "Kontakt gut", timeout: 30)
        tab("Aufzeichnungen")
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("läuft gerade"), row.label)
        row.tap()
        see("Export und Löschen gehen, sobald die Aufzeichnung beendet ist.")
        XCTAssertFalse(app.buttons["Löschen"].exists)
        shot("13-detail-laeuft")
        app.buttons["Zur Aufnahme"].tap()
        stop()

        tab("Aufzeichnungen") // still on the detail page
        see("✓ komplett · noch nicht exportiert")
        app.buttons["Exportieren (EDF+ und CSV)"].tap()
        see("Export läuft", contains: true)
        XCTAssertFalse(app.buttons["Löschen"].isEnabled, "delete must be disabled while exporting")
        shot("14-export-laeuft")
        see("⚠ Export gescheitert", timeout: 20)
        XCTAssertTrue(app.buttons["Noch einmal versuchen"].exists)
        shot("15-export-gescheitert")
    }

    // MARK: Strap choice

    func testEmptyListAndStrapChoice() {
        launch("-reset", "-bt", "off")
        app.buttons["Verstanden"].tap()
        tab("Aufzeichnungen")
        see("Noch keine Aufzeichnung.")
        shot("16-liste-leer")
        app.buttons["Zur Aufnahme"].tap()
        app.buttons["Gurt wählen"].tap()
        see("Bluetooth ist aus.")
        shot("17-bluetooth-aus")

        for (state, text, name) in [("denied", "Die App darf Bluetooth nicht nutzen.", "18-bluetooth-verboten"),
                                    ("searching", "Suche läuft …", "19-suche"),
                                    ("none", "Kein Gurt gefunden.", "20-kein-gurt"),
                                    ("found", "Polar H10 9A3F2B21", "21-gurt-gefunden")] {
            app.terminate()
            launch("-bt", state)
            app.buttons["Gurt wählen"].tap()
            see(text)
            shot(name)
        }
        app.buttons["Verbinden"].tap()
        label("strapState", contains: "Polar H10 wird gesucht")
        see("✕ Kein Signal", timeout: 30)
        shot("22-h10-nicht-da")

        app.terminate()
        launch() // without -bt: the real scan; the simulator has no Bluetooth
        label("strapState", contains: "Polar H10") // the choice persists
        app.buttons["Gurt wählen"].tap()
        see("Dieses Gerät hat kein Bluetooth.")
        app.swipeUp()
        app.buttons["Forschungs-EKG wählen"].tap()
        label("strapState", contains: "MIT-BIH bereit")
        see("● Kontakt gut", timeout: 30)
        shot("23-forschungs-ekg")
    }

    // MARK: Helpers

    private func launch(_ args: String...) {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
    }

    private func background(seconds: TimeInterval) {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        Thread.sleep(forTimeInterval: seconds)
        app.activate()
    }

    private func tab(_ name: String) {
        app.tabBars.buttons[name].tap()
    }

    /** Tap STOPP twice, then "Fertig". */
    private func stop() {
        app.buttons["STOPP"].tap()
        app.buttons["STOPP bestätigen"].tap()
        app.buttons["Fertig"].tap()
        XCTAssertTrue(app.buttons["Aufzeichnung starten"].waitForExistence(timeout: 5))
    }

    private func see(_ text: String, contains: Bool = false, timeout: TimeInterval = 10,
                     file: StaticString = #filePath, line: UInt = #line) {
        let el = contains
            ? app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            : app.staticTexts[text].firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: timeout), "\"\(text)\" missing", file: file, line: line)
    }

    private func label(_ id: String, contains: String, timeout: TimeInterval = 10,
                       file: StaticString = #filePath, line: UInt = #line) {
        let el = app.staticTexts[id].firstMatch
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", contains), object: el)
        XCTAssertEqual(XCTWaiter().wait(for: [wait], timeout: timeout), .completed,
                       "\(id) does not show \"\(contains)\": \(el.exists ? el.label : "missing")", file: file, line: line)
    }

    /** The trace [id] reports how many values it draws. */
    private func values(_ id: String, atLeast: Int, file: StaticString = #filePath, line: UInt = #line) {
        let el = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(el.waitForExistence(timeout: 10), "\(id) missing", file: file, line: line)
        let n = Int((el.value as? String ?? "").split(separator: " ").first ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(n, atLeast, "too few values in \(id)", file: file, line: line)
    }

    private func shot(_ name: String, prepare: () -> Void = {}) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        for look in ["hell", "dunkel"] {
            appearance(look)
            prepare()
            let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let image = XCUIScreen.main.screenshot().image
            XCTAssertEqual(isDark(image), look == "dunkel", "\(name): image is not \(look)")
            XCTAssertNoThrow(try image.pngData()?.write(to: url.appendingPathComponent("\(name).png")))
        }
        appearance("hell")
    }

    /** Page background at the left edge, half height: light is #F1F3F5, dark #000000 (grey behind dialogs). */
    private func isDark(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage,
              let dot = cg.cropping(to: CGRect(x: 8, y: cg.height / 2, width: 1, height: 1)) else { return false }
        var p = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        ctx?.draw(dot, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Int(p[0]) + Int(p[1]) + Int(p[2]) < 3 * 110
    }

    /** Signal to the app (debug build only, see `DebugAppearance`). */
    private func appearance(_ look: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("de.linolaske.ekg.\(look)" as CFString), nil, nil, true)
        Thread.sleep(forTimeInterval: 0.8)
    }
}
