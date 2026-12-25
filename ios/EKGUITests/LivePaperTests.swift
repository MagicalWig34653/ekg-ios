import XCTest

/** The running paper without the app (EKG/LivePaper.swift is compiled into the test bundle). */
final class LivePaperTests: XCTestCase {
    /// A strap that delivers 73 values every 0.56 s, seen through the core's window of the last 1300 values.
    private struct Strap {
        var sent: [Int16] = []
        var recent: [Int16] { Array(sent.suffix(1300)) }
        mutating func packet() { for _ in 0..<73 { sent.append(Int16(sent.count * sent.count * 31 % 30011)) } } // never repeats within a test
    }

    func testCountsNewValues() {
        XCTAssertEqual(LivePaper.added(from: [], to: []), 0)
        XCTAssertEqual(LivePaper.added(from: [], to: [1, 2]), 2)
        XCTAssertEqual(LivePaper.added(from: [1, 2], to: [1, 2]), 0)
        XCTAssertEqual(LivePaper.added(from: [1, 2], to: [1, 2, 3]), 1)
        XCTAssertEqual(LivePaper.added(from: [1, 2, 3], to: [2, 3, 4]), 1)
        XCTAssertEqual(LivePaper.added(from: [1, 2, 3], to: [7, 8, 9]), 3)
        XCTAssertEqual(LivePaper.added(from: [1, 2, 3], to: []), 0)
    }

    func testMovesEvenlyAndNeverPastTheSignal() {
        var strap = Strap(), paper = LivePaper(), last = 0.0
        run(&strap, &paper, seconds: 0..<20) { time, paper in
            let now = paper.position(at: time)
            XCTAssertLessThanOrEqual(now, Double(paper.end))
            if time > 3 { XCTAssertEqual(now - last, 26, accuracy: 2, "the paper jerks at \(time)") }
            last = now
        }
        XCTAssertTrue(paper.gaps.isEmpty)
        XCTAssertLessThanOrEqual(paper.values.count, 1300)
        XCTAssertEqual(paper.values, strap.recent, "every value once and in order")
    }

    func testOutageBecomesAGapOfItsRealLength() {
        var strap = Strap(), paper = LivePaper()
        run(&strap, &paper, seconds: 0..<5) { _, _ in }
        let stopped = paper.end
        paper.mark(1)
        run(&strap, &paper, seconds: 5..<17, outage: true) { time, paper in
            if time > 7 { XCTAssertTrue(paper.silent); XCTAssertGreaterThan(paper.position(at: time), Double(stopped)) }
        }
        run(&strap, &paper, seconds: 17..<20) { _, _ in }
        XCTAssertFalse(paper.silent)
        XCTAssertEqual(paper.gaps.count, 1)
        XCTAssertEqual(paper.gaps[0].lowerBound, stopped)
        XCTAssertEqual(Double(paper.gaps[0].count) / 130, 12, accuracy: 0.8)
        XCTAssertTrue(paper.markers.isEmpty || paper.markers[0].index == stopped)
    }

    func testKeepsThirtySecondsForTheCleanedView() {
        var strap = Strap(), paper = LivePaper()
        run(&strap, &paper, seconds: 0..<45) { _, _ in }
        XCTAssertEqual(paper.history.count, 3900)
        XCTAssertEqual(paper.historyOrigin + paper.history.count, paper.end)
        XCTAssertEqual(Array(paper.history.suffix(paper.values.count)), paper.values)
    }

    func testStartsOverAfterALongAbsence() {
        var strap = Strap(), paper = LivePaper()
        run(&strap, &paper, seconds: 0..<5) { _, _ in }
        for _ in 0..<40 { strap.packet() }
        paper.update(recent: strap.recent, time: 60) { _ in 0 }
        XCTAssertTrue(paper.isBlank)
        XCTAssertTrue(paper.gaps.isEmpty)
    }

    func testScaleFollowsLargeAndInvertedSignals() {
        let normal: [Int16] = [0, 0, 0, 0, 1100, -200]
        XCTAssertEqual(PaperScale(values: normal).zoom, 1)
        XCTAssertEqual(PaperScale(values: normal.map { $0 + 340 }).baseline, 300, "whole small squares")
        XCTAssertLessThan(PaperScale(values: normal.map { $0 * 3 }).zoom, 0.5)
        XCTAssertTrue(PaperScale(values: normal.map { -$0 }).inverted)
        XCTAssertEqual(PaperScale(values: normal.map { -$0 }).zoom, 1)
        XCTAssertEqual(PaperScale(values: [missingValue]).zoom, 1)
    }

    /// Ticks every 0.2 s like the app.
    private func run(_ strap: inout Strap, _ paper: inout LivePaper, seconds: Range<Int>, outage: Bool = false,
                     check: (Double, LivePaper) -> Void) {
        for tick in (seconds.lowerBound * 5)..<(seconds.upperBound * 5) {
            let time = Double(tick) / 5
            if !outage, Int(time / 0.5615) > Int((time - 0.2) / 0.5615) { strap.packet() }
            let end = paper.end
            paper.update(recent: strap.recent, time: time) { count in // the rule of the core's PacketIndexer
                let byClock = max(0, Int(time * 130) - count)
                return end == 0 || byClock - end > 130 ? byClock : end
            }
            check(time, paper)
        }
    }
}
