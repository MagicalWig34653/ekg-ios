import XCTest

/// How often the Live Activity is written: at once when something happens, the pulse only every few seconds.
final class ActivityPacingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_796_800_000)
    private var running: RecordingAttributes.ContentState {
        .init(status: .running, start: t0, contact: .good, pulse: 72)
    }

    func testPulseAloneIsWrittenEveryFiveSeconds() {
        var pacing = ActivityPacing()
        var state = running
        var writes = 0
        for second in 0..<60 {
            state.pulse = 60 + second % 7
            if pacing.take(state, at: t0 + Double(second)) { writes += 1 }
        }
        XCTAssertEqual(writes, 12)
    }

    func testAnEventIsWrittenAtOnce() {
        var pacing = ActivityPacing()
        XCTAssertTrue(pacing.take(running, at: t0))
        var state = running
        for change in [
            { $0.markers = 1 }, { $0.asking = true }, { $0.asking = false }, { $0.contact = .poor },
            { $0.pulse = nil }, { $0.pulse = 71 }, { $0.showsPulse = false },
            { $0.status = .lost; $0.lostSince = Date(timeIntervalSince1970: 1_796_800_001) }, { $0.status = .saved },
        ] as [(inout RecordingAttributes.ContentState) -> Void] {
            change(&state)
            XCTAssertTrue(pacing.take(state, at: t0 + 1), "\(state)")
            XCTAssertFalse(pacing.take(state, at: t0 + 1), "the same again: \(state)")
        }
    }

    /// Unchanged values are written again now and then, or the display would count as out of date.
    func testUnchangedStateIsRefreshedBeforeItGoesStale() {
        var pacing = ActivityPacing()
        XCTAssertTrue(pacing.take(running, at: t0))
        XCTAssertFalse(pacing.take(running, at: t0 + 29))
        XCTAssertTrue(pacing.take(running, at: t0 + 30))
        XCTAssertEqual(ActivityPacing.staleDate(running, at: t0), t0 + 60)
    }

    /// Without the strap iOS suspends the app, so the display stays valid longer; a saved recording never goes stale.
    func testStaleDateFollowsTheState() {
        var state = running
        state.status = .lost
        XCTAssertEqual(ActivityPacing.staleDate(state, at: t0), t0 + 15 * 60)
        state.status = .saved
        XCTAssertNil(ActivityPacing.staleDate(state, at: t0))
    }
}
