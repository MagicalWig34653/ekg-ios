#if DEBUG
import EkgCore

/**
 * UI tests only: the sample recording with 0.3 s cut out between two beats in every round, so that one beat is early and
 * the app has a place to find. The core test `ReviewSpotsTest` holds the same cut.
 */
final class CutSample: NSObject, SampleSource {
    private let source = MitBihSource()
    private let cut: Range<Int64> = 1450..<1490
    private(set) var position: Int64 = 0

    var sampleRateHz: Int32 { source.sampleRateHz }

    func next(count: Int32) -> KotlinShortArray {
        let out = KotlinShortArray(size: count)
        var filled: Int32 = 0
        while filled < count {
            let dropped = cut.contains(source.position % (60 * Int64(sampleRateHz)))
            let value = source.next(count: 1).get(index: 0)
            guard !dropped else { continue }
            out.set(index: filled, value: value)
            filled += 1
        }
        position += Int64(count)
        return out
    }

    func skip(count: Int32) { _ = next(count: count) }
}
#endif
