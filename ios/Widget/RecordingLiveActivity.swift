import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct EKGWidgets: WidgetBundle {
    var body: some Widget { RecordingLiveActivity() }
}

/// Lock screen and Dynamic Island of a recording: time, pulse, contact, marker and stop. No curve, no rating.
struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingAttributes.self) { context in
            let shown = Shown(context)
            Card(shown: shown, header: true)
                .padding(EdgeInsets(top: 13, leading: 14, bottom: 15, trailing: 14))
                .background(LinearGradient(colors: [Ink.displayTop, Ink.displayBottom], startPoint: .top, endPoint: .bottom))
                .activityBackgroundTint(Ink.displayBottom)
                .activitySystemActionForegroundColor(Ink.text)
                .widgetURL(Ink.recordings)
        } dynamicIsland: { context in
            let shown = Shown(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { StatusLabel(shown: shown, mark: false).padding(.leading, 4) }
                DynamicIslandExpandedRegion(.trailing) { StatusNote(shown: shown).padding(.trailing, 4) }
                DynamicIslandExpandedRegion(.bottom) { Card(shown: shown, header: false).padding(.horizontal, 4) }
            } compactLeading: {
                HStack(spacing: 6) {
                    Dot(shown: shown)
                    switch shown.kind {
                    case .saved: Text("Fertig").foregroundStyle(Ink.green)
                    case .lost: Text("Gurt").foregroundStyle(Ink.red)
                    case .stale: Text("?").foregroundStyle(Ink.amber)
                    case .running:
                        if shown.state.showsPulse {
                            Text(shown.pulse).font(Ink.dots(18)).accessibilityLabel(shown.pulseLabel)
                        }
                    }
                }
                .font(.system(size: 14, weight: .semibold))
            } compactTrailing: {
                RunningTime(shown: shown, size: 18, hoursFromStart: false)
                    .frame(maxWidth: 66, alignment: .trailing)
            } minimal: {
                if shown.kind == .running, shown.state.showsPulse, shown.state.pulse != nil {
                    Text(shown.pulse).font(Ink.dots(15)).foregroundStyle(Ink.orange).accessibilityLabel(shown.pulseLabel)
                } else {
                    MinimalMark(shown: shown)
                }
            }
            .widgetURL(Ink.recordings)
            .keylineTint(Ink.orange)
        }
    }
}

/// The state as it may be shown: out of date means the app has not written for too long, so nothing may look running.
private struct Shown {
    enum Kind { case running, lost, saved, stale }
    let state: RecordingAttributes.ContentState
    let example: Bool
    let kind: Kind

    init(_ context: ActivityViewContext<RecordingAttributes>) {
        state = context.state
        example = context.attributes.example
        switch context.state.status {
        case .saved: kind = .saved
        case .running: kind = context.isStale ? .stale : .running
        case .lost: kind = context.isStale ? .stale : .lost
        }
    }

    var pulse: String { kind == .running ? state.pulse.map(String.init) ?? "--" : "--" }
    var pulseLabel: String { pulse == "--" ? "Puls unbekannt" : "Puls \(pulse)" }
}

private enum Ink {
    static let displayTop = color(0x17181A), displayBottom = color(0x0A0B0C)
    static let text = color(0xF3F3F1), muted = color(0xB3B4B8)
    static let green = color(0x33B06C), red = color(0xFF5B62), amber = color(0xFFBD5A), orange = color(0xFF6A1A)
    static let keyTop = color(0x3F4044), keyBottom = color(0x2C2D30)
    static let askTop = color(0xFF8C40), askBottom = color(0xEA530A), onAsk = color(0x2B0F00), askEdge = color(0x9A3603)
    static let recordings = URL(string: "ekg://recordings")!

    static func dots(_ size: CGFloat) -> Font { .custom("Doto-Black", fixedSize: size) }

