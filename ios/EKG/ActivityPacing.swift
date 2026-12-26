import Foundation

/// How often the Live Activity is written. Something happening is written at once; a pulse that merely changes only every
/// few seconds, and unchanged values just often enough that the display does not count as out of date.
struct ActivityPacing {
    typealias State = RecordingAttributes.ContentState

    static let pulseEvery: TimeInterval = 5
    static let refreshEvery: TimeInterval = 30

    private var written: State?
    private var at = Date.distantPast

    mutating func take(_ next: State, at now: Date) -> Bool {
        if let written {
            var samePulse = next
            samePulse.pulse = written.pulse
            let onlyPulse = next.pulse != nil && written.pulse != nil && samePulse == written
            let wait = next == written ? Self.refreshEvery : onlyPulse ? Self.pulseEvery : 0
            if now.timeIntervalSince(at) < wait { return false }
        }
        written = next
        at = now
        return true
    }

    /// From then on the display says that it is out of date: the app has been killed or suspended for too long. Without the
    /// strap iOS suspends the app although the recording goes on, so it gets longer then.
    static func staleDate(_ state: State, at now: Date) -> Date? {
        switch state.status {
        case .running: now + 60
        case .lost: now + 15 * 60
        case .saved: nil
        }
    }
}
