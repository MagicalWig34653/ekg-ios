import XCTest

/**
 * Thirty recordings of two hours each (invented sample data, written by the debug build): the list is read beside the main
 * thread, so the app starts at once and keeps answering while it reads. Times come from the app's own log.
 */
final class LongListTests: XCTestCase {
    private let log = NSTemporaryDirectory() + "stalls.log"
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    override func setUp() {
        continueAfterFailure = false
    }

    func testAppKeepsAnsweringWithManyLongRecordings() {
        let app = XCUIApplication()
        app.launchArguments = ["-reset", "-seed", "30", "-stallLog", log, "-look", look]
        app.launch()
        XCTAssertTrue(app.buttons["Verstanden"].waitForExistence(timeout: 300))
        app.buttons["Verstanden"].tap()
        app.tabBars.buttons["Aufzeichnungen"].tap()
        shot("40-list-loading")

        let rows = app.buttons.matching(identifier: "recording")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 180), "the list does not appear")
        for _ in 0..<3 { app.swipeUp() }
        for _ in 0..<3 { app.swipeDown() }
        shot("41-list-long")
        app.tabBars.buttons["Aufnahme"].tap()
        app.tabBars.buttons["Aufzeichnungen"].tap()

        rows.firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["recordedTrace"].firstMatch.waitForExistence(timeout: 60))
        shot("42-detail-long")
        app.buttons["back"].tap()
        app.tabBars.buttons["Aufnahme"].tap()
        XCTAssertTrue(app.buttons["Aufzeichnung starten"].waitForExistence(timeout: 5))

        let lines = (try? String(contentsOfFile: log, encoding: .utf8))?.split(separator: "\n") ?? []
        func times(_ kind: String) -> [Int] {
            lines.filter { $0.hasPrefix(kind + " ") }.compactMap { Int($0.split(separator: " ")[1]) }
        }
        let launch = times("launch").first ?? -1
        let stalls = times("stall")
        print("MEASURE launch=\(launch)ms stalls=\(stalls.count) longest=\(stalls.max() ?? 0)ms sum=\(stalls.reduce(0, +))ms")
        XCTAssertTrue((0..<1000).contains(launch), "the launch reads the recordings on the main thread: \(launch) ms")
        XCTAssertLessThan(stalls.max() ?? 0, 700, "the main thread was blocked")
    }

    private func shot(_ name: String) {
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"] else { return }
        let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appendingPathComponent("\(name).png"))
    }
}
