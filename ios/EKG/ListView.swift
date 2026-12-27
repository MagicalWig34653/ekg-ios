import EkgCore
import SwiftUI

/** The tray: every recording is a torn-off strip, the newest on top. */
struct ListView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var karoo: Karoo

    var body: some View {
        NavigationStack(path: $model.opened) {
            VStack(spacing: 0) {
                TopRow { karooKey } trailing: {}
                display
                Tray {
                    if model.recordings.isEmpty { empty }
                    ForEach(Array(model.recordings.enumerated()), id: \.element.id) { n, item in
                        NavigationLink(value: item.id) { RecordingStrip(item: item) }
                            .buttonStyle(StripButtonStyle())
                            .rotationEffect(.degrees(n % 2 == 1 ? -0.6 : 0))
                            .accessibilityIdentifier("recording")
                    }
                    Note(text: notMedical, inset: 4)
                }
            }
            .background(DeviceBody())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in DetailView(id: id).toolbar(.hidden, for: .tabBar) }
            .onAppear { model.refreshList() }
        }
        .sheet(isPresented: $karoo.showing) { KarooView() }
    }

    private var karooKey: some View {
        let paired = karoo.since != nil && !karoo.forgotten
        return Button { karoo.showing = true } label: {
            SmallKeyLabel {
                Circle().fill(paired ? Palette.linked : Palette.hole).frame(width: 9, height: 9)
                Text("Karoo")
            }
        }
        .buttonStyle(KeyStyle())
        .fixedSize()
        .accessibilityLabel(paired ? "Karoo, gekoppelt" : "Karoo")
        .accessibilityHint("Holt Aufzeichnungen vom Karoo")
        .accessibilityIdentifier("karooKey")
    }

    @ViewBuilder private var display: some View {
        if let a = karoo.arriving {
            DisplayPanel(left: "neu vom Karoo", right: a.amount, big: "\(a.percent)%", bigLabel: "\(a.percent) % übertragen") {
                DisplayPair(left: a.start?.short ?? "", right: "kommt gerade an")
            }
        } else { tally }
    }

    private var tally: some View {
        let n = model.recordings.count
        let bytes = model.recordings.reduce(Int64(0)) { $0 + $1.sizeBytes }
        return DisplayPanel(left: "Aufzeichnungen", right: n == 0 ? "" : Format.shared.bytes(n: bytes),
                            big: String(format: "%02d", n), bigLabel: "\(n) \(n == 1 ? "Aufzeichnung" : "Aufzeichnungen")") {
            DisplayPair(left: n == 0 ? "noch keine" : "letzte", right: model.recordings.first.map { Status($0).duration } ?? "")
        }
    }

    @ViewBuilder private var empty: some View {
        TextStrip(title: "Noch keine Aufzeichnung.") {
            Text("Starte sie unter „Aufnahme“ mit der orangen Taste.")
            Text("Oder hole sie vom Karoo: oben links auf „Karoo“ tippen.")
            if model.choice.isExample {
                Text("Noch ist kein Gurt gewählt, darum kommen Beispieldaten. Für dein eigenes EKG tippe unter „Aufnahme“ oben links auf „Gurt wählen“.")
                    .foregroundStyle(Palette.paperMuted)
            }
        }
        Button { model.tab = .record } label: { SmallKeyLabel { Text("Zur Aufnahme") } }
            .buttonStyle(KeyStyle())
            .padding(EdgeInsets(top: 4, leading: 14, bottom: 14, trailing: 14))
    }
}

private struct RecordingStrip: View {
    let item: RecordingSummary
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var karoo: Karoo
    @Environment(\.accessibilityReduceMotion) private var calm
    @Environment(\.dynamicTypeSize) private var type
    @State private var preview: PaperContent?
    @State private var falling = false

    var body: some View {
        let status = Status(item, active: item.id == model.activeId)
        let text = !karoo.ids.contains(item.id) ? status.text
            : "vom Karoo · " + (karoo.justArrived.contains(item.id)
                ? status.text.replacingOccurrences(of: Status.notExported, with: "gerade angekommen") : status.text)
        PaperStrip {
            Ends {
                // with large type or a date with the year the stamp goes below the date instead of being cut off
                let date = Text(item.id == model.justFinished ? "Gerade eben" : item.date.short)
                    .font(.paper(16, bold: true, relativeTo: .callout))
                if let stamp = item.stamp {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline) { date; StampLabel(text: stamp) }
                        // room below for the tilted corner of the stamp
                        VStack(alignment: .leading, spacing: 6) { date; StampLabel(text: stamp) }.padding(.bottom, 5)
                    }
                } else {
                    date
                }
            } trailing: {
                Text(status.duration).font(.paper(14)).layoutPriority(1)
            }
            // at accessibility sizes date and stamp wrap: nothing of them may be cut off
            .lineLimit(type.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.7)
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 3, trailing: 24))
            Group {
                if let preview {
                    PaperView(content: preview, from: Double(preview.origin), slots: 6 * LivePaper.rate, small: true)
                } else {
                    PaperView(content: PaperContent(), from: 0, slots: 6 * LivePaper.rate, small: true)
                }
            }
            .frame(height: 58)
            Ends {
                Text(text)
            } trailing: {
                if item.state != .unreadable { Text("\(item.markerCount) Marker").layoutPriority(1) }
            }
            .font(.footnote).foregroundStyle(Palette.paperMuted)
            .padding(EdgeInsets(top: 4, leading: 14, bottom: 10, trailing: 24))
        }
        .rotationEffect(.degrees(falling ? 5 : 0))
        .offset(x: falling ? 20 : 0, y: falling ? -160 : 0)
        .task(id: item.sizeBytes) { preview = await model.preview(item) }
        .onAppear {
            guard item.id == model.justFinished, !model.dropped, !calm else { return }
            model.dropped = true
            falling = true
            withAnimation(.timingCurve(0.2, 1.2, 0.4, 1, duration: 0.6)) { falling = false }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([item.date.full, status.spokenDuration, item.source, text,
                             "\(item.markerCount) Marker"].joined(separator: ", "))
    }
}

/** State of a recording in list and detail; the same wording as on the Karoo. */
struct Status {
    let text: String
    let duration: String
    static let notExported = "noch nicht exportiert"
    var spokenDuration: String { duration.hasPrefix("-") ? "Dauer unbekannt" : "Dauer \(duration)" }

    init(_ s: RecordingSummary, active: Bool = false) {
        let export = s.exported ? "exportiert" : Status.notExported
        duration = s.state == .unreadable ? "-:--:--" : Format.shared.duration(sec: s.durationSec)
        if active { text = "● läuft gerade" }
        else if s.state == .unreadable { text = "⚠ Datei nicht lesbar" }
        else if s.state == .damaged { text = "⚠ beschädigt · \(export)" }
        // an aborted recording can have gaps before the abort: both are said
        else if s.state == .recovered {
            let missing = s.gapSeconds > 0 ? "Lücken \(Format.shared.short(sec: s.gapSeconds)) · " : ""
            text = "⚠ abgebrochen, gespeichert bis \(s.end.clockTime)\n\(missing)\(export)"
        }
        else if s.gapSeconds > 0 { text = "⚠ Lücken \(Format.shared.short(sec: s.gapSeconds)) · \(export)" }
        else { text = s.exported ? "✓ exportiert" : export }
    }
}