    private static func color(_ rgb: UInt32) -> Color {
        Color(red: Double(rgb >> 16 & 0xFF) / 255, green: Double(rgb >> 8 & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }
}

private struct Card: View {
    let shown: Shown
    /// The expanded island has its status line in the corners next to the camera.
    let header: Bool

    var body: some View {
        VStack(spacing: 0) {
            if header {
                HStack(spacing: 10) {
                    StatusLabel(shown: shown, mark: true)
                    Spacer(minLength: 0)
                    StatusNote(shown: shown)
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                RunningTime(shown: shown, size: 40, hoursFromStart: true)
                Spacer(minLength: 0)
                trailing
            }
            .frame(height: 46)
            .padding(.top, header ? 6 : 0)
            Keys(shown: shown).padding(.top, 8)
        }
        .foregroundStyle(Ink.text)
        // iOS cuts the display off at 160 points
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    @ViewBuilder private var trailing: some View {
        if shown.kind == .saved {
            Text("\(shown.state.markers) Marker").font(.footnote).foregroundStyle(Ink.muted)
        } else if shown.state.showsPulse {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("Puls").font(.footnote).foregroundStyle(Ink.muted)
                Text(shown.pulse).font(Ink.dots(40))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(shown.pulseLabel)
        }
    }
}

private struct StatusLabel: View {
    let shown: Shown
    let mark: Bool

    var body: some View {
        HStack(spacing: 8) {
            if mark {
                Image("Mark").resizable().frame(width: 22, height: 22).clipShape(RoundedRectangle(cornerRadius: 5))
                    .accessibilityHidden(true)
            } else {
                Dot(shown: shown)
            }
            Group {
                if mark {
                    Text(title)
                } else {
                    // the island's corner next to the camera is narrow: a shorter word there, never a cut one
                    ViewThatFits(in: .horizontal) {
                        Text(title)
                        Text(short).accessibilityLabel(title)
                    }
                }
            }
            .foregroundStyle(tint)
            if shown.example && (mark || shown.kind != .lost) { Text("Beispiel").font(.caption).foregroundStyle(Ink.muted) }
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch shown.kind {
        case .running: "Aufzeichnung läuft"
        case .lost: "Gurt verloren"
        case .saved: "Gespeichert"
        case .stale: "Stand unbekannt"
        }
    }

    private var short: String {
        switch shown.kind {
        case .running: "Läuft"
        case .stale: "Unbekannt"
        case .lost, .saved: title
        }
    }

    private var tint: Color {
        switch shown.kind {
        case .running: Ink.text
        case .lost: Ink.red
        case .saved: Ink.green
        case .stale: Ink.amber
        }
    }
}

private struct StatusNote: View {
    let shown: Shown

    var body: some View {
        Group {
            switch shown.kind {
            case .running:
                switch shown.state.contact {
                case .good: Text("Kontakt gut").foregroundStyle(Ink.muted)
                case .poor: Text("▲ Kontakt schlecht").foregroundStyle(Ink.amber)
                case .checking: Text("Kontakt wird geprüft").foregroundStyle(Ink.muted)
                case nil: EmptyView()
                }
            case .lost:
                if let since = shown.state.lostSince {
                    HStack(spacing: 4) {
                        Text("seit")
                        Text(timerInterval: since...Date.distantFuture, countsDown: false)
                            .monospacedDigit().frame(maxWidth: 44, alignment: .trailing)
                    }
                    .foregroundStyle(Ink.amber)
                }
            case .saved, .stale: EmptyView()
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// Counted by iOS itself, so it needs no updates.
private struct RunningTime: View {
    let shown: Shown
    let size: CGFloat
    /// Island: hours only once there are some.
    let hoursFromStart: Bool

    var body: some View {
        Group {
            switch shown.kind {
            case .running, .lost:
                // a name of our own only sticks to a container, not to the counting text itself
                HStack(spacing: 0) {
                    Text(timerInterval: shown.state.start...Date.distantFuture, countsDown: false,
                         showsHours: hoursFromStart || Date().timeIntervalSince(shown.state.start) >= 3600)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Aufzeichnungszeit"))
                .accessibilityValue(Text(shown.state.start, style: .timer))
            case .saved: Text(shown.state.saved)
            case .stale: Text("--:--").accessibilityLabel("Zeit unbekannt")
            }
        }
        .font(Ink.dots(size))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

private struct Dot: View {
    let shown: Shown

    var body: some View {
        Circle().fill(color).frame(width: 10, height: 10).accessibilityLabel(label)
    }

    private var color: Color {
        switch shown.kind {
        case .running: Ink.orange
        case .lost: Ink.red
        case .saved: Ink.green
        case .stale: Ink.amber
        }
    }

    private var label: String {
        switch shown.kind {
        case .running: "Aufzeichnung läuft"
        case .lost: "Gurt verloren"
        case .saved: "Gespeichert"
        case .stale: "Stand unbekannt"
        }
    }
}

/// The smallest form has no room for a word: each state that needs a look has its own sign, not only its own colour.
private struct MinimalMark: View {
    let shown: Shown

    var body: some View {
        Group {
            switch shown.kind {
            case .running: Dot(shown: shown)
            case .lost: Image(systemName: "exclamationmark").foregroundStyle(Ink.red).accessibilityLabel("Gurt verloren")
            case .saved: Image(systemName: "checkmark").foregroundStyle(Ink.green).accessibilityLabel("Gespeichert")
            case .stale: Image(systemName: "questionmark").foregroundStyle(Ink.amber).accessibilityLabel("Stand unbekannt")
            }
        }
        .font(.system(size: 14, weight: .bold))
    }
}

private struct Keys: View {
    let shown: Shown

    var body: some View {
        HStack(spacing: 10) {
            switch shown.kind {
            case .running, .lost:
                Button(intent: MarkerIntent()) {
                    Key(title: shown.state.markers > 0 ? "Marker setzen · \(shown.state.markers)" : "Marker setzen")
                }
                Button(intent: StopIntent()) {
                    Key(title: shown.state.asking ? "Sicher?" : "Stopp", asking: shown.state.asking)
                }
                .accessibilityLabel(shown.state.asking ? "Stopp bestätigen" : "Stopp")
            case .saved, .stale:
                Link(destination: Ink.recordings) { Key(title: shown.kind == .saved ? "In der App ansehen" : "App öffnen") }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct Key: View {
    let title: String
    var asking = false
    /// Always-On: the lock screen is dimmed, so no large bright areas.
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(dimmed ? (asking ? Ink.orange : Ink.text) : asking ? Ink.onAsk : Ink.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if dimmed {
                    shape.strokeBorder(asking ? Ink.orange : Ink.keyTop, lineWidth: 1)
                } else {
                    shape.fill(LinearGradient(colors: asking ? [Ink.askTop, Ink.askBottom] : [Ink.keyTop, Ink.keyBottom],
                                              startPoint: .top, endPoint: .bottom))
                        .shadow(color: asking ? Ink.askEdge : .black, radius: 0, y: 3) // the edge of a physical key
                }
            }
            .contentShape(shape)
    }
}
