/** Everything the phone plays goes through here (docs/entscheidungen.md, "Haptik"). */
enum Haptic: String { case heavy, rigid, light, success, warning }

enum HapticEvent: String, CaseIterable {
    case recordingStarted, marker, recordingSaved, strapConnected, strapLost, poorContact, failure, keyPress, deleted
}

protocol HapticPlayer {
    func play(_ haptic: Haptic)
}

struct Haptics {
    let player: HapticPlayer

    func signal(_ event: HapticEvent) {}
}

struct HapticWatch {
    enum Contact { case good, poor, other }

    mutating func startOver() {}

    mutating func observe(up: Bool, realStrap: Bool, contact: Contact, storage: String?, at now: Double) -> [HapticEvent] { [] }
}
