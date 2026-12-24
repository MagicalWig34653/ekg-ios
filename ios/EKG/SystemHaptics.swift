import UIKit

/**
 * The phone's own feedback generators: they follow the system setting "System Haptics" (Settings › Sounds & Haptics)
 * and stay silent in the background.
 */
struct SystemHaptics: HapticPlayer {
    func play(_ haptic: Haptic) {
        MainActor.assumeIsolated {
            switch haptic {
            case .heavy: UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
            case .rigid: UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
            case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }
}

extension Haptics {
    @MainActor static var app = Haptics(player: SystemHaptics())

    /** Debug build only (launch argument -hapticLog): one line per event into the file, for the UI tests. */
    @MainActor static func record(into path: String) {
        FileManager.default.createFile(atPath: path, contents: nil)
        app.log = { event in
            guard let file = FileHandle(forWritingAtPath: path) else { return }
            file.seekToEndOfFile()
            file.write(Data("\(event.rawValue)\n".utf8))
            try? file.close()
        }
    }
}
