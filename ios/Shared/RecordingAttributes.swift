import ActivityKit
import Foundation

/// What the lock screen and the Dynamic Island show of a recording. Compiled into the app and the widget extension.
struct RecordingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Status: String, Codable { case running, lost, saved }
        enum Contact: String, Codable { case good, poor, checking }

        var status: Status
        /// The recording time counts from here; iOS draws it, the app does not have to run for it.
        var start: Date
        var lostSince: Date?
        /// Length of the saved recording, "0:42:17".
        var saved = ""
        var contact: Contact?
        /// From the strap, as sent; nil while there is none. Never rated.
        var pulse: Int?
        var showsPulse = true
        var markers = 0
        /// Stop was tapped once; only a second tap within 5 s stops.
        var asking = false
    }

    /// Replayed sample data, labelled as such.
    var example: Bool
}
