import XCTest

/**
 * Recordings from the Karoo in the real app: the demo Karoo runs on the Mac (tools/ios-e2e.sh starts it), the simulator shares
 * its network. It has no camera, so the text of the QR code in front of it is in a file.
 */
final class KarooTests: XCTestCase {
    private var app = XCUIApplication()
    private var karoo: DemoKaroo!
    private let camera = FileManager.default.temporaryDirectory.appendingPathComponent("camera.txt")
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    override func setUpWithError() throws {
        continueAfterFailure = false
        karoo = DemoKaroo(port: try XCTUnwrap(ProcessInfo.processInfo.environment["KAROO_CONTROL"].flatMap { UInt16($0) }, "run tools/ios-e2e.sh"))
        try karoo("reset")
        try hold("")
    }

    func testPairedOnceThenNewRecordingsComeByThemselves() throws {
        let first = try karoo("add"), big = try karoo("add 400")
        launch("-reset")
        app.buttons["Verstanden"].tap()
        app.tabBars.buttons["Aufzeichnungen"].tap()
        see("Oder hole sie vom Karoo")
        shot("50-empty")
        app.buttons["karooKey"].tap()
        label("displayRight", "nicht gekoppelt")
        see("nungen vom Karoo holen")
        shot("51-not-paired")
        app.buttons["QR-Code scannen"].tap()
        see("Halte die Kamera auf den QR-Code am Karoo.")
        shot("52-camera")
        try hold("https://example.org/menu")
        see("Das ist kein QR-Code vom Karoo.")
        shot("53-foreign-code")
        try hold("EKG2:new")
        see("von einer neueren Karoo-App")

        try karoo("slow 300")
        try hold(try karoo("pair"))
        see("Gekoppelt. Jetzt kommen die Aufzeichnungen.")
        label("displayRight", "2 von 2")
        label("displaySummary", "kommt gerade an")
        shot("54-paired-arriving")
        app.buttons["Schließen"].tap() // it goes on without the sheet
        label("displayLeft", "neu vom Karoo")
        shot("55-arriving-list")
        try karoo("slow 0")
        try arrives([first, big])
        see("vom Karoo · ⚠ Lücken 0:03 · gerade angekommen")
        XCTAssertTrue(app.buttons["recording"].firstMatch.label.contains("Beispieldaten"), "sample data stay marked as such")
        try karoo("leave")

        app.buttons["karooKey"].tap()
        label("displayRight", "gekoppelt")
        label("displayBig", "2 Aufzeichnungen von dort")
        label("displaySummary", "alle da", timeout: 40)
        see("zuletzt übertragen")
        shot("56-paired")
        app.buttons["Schließen"].tap()

        // a ride on the Karoo: nothing comes, said calmly; afterwards the new recording comes without a tap
        try karoo("ride on")
        app.buttons["karooKey"].tap()
        label("displayRight", "antwortet nicht", timeout: 40) // instead of "gekoppelt", as drawn
        XCTAssertFalse(display("displaySummary", "label == 'antwortet nicht'").exists, "said once")
        see("Der Karoo antwortet nicht.")
        shot("57-no-answer")
        app.buttons["Schließen"].tap()
        let second = try karoo("ride off")
        try arrives([first, big, second])
        shot("41-from-karoo")
        // the Karoo is back: nothing about waiting any more
        app.buttons["karooKey"].tap()
        label("displaySummary", "alle da", timeout: 40)
        XCTAssertFalse(app.staticTexts["Neues kommt, sobald EKG am Karoo offen ist."].exists)
        shot("57b-answers-again")
        app.buttons["Schließen"].tap()

        // lost once and back with nothing new: the note goes away too
        try karoo("drop 1")
        app.buttons["karooKey"].tap()
        label("displaySummary", "wartet", timeout: 40)
        label("displaySummary", "alle da", timeout: 40)
        XCTAssertFalse(app.staticTexts["Neues kommt, sobald EKG am Karoo offen ist."].exists)
        shot("57c-back-nothing-new")
        app.buttons["Schließen"].tap()

        // the pairing survives the end of the app
        launch()
        app.tabBars.buttons["Aufzeichnungen"].tap()
        let third = try karoo("add")
        try arrives([first, big, second, third])

        // the iPhone records itself: nothing comes until it is done
        app.tabBars.buttons["Aufnahme"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 5))
        let fourth = try karoo("add")
        app.tabBars.buttons["Aufzeichnungen"].tap()
        app.buttons["karooKey"].tap()
        see("Dieses iPhone zeichnet selbst auf.")
        XCTAssertFalse(app.buttons["QR-Code scannen"].exists)
        shot("58-iphone-records")
        try stays([first, big, second, third])
        app.buttons["Schließen"].tap()
        app.tabBars.buttons["Aufnahme"].tap()
        app.buttons["Stopp"].tap()
        app.buttons["Stopp bestätigen"].tap()
        app.buttons["Fertig"].tap()
        try arrives([first, big, second, third, fourth], own: 1)

