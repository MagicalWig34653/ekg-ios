import XCTest

/**
 * The Live Activity, used from outside the app: lock screen and Dynamic Island of the simulator (SpringBoard), with the
 * replayed sample data.
 */
extension E2ETests {
    private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    /** Time, pulse and contact with the screen locked; marker and stop from there land in the same recording. */
    func testLockScreenShowsTheRecordingAndItsKeysWork() {
        launch("-reset", "-askNotifications")
        app.buttons["Verstanden"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        app.buttons["Aufzeichnung starten"].tap()
        answerNotifications(allow: false) // denied: everything else has to work all the same
        label("displayPulse", contains: "72", timeout: 20)
        shot("40-app-pulse")

        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        systemShot("41-island")

        lock()
        onLockScreen("Aufzeichnung läuft")
        onLockScreen("Kontakt gut")
        onLockScreen("Puls 72")
        systemShot("42-lock-running")

        key("Marker setzen").tap()
        expectKey("Marker setzen · 1", "the marker does not arrive")

        key("Stopp").tap()
        expectKey("Stopp bestätigen", "one tap must ask, not stop")
        systemShot("43-lock-confirm")
        expectKey("Stopp", "without a second tap the recording keeps running")
        onLockScreen("Aufzeichnung läuft")

        stopOnLockScreen()
        onLockScreen("1 Marker")
        systemShot("44-lock-saved")

        unlock()
        app.activate()
        XCTAssertTrue(app.buttons["Fertig"].waitForExistence(timeout: 10), "the app has not stopped the same recording")
        app.buttons["Fertig"].tap()
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "recording").count, 1)
        XCTAssertTrue(row.label.contains("1 Marker"), row.label)
    }

    /**
     * A lost strap: shown with its duration, one notification after 30 s, then back; pulse off takes the pulse away.
     * The test takes the strap away and brings it back itself, so a slow machine cannot miss either state. The simulator
     * suspends the locked app and has no strap whose packets wake it, so a key on the lock screen wakes it to see the
     * return (on the phone every packet does).
     */
    func testLockScreenShowsStrapLossNotifiesOnceAndCanHidePulse() {
        let away = NSTemporaryDirectory() + "strap-away"
        try? FileManager.default.removeItem(atPath: away)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: away) }
        launch("-reset", "-askNotifications", "-strapAwayWhile", away, "-warningRefusedOnce") // one retry is needed
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        answerNotifications(allow: true)
        label("displayRight", contains: "Kontakt gut", timeout: 60)
        let gone = Date()
        XCTAssertTrue(FileManager.default.createFile(atPath: away, contents: nil))
        // the locked simulator may suspend the app just as the strap drops, so the loss has to be seen before locking
        see("Kein Signal vom Gurt", contains: true, timeout: 60)
        lock()
        onLockScreen("Puls unbekannt") // first: only the display says this, the warning has the title "Gurt verloren" too
        onLockScreen("Gurt verloren")
        let notification = springboard.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Seit 30 s kein Signal")).firstMatch
        if !notification.waitForExistence(timeout: 90) {
            springboard.swipeUp() // iOS may have put it into the list behind the lock screen
        }
        if !notification.waitForExistence(timeout: 5) {
            print(springboard.debugDescription)
            systemShot("99-notification-missing")
            XCTFail("no notification about the lost strap")
        }
        // 30 s after the last packet, which came less than a second before the strap went
        XCTAssertGreaterThan(Date().timeIntervalSince(gone), 28, "the notification came too early")
        allowLiveActivity()
        systemShot("45-lock-strap-lost")
        XCTAssertNoThrow(try FileManager.default.removeItem(atPath: away)) // the strap is back
        unlock() // after minutes the locked screen has gone dark: lock again, so that the tap lands on the key
        lock()
        expectKey("Marker setzen", "no key for a marker")
        key("Marker setzen").tap() // wakes the app
        onLockScreen("Aufzeichnung läuft")
        onLockScreen("Puls 72")
        XCTAssertTrue(notification.waitForNonExistence(timeout: 10), "the old warning stays after the strap is back")

        unlock()
        app.activate()
        app.buttons["strapKey"].tap()
        let toggle = app.switches["Puls auf dem Sperrbildschirm"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1", "on by default")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        shot("46-pulse-switch")
        app.buttons["Schließen"].tap()
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 3)
        systemShot("47-island-without-pulse")
        lock()
        onLockScreen("Aufzeichnung läuft")
        XCTAssertTrue(lockText("Puls").waitForNonExistence(timeout: 10), "the pulse is still shown")
        systemShot("48-lock-without-pulse")
        unlock()
        app.activate()
        Thread.sleep(forTimeInterval: 3) // a tap while the app is still sliding in is swallowed
        stop()
    }

    /**
     * After a stop: the list and the recording do not claim that it runs, "Gespeichert" leaves the lock screen as soon as
     * something records again, and exporting closes the stopped recording. Only the first stop comes from the lock screen:
     * after some minutes there the simulator's SpringBoard takes two minutes per tap, longer than "Sicher?" waits.
     */
    func testSavedDisplayMakesWayAndTheListDoesNotClaimItRuns() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)

        lock()
        onLockScreen("Aufzeichnung läuft")
        stopOnLockScreen()
        lockText("In der App ansehen").tap()
        let row = app.buttons["recording"]
        XCTAssertTrue(row.waitForExistence(timeout: 30), "the link does not lead to the list")
        Thread.sleep(forTimeInterval: 3) // a tap while the app is still sliding in is swallowed
        XCTAssertFalse(row.label.contains("läuft gerade"), row.label)
        shot("50-list-after-link")
        row.tap()
        XCTAssertTrue(app.buttons["Exportieren"].waitForExistence(timeout: 5), "a stopped recording is offered as running")
        XCTAssertFalse(app.staticTexts["status"].label.contains("läuft"), app.staticTexts["status"].label)
        shot("51-detail-after-link")
        app.buttons["back"].tap()

        app.tabBars.buttons["Aufnahme"].tap()
        app.buttons["Weiter aufzeichnen"].tap()
        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 5))
        expectOnlyTheRunningDisplay(shot: "52-lock-after-resume")

        app.buttons["Stopp"].tap()
        app.buttons["Stopp bestätigen"].tap() // "Gespeichert" again, the recording still open
        app.tabBars.buttons["Aufzeichnungen"].tap()
        row.tap()
        app.buttons["Exportieren"].tap()
        see("✓ Exportiert", timeout: 30)
        app.buttons["back"].tap()
        app.tabBars.buttons["Aufnahme"].tap()
        app.buttons["Aufzeichnung starten"].tap() // exporting has closed the stopped one
        expectOnlyTheRunningDisplay(shot: "53-lock-new-after-saved")
        stop()
    }

    private func expectOnlyTheRunningDisplay(shot name: String) {
        lock()
        onLockScreen("Aufzeichnung läuft")
        XCTAssertTrue(lockText("Gespeichert").waitForNonExistence(timeout: 30), "\"Gespeichert\" lies over the running recording")
        systemShot(name)
        unlock()
        app.activate()
        Thread.sleep(forTimeInterval: 3)
    }

    /** iOS refuses or ends the display: the recording goes on. */
    func testRecordingGoesOnWithoutTheDisplay() {
        for flags in [["-activityRefused"], ["-activityEndsAfter", "3"]] {
            launch(["-reset"] + flags)
            app.buttons["Verstanden"].tap()
            app.buttons["Aufzeichnung starten"].tap()
            Thread.sleep(forTimeInterval: 8)
            XCTAssertTrue(app.buttons["Stopp"].exists, "\(flags): the recording must still be running")
            lock()
            XCTAssertFalse(lockText("Aufzeichnung läuft").waitForExistence(timeout: 3), "\(flags): there is still a display")
            unlock()
            app.activate()
            app.buttons["Marker setzen"].tap()
            stop()
            XCTAssertTrue(app.buttons["recording"].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    /** The app is killed while recording: the display must not go on claiming that it records. */
    func testNoRunningDisplayAfterACrash() {
        launch("-reset")
        app.buttons["Verstanden"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        label("displayRight", contains: "Kontakt gut", timeout: 30)
        lock()
        onLockScreen("Aufzeichnung läuft")
        app.terminate()
        onLockScreen("Stand unbekannt")
        XCTAssertFalse(lockText("Aufzeichnung läuft").exists)
        systemShot("49-lock-after-crash")
        unlock()
        launch()
        Thread.sleep(forTimeInterval: 3)
        lock()
        XCTAssertFalse(lockText("Stand unbekannt").waitForExistence(timeout: 3), "the old display is still there")
        unlock()
    }

    // MARK: SpringBoard

    private func lock() {
        // a test that fails here must not leave the next one behind a locked screen
        addTeardownBlock { [self] in
            unlock()
            unlock()
        }
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        Thread.sleep(forTimeInterval: 1)
        XCUIDevice.shared.press(.home) // wakes to the lock screen
        Thread.sleep(forTimeInterval: 2)
        allowLiveActivity()
    }

    private func unlock() {
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
    }

    /** iOS asks on the lock screen, the first time, whether this app may go on showing activities. */
    private func allowLiveActivity(wait: TimeInterval = 3) {
        let names = ["Erlauben", "Immer erlauben", "Allow", "Always Allow"]
        let ask = springboard.buttons.matching(NSPredicate(format: "label IN %@", names)).firstMatch
        if ask.waitForExistence(timeout: wait) { ask.tap() }
    }

    /** Asked once per installation: tools/ios-e2e.sh runs the test that says no first and removes the app afterwards. */
    private func answerNotifications(allow: Bool) {
        // the system question comes in the simulator's language: German on a developer's Mac, English on CI
        let names = allow ? ["Erlauben", "Allow"] : ["Nicht erlauben", "Don’t Allow"]
        let button = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", names)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no question about notifications")
        button.tap()
    }

    /** Text of the display itself: the warning about the lost strap says some of the same words and is left out. */
    private func lockText(_ text: String) -> XCUIElement {
        let match = NSPredicate(format: "label CONTAINS %@ AND NOT label CONTAINS %@", text, "Brustgurt")
        return springboard.descendants(matching: .any).matching(match).firstMatch
    }

    /**
     * The first time the widget process draws the display, a small CI machine needs much longer than a phone, and the
     * lock screen may stay empty until it is woken again.
     */
    private func onLockScreen(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        for attempt in 1...3 {
            if lockText(text).waitForExistence(timeout: 120) {
                return allowLiveActivity(wait: 0) // the question may only appear with the first drawn display
            }
            if attempt < 3 {
                unlock()
                lock()
            }
        }
        print(springboard.debugDescription)
        systemShot("99-lock-missing")
        XCTFail("not on the lock screen: \(text)", file: file, line: line)
    }

    private func key(_ label: String) -> XCUIElement { springboard.buttons[label].firstMatch }

    /** A busy CI simulator has taken almost 3 minutes to hand a key to the running app. */
    private func expectKey(_ label: String, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
        if !key(label).waitForExistence(timeout: 240) {
            systemShot("99-key-missing") // what the display shows instead
            XCTFail(why, file: file, line: line)
        }
    }

    /**
     * The question is open for 5 s and a small CI machine needs longer than that to find the second key, so both taps
     * go to the same place without looking in between. That one tap only asks is checked before.
     */
    private func stopOnLockScreen() {
        for _ in 1...3 {
            expectKey("Stopp", "no key to stop")
            let frame = key("Stopp").frame
            let place = springboard.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
            place.tap()
            Thread.sleep(forTimeInterval: 1.5)
            place.tap()
            if lockText("Gespeichert").waitForExistence(timeout: 30) { break }
        }
        onLockScreen("Gespeichert")
    }
}
