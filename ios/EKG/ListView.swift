import EkgCore
import SwiftUI

/** The tray: every recording is a torn-off strip, the newest on top. */
struct ListView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack(path: $model.opened) {
            VStack(spacing: 0) {
                TopRow {} trailing: {}
                display
                Tray {
                    if loading { reading } else if model.recordings.isEmpty { empty }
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
    }

    /// Nothing to show yet because the files are still being read: not the same as "no recording".
    private var loading: Bool { model.recordings.isEmpty && model.readingList }

    private var reading: some View {
        VStack(spacing: 12) {
            LoadingStrip(title: "Aufzeichnungen werden geladen …")
            LoadingStrip().rotationEffect(.degrees(-0.6))
            LoadingStrip()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Aufzeichnungen werden geladen")
        .accessibilityIdentifier("loadingList")
    }

    private var display: some View {
        let n = model.recordings.count
        let bytes = model.recordings.reduce(Int64(0)) { $0 + $1.sizeBytes }
        return DisplayPanel(left: "Aufzeichnungen", right: n == 0 ? "" : Format.shared.bytes(n: bytes),
                            big: loading ? "--" : String(format: "%02d", n),
                            bigLabel: loading ? "Aufzeichnungen werden geladen" : "\(n) \(n == 1 ? "Aufzeichnung" : "Aufzeichnungen")") {
            DisplayPair(left: loading ? "einen Moment" : n == 0 ? "noch keine" : "letzte", right: model.recordings.first.map { Status($0).duration } ?? "")
        }
    }

    @ViewBuilder private var empty: some View {
        TextStrip(title: "Noch keine Aufzeichnung.") {
            Text("Starte sie unter „Aufnahme“ mit der orangen Taste.")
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
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var preview: PaperContent?
    @State private var falling = false

    var body: some View {
        let status = Status(item, active: item.id == model.activeId)
        PaperStrip {
            Ends {
                Text(item.id == model.justFinished ? "Gerade eben" : item.date.short).font(.paper(16, bold: true, relativeTo: .callout))
                if item.isExample { StampLabel(text: "BEISPIELDATEN") }
            } trailing: {
                Text(status.duration).font(.paper(14))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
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
                Text(status.text)
            } trailing: {
                if item.state != .unreadable { Text("\(item.markerCount) Marker").layoutPriority(1) }
            }
            .font(.footnote).foregroundStyle(Palette.paperMuted)
            .padding(EdgeInsets(top: 4, leading: 14, bottom: 10, trailing: 24))
        }
        .rotationEffect(.degrees(falling ? 5 : 0))
        .offset(x: falling ? 20 : 0, y: falling ? -160 : 0)
        .task(id: item.sizeBytes, priority: .utility) { preview = await model.preview(item) }
        .onAppear {
            guard item.id == model.justFinished, !model.dropped, !calm else { return }
            model.dropped = true
            falling = true
            withAnimation(.timingCurve(0.2, 1.2, 0.4, 1, duration: 0.6)) { falling = false }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([item.date.full, status.spokenDuration, item.strap ?? "Gurt unbekannt", status.text,
                             "\(item.markerCount) Marker"].joined(separator: ", "))
    }
}

/** State of a recording in list and detail; the same wording as on the Karoo. */
struct Status {
    let text: String
    let duration: String
    var spokenDuration: String { duration.hasPrefix("-") ? "Dauer unbekannt" : "Dauer \(duration)" }

    init(_ s: RecordingSummary, active: Bool = false) {
        let export = s.exported ? "exportiert" : "noch nicht exportiert"
        duration = s.state == .unreadable ? "-:--:--" : Format.shared.duration(sec: s.durationSec)
        if active { text = "● läuft gerade" }
        else if s.state == .unreadable { text = "⚠ Datei nicht lesbar" }
        else if s.state == .damaged { text = "⚠ beschädigt · \(export)" }
        else if s.state == .recovered { text = "↻ wiederhergestellt, Ende fehlt · \(export)" }
        else if s.gapSeconds > 0 { text = "⚠ Lücken \(Format.shared.short(sec: s.gapSeconds)) · \(export)" }
        else { text = s.exported ? "✓ exportiert" : export }
    }
}
