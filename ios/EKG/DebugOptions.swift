import EkgCore
import UIKit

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
        // "-outage 6-18": the strap is gone during these seconds after the start
        if let parts = value("-outage")?.split(separator: "-").compactMap({ Int64($0) }), parts.count == 2 {
            outages = [KotlinLongRange(start: parts[0] * 1000, endInclusive: parts[1] * 1000)]
        }
        #endif
    }
}

#if DEBUG
/**
 * Light/dark for the UI test screenshots: `XCUIDevice.appearance` has no effect in the iOS 27 simulator, so the
 * app switches itself on a signal from the test.
 */
enum DebugAppearance {
    static func listen() {
        for name in ["de.linolaske.ekg.hell", "de.linolaske.ekg.dunkel"] {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, name, _, _ in
                let dark = (name?.rawValue as String?)?.hasSuffix("dunkel") == true
                DispatchQueue.main.async {
                    for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                        for window in scene.windows { window.overrideUserInterfaceStyle = dark ? .dark : .light }
                    }
                }
            }, name as CFString, nil, .deliverImmediately)
        }
    }
}
#endif
