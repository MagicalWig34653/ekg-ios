import XCTest

/** Which event gives which haptic, without the app (EKG/Haptics.swift is compiled into the test bundle). */
final class HapticsTests: XCTestCase {
    /// Stands in for the phone and counts what it would have played.
    private final class Counter: HapticPlayer {
        var played: [Haptic] = []
        func play(_ haptic: Haptic) { played.append(haptic) }
    }

    func testEveryEventHasItsHaptic() {
        let expected: [HapticEvent: Haptic] = [
            .recordingStarted: .heavy, .marker: .rigid, .recordingSaved: .success, .strapConnected: .light,
            .strapLost: .warning, .poorContact: .warning, .failure: .warning, .keyPress: .light, .deleted: .warning,
        ]
        XCTAssertEqual(Set(expected.keys), Set(HapticEvent.allCases), "every event needs an expectation")
        for event in HapticEvent.allCases {
            let counter = Counter()
            Haptics(player: counter).signal(event)
            XCTAssertEqual(counter.played, [expected[event]!], "\(event)")
        }
    }

    /// Ticks five times a second like the app: a signal that does not change must stay silent, above all no heartbeat.
    func testSteadySignalIsSilent() {
        var watch = HapticWatch()
        _ = watch.observe(up: true, realStrap: true, contact: .good, storage: nil, at: 0)
        for tick in 1...3000 {
            XCTAssertEqual(watch.observe(up: true, realStrap: true, contact: .good, storage: nil, at: Double(tick) / 5), [])
        }
    }

    func testStrapConnectedAndLostOncePerEvent() {
        var watch = HapticWatch()
        var seen: [HapticEvent] = []
        func run(_ seconds: Range<Int>, up: Bool) {
            for tick in (seconds.lowerBound * 5)..<(seconds.upperBound * 5) {
                seen += watch.observe(up: up, realStrap: true, contact: up ? .good : .other, storage: nil, at: Double(tick) / 5)
            }
        }
        run(0..<5, up: false)
        XCTAssertEqual(seen, [], "a strap that never was there cannot be lost")
        run(5..<10, up: true)
        XCTAssertEqual(seen, [.strapConnected])
        run(10..<60, up: false)
        XCTAssertEqual(seen, [.strapConnected, .strapLost], "once, not as long as it is gone")
        run(60..<70, up: true)
        XCTAssertEqual(seen, [.strapConnected, .strapLost, .strapConnected])
    }

    /// The core builds a new link when a recording is closed: down for one tick is not a lost strap.
    func testOneTickWithoutLinkIsNoLoss() {
        var watch = HapticWatch()
        _ = watch.observe(up: true, realStrap: true, contact: .good, storage: nil, at: 0)
        XCTAssertEqual(watch.observe(up: false, realStrap: true, contact: .other, storage: nil, at: 0.2), [])
        XCTAssertEqual(watch.observe(up: true, realStrap: true, contact: .good, storage: nil, at: 0.4), [])
        XCTAssertEqual(watch.observe(up: false, realStrap: true, contact: .other, storage: nil, at: 5), [], "counts anew")
    }

    func testSampleDataClaimNoStrapButShowTheirOutage() {
        var watch = HapticWatch()
        XCTAssertEqual(watch.observe(up: true, realStrap: false, contact: .good, storage: nil, at: 0), [])
        XCTAssertEqual(watch.observe(up: false, realStrap: false, contact: .other, storage: nil, at: 1), [])
        XCTAssertEqual(watch.observe(up: false, realStrap: false, contact: .other, storage: nil, at: 3), [.strapLost])
        XCTAssertEqual(watch.observe(up: true, realStrap: false, contact: .good, storage: nil, at: 4), [.strapConnected])
    }

    func testPoorContactWarnsOnceUntilItWasGoodAgain() {
        var watch = HapticWatch()
        var seen: [HapticEvent] = []
        for (second, contact) in [HapticWatch.Contact.other, .poor, .poor, .other, .poor, .good, .poor, .poor].enumerated() {
            seen += watch.observe(up: true, realStrap: false, contact: contact, storage: nil, at: Double(second))
        }
        XCTAssertEqual(seen, [.poorContact, .poorContact])
    }

    func testStorageWarningIsAFailureOncePerKind() {
        var watch = HapticWatch()
        var seen: [HapticEvent] = []
        for (second, storage) in [nil, "low", "low", "failing", "failing", nil, "low"].enumerated() {
            seen += watch.observe(up: true, realStrap: false, contact: .good, storage: storage, at: Double(second))
        }
        XCTAssertEqual(seen, [.failure, .failure, .failure])
    }

    /// Another strap was chosen, or the app has let go of it in the background: nothing was lost.
    func testStartingOverIsSilent() {
        var watch = HapticWatch()
        _ = watch.observe(up: true, realStrap: true, contact: .good, storage: nil, at: 0)
        watch.startOver()
        XCTAssertEqual(watch.observe(up: false, realStrap: true, contact: .other, storage: nil, at: 1), [])
        XCTAssertEqual(watch.observe(up: false, realStrap: true, contact: .other, storage: nil, at: 9), [])
        XCTAssertEqual(watch.observe(up: true, realStrap: true, contact: .good, storage: nil, at: 10), [.strapConnected])
    }
}
