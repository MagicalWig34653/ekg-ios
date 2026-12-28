import XCTest

/** The iPhone's half of tools/cross-e2e.sh: the other side is the real Karoo app in an emulator. */
final class CrossDeviceTests: XCTestCase {
    func testPairedOnceThenByItself() throws {
        let env = ProcessInfo.processInfo.environment
        guard let code = env["KAROO_CODE"] else { throw XCTSkip("only with tools/cross-e2e.sh") }
        let look = env["LOOK"] ?? "light"
        let camera = FileManager.default.temporaryDirectory.appendingPathComponent("camera.txt")
        try code.write(to: camera, atomically: true, encoding: .utf8)
        let app = XCUIApplication()
        app.launchArguments = ["-reset", "-cameraFile", camera.path, "-look", look]
        app.launch()
        app.buttons["Verstanden"].tap()
        app.tabBars.buttons["Aufzeichnungen"].tap()
        app.buttons["karooKey"].tap()
        app.buttons["QR-Code scannen"].tap()
        let paired = app.staticTexts.matching(identifier: "displayRight").matching(NSPredicate(format: "label == 'gekoppelt'")).firstMatch
        XCTAssertTrue(paired.waitForExistence(timeout: 60))
        func shot(_ name: String) throws {
            Thread.sleep(forTimeInterval: 1)
            guard let dir = env["SHOTS_DIR"] else { return }
            let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appendingPathComponent("\(name).png"))
        }
        // right after pairing the Karoo answers: everything is there, and nothing about waiting
        let complete = app.staticTexts.matching(identifier: "displaySummary").matching(NSPredicate(format: "label == 'alle da'")).firstMatch
        XCTAssertTrue(complete.waitForExistence(timeout: 10), "the Karoo did not answer right after pairing")
        try shot("42-cross-paired")
        XCTAssertFalse(app.staticTexts["Neues kommt, sobald EKG am Karoo offen ist."].exists)
        XCTAssertFalse(app.staticTexts["Der Karoo antwortet nicht."].exists)
        app.buttons["Schließen"].tap()
        let rows = app.buttons.matching(identifier: "recording")
        for n in [1, 2] { // not a single tap in between
            wait(for: [expectation(for: NSPredicate(format: "count == %d", n), evaluatedWith: rows)], timeout: 120)
        }
        try shot("43-cross-by-itself")
        XCTAssertTrue(rows.firstMatch.label.contains("Beispieldaten"), "sample data stay marked as such")
        XCTAssertTrue(rows.firstMatch.label.contains("vom Karoo"), rows.firstMatch.label)
    }
}
