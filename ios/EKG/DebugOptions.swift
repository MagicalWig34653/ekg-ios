import EkgCore
import KarooTransfer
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
    var noPermissionPrompt = false
    var activityRefused = false
    var activityEndsAfter: Double?
    /// Stands in for the camera: whatever text is in this file is the QR code in front of it.
    var cameraFile: String?
    var cameraDenied = false
    /// Why nothing comes from the Karoo, one after the other.
    var karooFails: [TransferError] = []
    var strapNotes: [String] = []
    var strapAwayFile: String?
    var warningRefusedOnce = false
    var yearAhead = false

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
        noPermissionPrompt = args.contains("-noPermissionPrompt")
        activityRefused = args.contains("-activityRefused")
        activityEndsAfter = value("-activityEndsAfter").flatMap(Double.init)
        cameraFile = value("-cameraFile")
        cameraDenied = args.contains("-cameraDenied")
        karooFails = value("-karooFails")?.split(separator: ",").compactMap { TransferError(rawValue: String($0)) } ?? []
        // "-strapNotes Polar H10,-,keep": the notes next to the recordings, oldest first ("-" removes one)
        strapNotes = value("-strapNotes")?.components(separatedBy: ",") ?? []
        yearAhead = args.contains("-yearAhead") // the list shows dates as a year from now: with the year
        look = value("-look").map { $0 == "dark" ? .dark : .light }
        // "-strapAwayWhile path": the strap is gone as long as this file exists; the UI test decides when and how long
        strapAwayFile = value("-strapAwayWhile")
        warningRefusedOnce = args.contains("-warningRefusedOnce")
        // "-outage 6-18": the strap is gone during these seconds after the start
        if let parts = value("-outage")?.split(separator: "-").compactMap({ Int64($0) }), parts.count == 2 {
            outages = [KotlinLongRange(start: parts[0] * 1000, endInclusive: parts[1] * 1000)]
        }
        #endif
    }

    /** Nothing arrives from the replayed strap, as when it is out of range. */
    var strapIsAway: Bool { strapAwayFile.map(FileManager.default.fileExists(atPath:)) ?? false }

    /** The simulator has no strap and no failing write: the UI tests put the notes there themselves. */
    func rewriteStrapNotes(in dir: URL) {
        let journals = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasSuffix(".journal") }.sorted()
        for (journal, note) in zip(journals, strapNotes) where note != "keep" {
            let file = dir.appendingPathComponent(journal + ".strap")
            if note == "-" { try? FileManager.default.removeItem(at: file) } else { try? Data(note.utf8).write(to: file) }
        }
    }
}
