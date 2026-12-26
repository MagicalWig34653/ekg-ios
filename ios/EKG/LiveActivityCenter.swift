import ActivityKit
import UIKit
import UserNotifications

/// The Live Activity and the warning about a lost strap. Both only show the recording: whatever fails or ends here, the
/// recording goes on.
@MainActor
final class LiveActivityCenter {
    typealias State = RecordingAttributes.ContentState

    private var activity: Activity<RecordingAttributes>?
    private var pacing = ActivityPacing()
    /// One request per recording and per return to the app; iOS may refuse, or end the display after 8 hours.
    private var requested = false
    private var writing: Task<Void, Never>?
    private let refused: Bool
    private let endsAfter: Double?
    /// When the strap was lost, nil while it is there: a warning iOS refused is only tried again for this loss.
    private var lostAt: Date?
    /// UI test: act as if iOS refused the next warning.
    private var refuseWarning: Bool

    private static let lostStrap = "strapLost"

    init(refused: Bool = false, endsAfter: Double? = nil, refuseWarning: Bool = false) {
        self.refuseWarning = refuseWarning
        self.refused = refused
        self.endsAfter = endsAfter
        dismissAll() // a new process has no recording: whatever is still shown is left over from one that was killed
        strapBack()
    }

    /// The current state of the recording, nil without one.
    func show(_ state: State?, example: Bool) {
        guard let state, state.status != .saved else {
            requested = false
            return end(state)
        }
        guard let activity else { return request(state, example: example) }
        if pacing.take(state, at: Date()) { write { await activity.update(Self.content(state)) } }
    }

    /// Back in the app: if iOS refused before (switched off, say), ask again.
    func retry() {
        if activity == nil { requested = false }
    }

    /// Waits until the last change is on the screen; an intent must not return before that.
    func written() async { await writing?.value }

    private func request(_ state: State, example: Bool) {
        guard !requested else { return }
        requested = true
        dismissAll() // "Gespeichert" stays for a quarter of an hour, but never over what records now
        pacing = ActivityPacing()
        _ = pacing.take(state, at: Date())
        guard !refused else { return }
        activity = try? Activity.request(attributes: RecordingAttributes(example: example), content: Self.content(state))
        if let endsAfter, let activity {
            Task {
                try? await Task.sleep(for: .seconds(endsAfter))
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func dismissAll() {
        for old in Activity<RecordingAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Stopped: "Gespeichert" stays a moment in the island and a quarter of an hour on the lock screen.
    private func end(_ saved: State?) {
        guard let activity else { return }
        self.activity = nil
        guard let saved else { return write { await activity.end(nil, dismissalPolicy: .immediate) } }
        let awake = UIApplication.shared.beginBackgroundTask(withName: "saved")
        write { await activity.update(Self.content(saved)) }
        Task {
            try? await Task.sleep(for: .seconds(4))
            await activity.end(Self.content(saved), dismissalPolicy: .after(Date() + 15 * 60))
            UIApplication.shared.endBackgroundTask(awake)
        }
    }

    private func write(_ change: @escaping @Sendable () async -> Void) {
        writing = Task { [previous = writing] in
            await previous?.value
            await change()
        }
    }

    private static func content(_ state: State) -> ActivityContent<State> {
        ActivityContent(state: state, staleDate: ActivityPacing.staleDate(state, at: Date()))
    }

    // MARK: Lost strap

    /// Asked at the first recording; without the permission everything else works all the same.
    static func askToNotify() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Once, when the strap stays away for 30 s. Handed to iOS right away: it arrives even if the app is suspended.
    func strapLost(secondsAgo: Double) {
        let lostAt = Date() - secondsAgo
        self.lostAt = lostAt
        warn(lostAt, attemptsLeft: 5)
    }

    /// iOS can refuse the request although the permission has just been given ("Source is not authorized", seen on the
    /// simulator), so a refused one is tried again while the same loss lasts.
    private func warn(_ lostAt: Date, attemptsLeft: Int) {
        let content = UNMutableNotificationContent()
        content.title = "Gurt verloren"
        content.body = "Seit 30 s kein Signal vom Brustgurt. Die Aufzeichnung läuft weiter, diese Zeit fehlt im EKG."
        content.sound = .default // vibrates
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, 30 + lostAt.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: Self.lostStrap, content: content, trigger: trigger)
        let awake = UIApplication.shared.beginBackgroundTask(withName: "warning")
        Task {
            do {
                if refuseWarning {
                    refuseWarning = false
                    throw UNError(.notificationsNotAllowed)
                }
                try await UNUserNotificationCenter.current().add(request)
                if self.lostAt != lostAt { removeWarning() } // the strap came back meanwhile
            } catch {
                NSLog("notification about the lost strap refused: %@", String(describing: error))
                try? await Task.sleep(for: .seconds(3))
                if self.lostAt == lostAt, attemptsLeft > 1 { warn(lostAt, attemptsLeft: attemptsLeft - 1) }
            }
            UIApplication.shared.endBackgroundTask(awake)
        }
    }

    func strapBack() {
        lostAt = nil
        removeWarning()
    }

    private func removeWarning() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.lostStrap])
        center.removeDeliveredNotifications(withIdentifiers: [Self.lostStrap])
    }
}
