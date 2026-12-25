import XCTest

/**
 * Thirty recordings of two hours each (invented sample data, written by the debug build): the files are read beside the
 * main thread, so the app starts at once and every key answers while and after it reads. Times come from the app's own log.
 */
final class LongListTests: XCTestCase {
    private var app = XCUIApplication()
    private let log = NSTemporaryDirectory() + "stalls.log"
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"
    /// Longest time the main thread may be blocked in one piece.
    private let limit = 350
    private var seen = 0
    private var phases: [(name: String, stalls: [Int])] = []

    override func setUp() {
        continueAfterFailure = false
    }

    func testAppKeepsAnsweringWithManyLongRecordings() {
        launch("-reset", "-seed", "30", "-stallLog", log)
        app.buttons["Verstanden"].tap()
        let launchMs = times("launch").first ?? -1
        tab("Aufzeichnungen")

        let rows = app.buttons.matching(identifier: "recording")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 300), "the list does not appear")
        for _ in 0..<3 { app.swipeUp() }
        for _ in 0..<3 { app.swipeDown() }
        shot("41-list-long")
        phase("load and scroll the list")

        rows.firstMatch.tap()
        trace()
        shot("42-detail-long")
        app.buttons["back"].tap()
        phase("open a long recording")

        tab("Aufnahme")
        app.buttons["Aufzeichnung starten"].tap()
        app.buttons["Stopp"].tap()
        app.buttons["Stopp bestätigen"].tap()
        phase("start and stop")
        app.buttons["Fertig"].tap()
        // only the new recording names a source: the written ones have none
        let new = app.buttons.matching(NSPredicate(format: "identifier == 'recording' AND label CONTAINS 'Beispieldaten'"))
        XCTAssertTrue(new.firstMatch.waitForExistence(timeout: 120), "the finished recording is missing")
        phase("finish")

        rows.element(boundBy: 1).tap()
        trace()
        app.buttons["Exportieren"].tap()
        XCTAssertTrue(app.buttons["Teilen"].waitForExistence(timeout: 300), "export did not finish")
        phase("export a long recording")

        app.buttons["more"].tap()
        app.buttons["Löschen"].tap()
        app.buttons["Endgültig löschen"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 60))
        tab("Aufnahme")
        tab("Aufzeichnungen")
        phase("delete it and switch tabs")

        print("MEASURE launch=\(launchMs)ms " + phases.map { "[\($0.name): \($0.stalls)ms]" }.joined(separator: " "))
        XCTAssertTrue((0..<1000).contains(launchMs), "the launch reads the recordings on the main thread: \(launchMs) ms")
        for p in phases {
            XCTAssertLessThan(p.stalls.max() ?? 0, limit, "main thread blocked during: \(p.name)")
        }
    }

    /// While the files are read the app shows placeholders in the shape of the strips, and the keys work.
    func testPlaceholdersWhileRecordingsAreRead() {
        launch("-reset", "-seed", "2", "-readSeconds", "20")
        app.buttons["Verstanden"].tap()
        tab("Aufzeichnungen")
        let list = app.descendants(matching: .any)["loadingList"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 3), "no placeholder for the list")
        XCTAssertFalse(app.staticTexts["Noch keine Aufzeichnung."].exists, "still reading is not empty")
        shot("40-list-loading")
        let rows = app.buttons.matching(identifier: "recording")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 60))
        rows.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["loadingTrace"].firstMatch.waitForExistence(timeout: 3),
                      "no placeholder for the recording")
        shot("43-detail-loading")
        app.buttons["back"].tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "back does not work while loading")
    }

    private func launch(_ args: String...) {
        app.launchArguments = args + ["-look", look]
        app.launch()
        XCTAssertTrue(app.buttons["Verstanden"].waitForExistence(timeout: 300))
    }

    private func tab(_ name: String) { app.tabBars.buttons[name].tap() }

    private func trace() {
        XCTAssertTrue(app.descendants(matching: .any)["recordedTrace"].firstMatch.waitForExistence(timeout: 120), "no trace")
    }

    private func times(_ kind: String) -> [Int] {
        let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { $0.hasPrefix(kind + " ") }.compactMap { Int($0.split(separator: " ")[1]) }
    }

    /// Closes a phase: the longest block the app logged since the last one.
    private func phase(_ name: String) {
        Thread.sleep(forTimeInterval: 0.3) // the app logs a block only once its timer runs again
        let all = times("stall")
        phases.append((name, Array(all.dropFirst(seen))))
        seen = all.count
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appendingPathComponent("\(name).png"))
    }
}