        // in the background neither
        XCUIDevice.shared.press(.home)
        let fifth = try karoo("add")
        try stays([first, big, second, third, fourth])
        app.activate()
        try arrives([first, big, second, third, fourth, fifth], own: 1)
        XCTAssertEqual(try karoo.state().paired, true)

        // turned off, nothing comes by itself
        app.buttons["karooKey"].tap()
        let automatic = app.switches.firstMatch
        automatic.switches.firstMatch.tap()
        see("aus: Neue kommen erst")
        shot("59-automatic-off")
        let sixth = try karoo("add")
        try stays([first, big, second, third, fourth, fifth])
        automatic.switches.firstMatch.tap()
        try arrives([first, big, second, third, fourth, fifth, sixth], own: 1)

        // no longer paired, on both sides; what is here stays
        app.buttons["Kopplung aufheben …"].tap()
        XCTAssertTrue(app.alerts["Kopplung aufheben?"].waitForExistence(timeout: 5))
        shot("60-unpair")
        app.alerts.buttons["Abbrechen"].tap()
        label("displayRight", "gekoppelt")
        app.buttons["Kopplung aufheben …"].tap()
        app.alerts.buttons["Kopplung aufheben"].tap()
        label("displayRight", "nicht gekoppelt")
        let until = Date(timeIntervalSinceNow: 10)
        while try karoo.state().paired, Date() < until { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertFalse(try karoo.state().paired)
        app.buttons["Schließen"].tap()
        label("displayBig", "8 Aufzeichnungen")
    }

    /// The person decides, also while the first recordings are still coming.
    func testTurnedOffAndUnpairedInTheMiddle() throws {
        _ = try karoo("add 400")
        launch("-reset")
        open()
        try karoo("slow 300")
        app.buttons["QR-Code scannen"].tap()
        try hold(try karoo("pair"))
        see("Gekoppelt. Jetzt kommen die Aufzeichnungen.")
        app.buttons["Schließen"].tap()
        app.buttons["karooKey"].tap()
        label("displayRight", "gekoppelt")
        label("displaySummary", "eine kommt gerade")
        let automatic = app.switches.firstMatch
        automatic.switches.firstMatch.tap()
        see("aus: Neue kommen erst")
        let sent = try karoo.state().pieces
        Thread.sleep(forTimeInterval: 3)
        XCTAssertLessThanOrEqual(try karoo.state().pieces, sent + 3, "it goes on")
        see("aus: Neue kommen erst")
        try karoo("leave")
        automatic.switches.firstMatch.tap()
        label("displaySummary", "eine kommt gerade", timeout: 40)
        app.buttons["Kopplung aufheben …"].tap()
        app.alerts.buttons["Kopplung aufheben"].tap()
        label("displayRight", "nicht gekoppelt")
        Thread.sleep(forTimeInterval: 4)
        label("displayRight", "nicht gekoppelt")
        XCTAssertEqual(try karoo.state().onPhone, [])
        XCTAssertFalse(try karoo.state().paired)
    }

    /// Given up while it waits for the Karoo: nothing about waiting stays.
    func testGivenUpWhileWaiting() throws {
        _ = try karoo("add")
        launch("-reset")
        open()
        app.buttons["QR-Code scannen"].tap()
        try hold(try karoo("pair"))
        label("displayBig", "1 Aufzeichnung von dort", timeout: 30)
        try karoo("leave")
        try hold("")
        try karoo("ride on")
        let note = app.staticTexts["Neues kommt, sobald EKG am Karoo offen ist."]
        label("displaySummary", "wartet", timeout: 40)
        let automatic = app.switches.firstMatch
        automatic.switches.firstMatch.tap()
        see("aus: Neue kommen erst")
        XCTAssertFalse(note.exists)
        automatic.switches.firstMatch.tap()
        label("displaySummary", "wartet", timeout: 40)
        app.buttons["Kopplung aufheben …"].tap()
        app.alerts.buttons["Kopplung aufheben"].tap()
        label("displayRight", "nicht gekoppelt")
        XCTAssertFalse(note.exists)
        shot("57d-given-up-while-waiting")
    }

