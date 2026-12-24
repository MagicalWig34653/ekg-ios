import XCTest

/**
 * Recordings from the Karoo in the real app: the demo Karoo runs on the Mac (tools/ios-e2e.sh starts it), the simulator shares
 * its network. The text of the QR code comes as a launch argument, because the simulator has no camera.
 */
final class KarooTests: XCTestCase {
    private var app = XCUIApplication()
    private var karoo: DemoKaroo!
    private let look = ProcessInfo.processInfo.environment["LOOK"] ?? "light"

    override func setUpWithError() throws {
        continueAfterFailure = false
        karoo = DemoKaroo(port: try XCTUnwrap(ProcessInfo.processInfo.environment["KAROO_CONTROL"].flatMap { UInt16($0) }, "run tools/ios-e2e.sh"))
    }

    func testPairedOnceThenNewRecordingsComeByThemselves() throws {
        let first = try karoo("add")
        launch("-reset", "-karooCode", try karoo("pair"))
        app.buttons["Verstanden"].tap()
        app.buttons["tab.list"].tap()
        try arrives([first])
        XCTAssertTrue(app.buttons["recording"].firstMatch.label.contains("Beispieldaten"), "sample data stay marked as such")

        // a ride on the Karoo; afterwards the new recording comes without a tap
        try karoo("leave")
        try karoo("ride on")
        let second = try karoo("ride off")
        try arrives([first, second])
        shot("41-from-karoo")

        // the pairing survives the end of the app
        launch()
        app.buttons["tab.list"].tap()
        let third = try karoo("add")
        try arrives([first, second, third])

        // the iPhone records itself: nothing comes until it is done
        app.buttons["tab.record"].tap()
        app.buttons["Aufzeichnung starten"].tap()
        XCTAssertTrue(app.buttons["Stopp"].waitForExistence(timeout: 5))
        let fourth = try karoo("add")
        try stays([first, second, third])
        app.buttons["Stopp"].tap()
        app.buttons["Stopp bestätigen"].tap()
        app.buttons["Fertig"].tap()
        try arrives([first, second, third, fourth], own: 1)

        // in the background neither
        XCUIDevice.shared.press(.home)
        let fifth = try karoo("add")
        try stays([first, second, third, fourth])
        app.activate()
        try arrives([first, second, third, fourth, fifth], own: 1)
        XCTAssertEqual(try karoo.state().paired, true)
    }

    private func launch(_ args: String...) {
        app = XCUIApplication()
        app.launchArguments = args + ["-look", look]
        app.launch()
    }

    /// The Karoo knows it and the list shows it, each one once.
    private func arrives(_ ids: [String], own: Int = 0, line: UInt = #line) throws {
        let until = Date(timeIntervalSinceNow: 60)
        while try karoo.state().onPhone != ids, Date() < until { Thread.sleep(forTimeInterval: 0.5) }
        XCTAssertEqual(try karoo.state().onPhone, ids, line: line)
        let rows = app.buttons.matching(identifier: "recording")
        let all = expectation(for: NSPredicate(format: "count == %d", ids.count + own), evaluatedWith: rows)
        wait(for: [all], timeout: 10)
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
