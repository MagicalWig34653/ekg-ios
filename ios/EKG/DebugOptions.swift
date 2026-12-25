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
    var shaken = false
    var cleanSeconds = 0.0
    var look: ColorScheme?
    var hapticLog: String?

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
        shaken = args.contains("-shake") // sample data with a disturbed stretch now and then
        cleanSeconds = value("-cleanSeconds").flatMap(Double.init) ?? 0
        hapticLog = value("-hapticLog")
        look = value("-look").map { $0 == "dark" ? .dark : .light }
        // "-outage 6-18": the strap is gone during these seconds after the start
        if let parts = value("-outage")?.split(separator: "-").compactMap({ Int64($0) }), parts.count == 2 {
            outages = [KotlinLongRange(start: parts[0] * 1000, endInclusive: parts[1] * 1000)]
        }
        #endif
    }
}
