/**
 * Everything the phone plays goes through here (docs/entscheidungen.md, "Haptik"): the event is named where it happens,
 * which haptic it gets is decided only in this file. Nothing here follows the heartbeat. Pure logic, so that the tests
 * can count instead of vibrating; the phone itself is in SystemHaptics.swift.
 */
enum Haptic: String { case heavy, rigid, light, success, warning }

enum HapticEvent: String, CaseIterable {
    case recordingStarted, marker, recordingSaved, strapConnected, strapLost, poorContact, failure, keyPress, deleted

    var haptic: Haptic {
        switch self {
        case .recordingStarted: return .heavy
        case .marker: return .rigid
        case .recordingSaved: return .success
        case .strapConnected, .keyPress: return .light
        case .strapLost, .poorContact, .failure, .deleted: return .warning
        }
    }
}

protocol HapticPlayer {
    func play(_ haptic: Haptic)
}

struct Haptics {
    let player: HapticPlayer
    /// Debug build only: the UI tests read which events happened.
    var log: ((HapticEvent) -> Void)?

    func signal(_ event: HapticEvent) {
        log?(event)
        player.play(event.haptic)
    }
}

/** Turns the state the app sees five times a second into events: one per change, silence while nothing changes. */
struct HapticWatch {
    enum Contact { case good, poor, other }

    private enum Strap { case unknown, up, down }
    private var strap = Strap.unknown
    private var downSince: Double?
    private var warnedContact = false
    private var storage: String?

    /// Another strap, or the app let go of it on purpose: what comes next is a first connection, not a loss.
    mutating func startOver() {
        strap = .unknown
        downSince = nil
        warnedContact = false
    }

    /// A failed write has been signalled already: the warning that goes with it is not a second event.
    mutating func failureShown() { storage = "failing" }

    /**
     * `up`: the strap is linked and delivers. `realStrap`: false for sample data, which only report a strap after they
     * have shown an outage. `storage`: kind of the storage warning on screen, nil without one. `now` in seconds.
     */
    mutating func observe(up: Bool, realStrap: Bool, contact: Contact, storage: String?, at now: Double) -> [HapticEvent] {
        var events: [HapticEvent] = []
        if up {
            if strap == .down || (strap == .unknown && realStrap) { events.append(.strapConnected) }
            strap = .up
            downSince = nil
        } else if strap == .up {
            // a second long: the core builds a new link when a recording is closed, that is no loss
            let since = downSince ?? now
            downSince = since
            if now - since >= 1 {
                strap = .down
                events.append(.strapLost)
            }
        }
        switch contact {
        case .poor:
            if !warnedContact { events.append(.poorContact) }
            warnedContact = true
        case .good: warnedContact = false
        case .other: break // checking again or no signal: not yet good again
        }
        if storage != self.storage, storage != nil { events.append(.failure) }
        self.storage = storage
        return events
    }
}