    /// A pairing QR code of a stranger must not take the place of the own Karoo without a word.
    func testAnotherPairingAsksFirst() throws {
        _ = try karoo("add")
        launch("-reset")
        open()
        app.buttons["QR-Code scannen"].tap()
        try hold(try karoo("pair"))
        label("displayRight", "gekoppelt")
        try karoo("leave")
        try hold("")
        app.buttons["QR-Code scannen"].tap()
        try hold(try karoo("pair"))
        XCTAssertTrue(app.alerts["Kopplung ersetzen?"].waitForExistence(timeout: 10))
        shot("79-replace-pairing")
        app.alerts.buttons["Abbrechen"].tap()
        // still paired; the Karoo showing the new code may not answer the old pairing meanwhile
        XCTAssertTrue(display("displayRight", "label IN {'gekoppelt', 'antwortet nicht'}").waitForExistence(timeout: 15))
        XCTAssertEqual(try karoo.state().paired, true)
        app.buttons["QR-Code scannen"].tap()
        XCTAssertTrue(app.alerts["Kopplung ersetzen?"].waitForExistence(timeout: 10))
        app.alerts.buttons["Ersetzen"].tap()
        label("displayRight", "gekoppelt", timeout: 30)
    }

    func testOneRecordingAlsoAfterABreak() throws {
        _ = try karoo("add")
        let id = try karoo("add 400")
        launch("-reset")
        open()
        try karoo("slow 300")
        app.buttons["QR-Code scannen"].tap()
        try hold(try karoo("one \(id)"))
        see("Bitte beide Apps offen lassen.")
        label("displaySummary", "kommt gerade an")
        XCTAssertTrue(display("displayRight", "label ENDSWITH ' MB'").exists)
        reached(20)
        shot("61-one-arriving")

        // taken back by the person: nothing is lost, and the next QR code goes on from there
        app.buttons["Abbrechen"].tap()
        label("displayRight", "nicht gekoppelt")
        try hold("")
        app.buttons["QR-Code scannen"].tap()
        try hold(try karoo("one \(id)"))
        label("displaySummary", "kommt gerade an")
        XCTAssertGreaterThanOrEqual(percent, 15, "it started again")

        // the Karoo starts recording in the middle
        reached(40)
        try karoo("ride on")
        label("displayRight", "unterbrochen", timeout: 30)
        see("Die Verbindung ist weg, der Rest fehlt noch.")
        label("displaySummary", "schon hier")
        XCTAssertGreaterThanOrEqual(percent, 40)
        shot("62-interrupted")
        try karoo("ride off")
        try karoo("slow 0")
        try hold(try karoo("one \(id)"))
        app.buttons["QR-Code scannen"].tap()

        // the sheet closes by itself, the recording is in the list, and only this one
        see("vom Karoo · ⚠ Lücken 20:00 · gerade angekommen")
        label("displayBig", "1 Aufzeichnung")
        XCTAssertEqual(try karoo.state().onPhone, [id])
        shot("63-one-arrived")
        app.buttons["karooKey"].tap()
        label("displayRight", "nicht gekoppelt")
    }

    func testAnExpiredCode() throws {
        let id = try karoo("add")
        launch("-reset")
        open()
        try hold(try karoo("one \(id) 1"))
        app.buttons["QR-Code scannen"].tap()
        see("Der QR-Code gilt nicht mehr.")
        shot("64-expired")
        try hold(try karoo("one \(id)"))
        app.buttons["QR-Code scannen"].tap()
        see("vom Karoo · ⚠ Lücken 0:03 · gerade angekommen")
    }

    /// What the simulator cannot produce, or only with another iPhone. Every reason has its own words and a way on.
    func testEveryReasonHasItsWords() throws {
        let id = try karoo("add")
        let reasons = [("used", "Diesen QR-Code hat schon ein anderes iPhone benutzt."), ("unreachable", "Gast-WLANs trennen Geräte oft voneinander."),
                       ("noWifi", "Dieses iPhone ist in keinem WLAN."), ("denied", "Der Karoo nimmt diesen QR-Code nicht an."),
                       ("anotherDevice", "Hier antwortet ein anderes Gerät als der Karoo."), ("gone", "Diese Aufzeichnung gibt es am Karoo nicht mehr."),
                       ("damaged", "Die Aufzeichnung kam nicht unversehrt an."), ("notSaved", "Das iPhone konnte die Kopplung nicht speichern."), ("noKey", "Das iPhone konnte seinen Schlüssel nicht benutzen."),
                       ("noSpace", "Kein Platz mehr auf dem iPhone.")]
        launch("-reset", "-karooFails", reasons.map(\.0).joined(separator: ",") + ",localNetworkForbidden")
        open()
        try hold(try karoo("one \(id)"))
        for (n, (name, words)) in reasons.enumerated() {
            app.buttons["QR-Code scannen"].tap()
            see(words)
            label("displaySummary", "noch nichts übertragen")
            shot(name == "notSaved" || name == "noKey" ? "72-\(name)" : "\(name == "noSpace" ? 72 : 65 + n)-\(name)")
        }
        app.buttons["Noch einmal versuchen"].tap() // after making room
        see("Die App darf dein WLAN nicht nutzen.")
        XCTAssertTrue(app.buttons["Einstellungen öffnen"].exists)
        shot("73-network-forbidden")
        // allowed in the settings: it goes on by itself
        XCUIDevice.shared.press(.home)
        app.activate()
        see("vom Karoo · ⚠ Lücken 0:03 · gerade angekommen")
    }

