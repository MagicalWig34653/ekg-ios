import Foundation

/** Marker value for "signal missing here" (as `JournalContents.MISSING`). */
let missingValue = Int16.min

struct PaperMarker: Equatable {
    let index: Int // sample index on the paper
    let number: Int
}

/**
 * The strip that runs out of the recorder while the app is open. The strap delivers about two packets a second; the
 * paper moves evenly and stays a little behind the newest value for that. Outages move on as empty paper.
 */
struct LivePaper {
    static let rate = 130.0
    /// Distance kept to the newest value: one packet (73) plus the timer's delay.
    private static let lag = 110.0
    private static let keep = 1300
    /// Longer memory for the cleaned view: it needs a quiet stretch to learn the beat shape from.
    private static let keepHistory = 3900
    private(set) var history: [Int16] = []
    var historyOrigin: Int { end - history.count }

    private(set) var values: [Int16] = []
    private(set) var origin = 0 // index of values[0]
    private(set) var markers: [PaperMarker] = []
    private(set) var gaps: [Range<Int>] = []
    private(set) var scale = PaperScale()
    private(set) var silent = false
    private var head = 0.0
    private var headTime = 0.0
    private var dataTime = 0.0
    private var seen: [Int16] = []

    init() {}

    /// Fresh paper; only what the strap sends after [recent] goes on it.
    init(after recent: [Int16]) { seen = recent }

    var end: Int { origin + values.count }
    var isBlank: Bool { values.isEmpty }

    /// Right edge of the visible paper at [time] (seconds), in values.
    func position(at time: Double) -> Double {
        let moved = head + max(0, time - headTime) * Self.rate
        return silent ? moved : min(moved, Double(end))
    }

    /**
     * [recent] are the last values from the strap, at most 10 s. [place] says where a number of new values goes,
     * counted from the start of the paper (`PacketIndexer` of the core, so gaps are the same as in the recording).
     */
    mutating func update(recent: [Int16], time: Double, place: (Int) -> Int) {
        let before = position(at: time)
        let added = Self.added(from: seen, to: recent)
        // connection set up anew, or the app was away for longer than the values reach back
        if recent.count < seen.count || (!seen.isEmpty && added == recent.count) {
            self = LivePaper(after: recent)
            return
        }
        seen = recent
        if added > 0 {
            let first = max(place(added), end)
            if values.isEmpty { origin = first }
            if first > end {
                if !history.isEmpty { history += Array(repeating: missingValue, count: min(first - end, Self.keepHistory)) }
                gaps.append(end..<first)
                values += Array(repeating: missingValue, count: min(first - end, Self.keep))
                origin = first - values.count
            }
            values += recent.suffix(added)
            history += recent.suffix(added)
            if history.count > Self.keepHistory { history.removeFirst(history.count - Self.keepHistory) }
            if values.count > Self.keep {
                origin += values.count - Self.keep
                values.removeFirst(values.count - Self.keep)
            }
            markers.removeAll { $0.index < origin }
            gaps.removeAll { $0.upperBound < origin }
            scale = PaperScale(values: values, previous: scale)
            dataTime = time
        }
        guard !values.isEmpty else { return }
        silent = time - dataTime > 1.2
        let ahead = Double(end) - before
        if silent { head = before }
        else if head == 0 || ahead > 4 * Self.lag { head = Double(end) - Self.lag }
        else { head = min(before + (ahead - Self.lag) * 0.01, Double(end)) }
        headTime = time
    }

    /// Markers sit where the recording has them: behind the newest value.
    mutating func mark(_ number: Int) { markers.append(PaperMarker(index: end, number: number)) }

    /// How many values are new. The core only hands out the last 10 s, not how many came in.
    static func added(from old: [Int16], to new: [Int16]) -> Int {
        for count in max(0, new.count - old.count)..<max(new.count, 1) {
            let same = new.count - count
            if same < min(8, old.count, new.count - 1) { break } // a few equal values are chance
            if old.suffix(same).elementsEqual(new.prefix(same)) { return count }
        }
        return new.count
    }
}

/** Height of the trace: 1 mV like in the design unless the signal needs more room. The grid follows, so it stays true. */
struct PaperScale: Equatable {
    /// Microvolts at the base line, in whole small squares so that the grid does not jump.
    private(set) var baseline = 0
    /// Share of the design's height for 1 mV.
    private(set) var zoom = 1.0
    /// The larger waves point down (strap worn upside down): base line near the top.
    private(set) var inverted = false

    private static let steps = [1, 0.75, 0.5, 0.35, 0.25, 0.15, 0.1, 0.05, 0.02]
    /// Room above the base line at zoom 1 in µV, a little less than the paper has.
    private static let room = 1450.0

    init() {}

    /// Same height per millivolt, base line at zero: for the cleaned copy, which has no drift.
    var aroundZero: PaperScale {
        var scale = self
        scale.baseline = 0
        return scale
    }

    init(values: [Int16], previous: PaperScale? = nil) {
        let real = values.filter { $0 != missingValue }.sorted()
        guard let low = real.first, let high = real.last else { return }
        baseline = Int((Double(real[real.count / 2]) / 100).rounded()) * 100
        let up = Double(Int(high) - baseline), down = Double(baseline - Int(low))
        inverted = down > up * 1.2 && down > 400
        // the paper has 0.72 of its height on one side of the base line and 0.28 on the other
        let need = max(inverted ? down : up, (inverted ? up : down) * 0.72 / 0.28)
        func fit(_ need: Double) -> Double { Self.steps.first { need * $0 <= Self.room } ?? Self.steps.last! }
        zoom = fit(need)
        if let previous, previous.zoom < zoom { zoom = max(previous.zoom, fit(need * 1.25)) } // no flicker at the limit
    }
}
