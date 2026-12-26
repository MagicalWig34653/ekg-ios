import AppIntents

/// What the keys of the Live Activity ask for. The intents run in the app's process, which sets the handler at start.
@MainActor
enum RecordingRemote {
    enum Command { case marker, stop }
    static var handler: ((Command) async -> Void)?
}

struct MarkerIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Marker setzen"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await RecordingRemote.handler?(.marker)
        return .result()
    }
}

/// The first one only asks, like the key in the app; the second one within 5 s stops.
struct StopIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Aufzeichnung stoppen"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult {
        await RecordingRemote.handler?(.stop)
        return .result()
    }
}