    func testTheCameraIsForbidden() {
        launch("-reset", "-cameraDenied")
        open()
        app.buttons["QR-Code scannen"].tap()
        see("Die App darf die Kamera nicht nutzen.")
        XCTAssertTrue(app.buttons["Einstellungen öffnen"].exists)
        shot("74-camera-forbidden")
    }

    func testVeryLargeType() throws {
        let id = try karoo("add")
        launch("-reset", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL")
        open()
        shot("75-large-not-paired")
        let scan = app.buttons["QR-Code scannen"]
        reach(scan)
        scan.tap()
        XCTAssertTrue(app.staticTexts["Halte die Kamera auf den QR-Code am Karoo."].waitForExistence(timeout: 5))
        shot("76-large-camera")
        try hold(try karoo("pair"))
        label("displayBig", "1 Aufzeichnung von dort", timeout: 30)
        shot("77-large-paired")
        reach(app.buttons["Kopplung aufheben …"])
        shot("78-large-paired-below")
        XCTAssertEqual(try karoo.state().onPhone, [id])
    }

    // MARK: Helpers

    private func launch(_ args: String...) {
        app = XCUIApplication()
        app.launchArguments = args + ["-look", look, "-cameraFile", camera.path]
        app.launch()
    }

    /// To the sheet about the Karoo.
    private func open() {
        app.buttons["Verstanden"].tap()
        app.tabBars.buttons["Aufzeichnungen"].tap()
        app.buttons["karooKey"].tap()
        label("displayRight", "nicht gekoppelt")
    }

    /// Holds this QR code in front of the camera.
    private func hold(_ text: String) throws { try text.write(to: camera, atomically: true, encoding: .utf8) }

    private func see(_ text: String, timeout: TimeInterval = 30, line: UInt = #line) {
        let any = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: timeout), "not seen: \(text)", line: line)
    }

    private func label(_ id: String, _ text: String, timeout: TimeInterval = 15, line: UInt = #line) {
        XCTAssertTrue(display(id, "label == '\(text)'").waitForExistence(timeout: timeout), "\(id) is not \(text)", line: line)
    }

    /// The list behind the sheet has a display too, so the text says which one is meant.
    private func display(_ id: String, _ format: String) -> XCUIElement {
        app.staticTexts.matching(identifier: id).matching(NSPredicate(format: format)).firstMatch
    }

    private var percent: Int {
        let big = display("displayBig", "label ENDSWITH 'übertragen'")
        return big.exists ? Int(big.label.prefix { $0.isNumber }) ?? -1 : -1
    }

    private func reached(_ least: Int, line: UInt = #line) {
        let until = Date(timeIntervalSinceNow: 40)
        while percent < least, Date() < until { Thread.sleep(forTimeInterval: 0.2) }
        XCTAssertGreaterThanOrEqual(percent, least, line: line)
    }

    /// Scrolls down to it.
    private func reach(_ key: XCUIElement, line: UInt = #line) {
        for _ in 0..<8 where !key.isHittable { app.swipeUp() }
        XCTAssertTrue(key.isHittable, line: line)
    }

    /// The Karoo knows it and the list shows it, each one once.
    private func arrives(_ ids: [String], own: Int = 0, line: UInt = #line) throws {
        let until = Date(timeIntervalSinceNow: 60)
        while try karoo.state().onPhone != ids, Date() < until { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertEqual(try karoo.state().onPhone, ids, line: line)
        if !app.buttons["Schließen"].exists { label("displayBig", "\(ids.count + own) Aufzeichnungen", line: line) }
    }

    /// Longer than the 20 s between two looks at the Karoo.
    private func stays(_ ids: [String], line: UInt = #line) throws {
        Thread.sleep(forTimeInterval: 25)
        XCTAssertEqual(try karoo.state().onPhone, ids, line: line)
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertNoThrow(try XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appendingPathComponent("\(name).png")))
    }
}
