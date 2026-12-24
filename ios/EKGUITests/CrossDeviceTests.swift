import XCTest

/** The iPhone's half of tools/cross-e2e.sh: the other side is the real Karoo app in an emulator. */
final class CrossDeviceTests: XCTestCase {
    func testPairedOnceThenByItself() throws {
        let env = ProcessInfo.processInfo.environment
        guard let code = env["KAROO_CODE"] else { throw XCTSkip("only with tools/cross-e2e.sh") }
        let look = env["LOOK"] ?? "light"
        let app = XCUIApplication()
        app.launchArguments = ["-reset", "-karooCode", code, "-look", look]
        app.launch()
        app.buttons["Verstanden"].tap()
        app.buttons["tab.list"].tap()
        let rows = app.buttons.matching(identifier: "recording")
        for (n, name) in [(1, "42-cross-paired"), (2, "43-cross-by-itself")] { // not a single tap in between
            wait(for: [expectation(for: NSPredicate(format: "count == %d", n), evaluatedWith: rows)], timeout: 120)
            Thread.sleep(forTimeInterval: 1)
            guard let dir = env["SHOTS_DIR"] else { continue }
            let url = URL(fileURLWithPath: dir).appendingPathComponent(look)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try XCUIScreen.main.screenshot().pngRepresentation.write(to: url.appendingPathComponent("\(name).png"))
        }
        XCTAssertTrue(rows.firstMatch.label.contains("Beispieldaten"), "sample data stay marked as such")
    }
}
