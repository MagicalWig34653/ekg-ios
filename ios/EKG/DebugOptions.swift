import EkgCore
import SwiftUI

/**
 * Debug build only: launch arguments the UI tests use to produce states the simulator cannot
 * (radio outages, Bluetooth states, failed export). Always empty in the release build.
 */
struct DebugOptions {
    var reset = false
    var outages: [KotlinLongRange] = []
    var bluetooth: String?
    var exportFails = false
    var exportSeconds = 0.0
    var noiseUv: Double?
    var freeBytes: Int64?
    var brokenFile = false
    var look: ColorScheme?
    var hapticLog: String?
    var seed = 0
    var stallLog: String?
    var readSeconds = 0.0

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        }
        reset = args.contains("-reset")
        exportFails = args.contains("-exportFails")
        exportSeconds = value("-exportSeconds").flatMap(Double.init) ?? 0
        bluetooth = value("-bt")
        noiseUv = value("-noise").flatMap(Double.init) // bad contact
        freeBytes = value("-freeMB").flatMap(Int64.init).map { $0 * 1_000_000 }
        brokenFile = args.contains("-brokenFile")
        hapticLog = value("-hapticLog")
        seed = value("-seed").flatMap(Int.init) ?? 0 // that many two-hour recordings
        stallLog = value("-stallLog")
        readSeconds = value("-readSeconds").flatMap(Double.init) ?? 0 // hold the loading states long enough to see them
        look = value("-look").map { $0 == "dark" ? .dark : .light }
        // "-outage 6-18": the strap is gone during these seconds after the start
        if let parts = value("-outage")?.split(separator: "-").compactMap({ Int64($0) }), parts.count == 2 {
            outages = [KotlinLongRange(start: parts[0] * 1000, endInclusive: parts[1] * 1000)]
        }
        #endif
    }
}
