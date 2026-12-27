import EkgCore
import SwiftUI

/** The cleaned copy of a stretch of values (`Cleaning` of the core), for looking at it. Never stored or exported. */
struct Cleaned {
    let values: [Int16]
    let beats: [Int] // indices into values
    let disturbed: [Range<Int>]
    let pattern: BeatPattern
    /// Sample index of values[0] on the paper.
    var origin = 0

    /// Nil without a quiet stretch to learn the beat shape from: then there is nothing to clean.
    init?(_ raw: [Int16], known: BeatPattern? = nil, origin: Int = 0) {
        let array = KotlinShortArray(size: Int32(raw.count))
        for (i, value) in raw.enumerated() { array.set(index: Int32(i), value: value) }
        guard let view = Cleaning.shared.view(values: array, rate: Int32(LivePaper.rate), known: known) else { return nil }
        values = (0..<view.values.size).map { view.values.get(index: $0) }
        beats = view.beats.map { Int(truncating: $0) }
        disturbed = view.disturbed.map { Int($0.first)..<Int($0.last) + 1 }
        pattern = view.pattern
        self.origin = origin
    }

    var disturbedSeconds: Double { Double(disturbed.reduce(0) { $0 + $1.count }) / LivePaper.rate }
}

extension PaperContent {
    /// The same piece of paper with the cleaned copy: same height per millivolt as raw, base line at zero.
    func cleaned(_ c: Cleaned) -> PaperContent {
        var paper = self
        paper.values = values.indices.map { i in
            let at = origin + i - c.origin
            return c.values.indices.contains(at) ? c.values[at] : missingValue
        }
        let shown = origin..<origin + values.count
        paper.beats = c.beats.map { $0 + c.origin }.filter(shown.contains)
        paper.disturbed = c.disturbed.map { $0.lowerBound + c.origin..<$0.upperBound + c.origin }.filter { $0.overlaps(shown) }
        paper.scale = scale.aroundZero
        paper.stamp = stamp == nil ? "BEREINIGT" : "BEREINIGT · BEISPIEL"
        return paper
    }
}

/** The switch above the paper. */
struct ViewModeSwitch: View {
    @Binding var cleaned: Bool

    var body: some View {
        Picker("Ansicht", selection: $cleaned) {
            Text("Roh").tag(false)
            Text("Bereinigt").tag(true)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 20)
    }
}
