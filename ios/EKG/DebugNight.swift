#if DEBUG
import EkgCore
import Foundation

/**
 * Debug build only, for the long run: one recording of a whole night, made by the real core from the replayed strap in
 * virtual time. The strap is away five times, the last time for good; two markers; one stretch with bad contact.
 */
enum DebugNight {
    /** The finished files are moved into `dir`: a half written night must not show up in the list. */
    /// `stalls`: that many 2 s interruptions on top, one every 90 s from the start.
    static func write(into dir: URL, hours: Int, stalls: Int = 0) {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("night", isDirectory: true)
        try? fm.removeItem(at: work)
        try? fm.createDirectory(at: work, withIntermediateDirectories: true)
        var now = Int64(Date().timeIntervalSince1970 * 1000) - Int64(hours) * 3_600_000 - 60_000
        let short = (0..<stalls).map { (($0 + 1) * 90, ($0 + 1) * 90 + 2) }
        let outages = short + [(4_320, 4_360), (11_100, 11_460), (20_400, 21_900), (27_000, 27_008), (33_600, 100_000)]
        let replay = ReplayH10(source: NightSignal(),
                               outagesMs: outages.map { KotlinLongRange(start: Int64($0.0) * 1000, endInclusive: Int64($0.1) * 1000) })
        let engine = EkgEngine(
            dir: PlatformFile(path: work.path),
            clock: { KotlinLong(value: now) },
            settings: { Settings(startMode: .manual, stopOnManualPause: false) },
            adapter: { replay.strap },
            freeBytes: { KotlinLong(value: Int64.max) },
            strapName: { "Beispieldaten" },
            sampleRateHz: 130
        )
        replay.mark(nowMs: now)
        do { try engine.startManual() } catch { return }
        let end = now + Int64(hours) * 3_600_000
        var markers = [Int64(2 * 3600), Int64(7 * 3600)].map { end - Int64(hours) * 3_600_000 + $0 * 1000 }
        while now < end {
            now = min(end, now + 560)
            replay.pump(nowMs: now)
            engine.tick()
            if let next = markers.first, now >= next {
                _ = engine.marker(source: .fieldTap)
                markers.removeFirst()
            }
        }
        _ = engine.stopTap()
        _ = engine.stopTap()
        engine.finish()
        for file in (try? fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.moveItem(at: file, to: dir.appendingPathComponent(file.lastPathComponent))
        }
    }
}

/** Invented signal whose rate changes through the night; a quarter of an hour of it is mostly noise. */
private final class NightSignal: SampleSource {
    /// From which second on: beats per minute and noise in µV.
    private static let phases: [(Int64, Int32, Double)] = [
        (0, 68, 15), (1_800, 60, 15), (5_400, 52, 15), (9_000, 56, 15), (12_600, 50, 15), (16_200, 62, 15),
        (18_000, 54, 15), (23_400, 66, 15), (24_300, 55, 15), (28_800, 58, 15), (32_400, 64, 15),
        (15_000, 56, 450), (15_900, 50, 15),
    ].sorted { $0.0 < $1.0 }

    private let sources = NightSignal.phases.enumerated().map { n, p in
        EcgSimulator(seed: Int64(n + 1), sampleRateHz: 130, bpm: p.1, noiseUv: p.2, bpmVariation: 0.05, shaken: false)
    }
    private(set) var position: Int64 = 0
    let sampleRateHz: Int32 = 130

    private var current: EcgSimulator {
        sources[NightSignal.phases.lastIndex { $0.0 * 130 <= position } ?? 0]
    }

    func next(count: Int32) -> KotlinShortArray {
        let values = current.next(count: count)
        position += Int64(count)
        return values
    }

    func skip(count: Int32) { position += Int64(count) }
}
#endif
