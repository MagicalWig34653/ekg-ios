#if DEBUG
import EkgCore
import Foundation
import QuartzCore

/** Debug build only, for the long-list UI test: invented recordings and a log of how long the main thread was blocked. */
enum DebugMeasure {
    /// Writes `count` closed recordings of two hours each from the simulator's sample data.
    static func seed(_ count: Int, into dir: URL) {
        guard count > 0 else { return }
        let start = Int64(Date().timeIntervalSince1970 * 1000)
        func startOf(_ n: Int) -> Int64 { start - Int64(n + 1) * 86_400_000 }
        func file(_ n: Int) -> URL { dir.appendingPathComponent(String(format: "seed-%02d.journal", n)) }

        let writer = JournalWriter.companion.create(file: PlatformFile(path: file(0).path), sampleRateHz: 130, startEpochMs: startOf(0))
        let signal = EcgSimulator(seed: 1, sampleRateHz: 130, bpm: 72, noiseUv: 15, bpmVariation: 0.04)
        for second in 0..<7200 {
            writer.appendSamples(firstIndex: Int64(second * 130), values: signal.next(count: 130))
        }
        writer.appendMarker(sampleIndex: 300 * 130, source: .fieldTap)
        writer.close(reason: .normal)

        // the others are copies with their own start time, so only the header differs
        guard var bytes = try? Data(contentsOf: file(0)) else { return }
        for n in 1..<count {
            let header = JournalFormat.shared.header(rate: 130, startMs: startOf(n))
            for i in 0..<header.size { bytes[Int(i)] = UInt8(bitPattern: header.get(index: i)) }
            try? bytes.write(to: file(n))
        }
    }

    private static var timer: Timer?

    /// Appends `launch <ms>` once and `stall <ms>` whenever the main thread did not get to its timer for over 100 ms.
    static func watchMainThread(into path: String, launchMs: Int) {
        FileManager.default.createFile(atPath: path, contents: Data("launch \(launchMs)\n".utf8))
        guard let log = FileHandle(forWritingAtPath: path) else { return }
        log.seekToEndOfFile()
        var last = CACurrentMediaTime()
        let t = Timer(timeInterval: 0.05, repeats: true) { _ in
            let now = CACurrentMediaTime()
            let blocked = Int((now - last - 0.05) * 1000)
            last = now
            if blocked > 100 { log.write(Data("stall \(blocked)\n".utf8)) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
#endif
