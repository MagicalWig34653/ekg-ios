import EkgCore
import SwiftUI

/** Everything about the strap: battery and contact, and before a recording the choice of a Polar H10 or sample data. */
struct StrapView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveValues // read through the model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lockScreenPulse") private var lockScreenPulse = true

    var body: some View {
        VStack(spacing: 0) {
            TopRow {} trailing: {
                Button { dismiss() } label: { SmallKeyLabel { Text("Schließen") } }.buttonStyle(KeyStyle()).fixedSize()
            }
            .padding(.top, 10)
            display
            if model.recording {
                Tray(bottom: 40) {
                    recordingFacts
                    pulseSwitch
                }
            } else {
                StrapList(scanner: StrapScanner(fake: model.debug.bluetooth), choice: model.choice) { next in
                    model.choose(next)
                    dismiss()
                } settings: {
                    pulseSwitch
                }
            }
        }
        .background(DeviceBody())
    }

    private var display: some View {
        let contact = ContactText(model.contact)
        let example = model.choice.isExample // no strap: nothing here may look like a connected one
        let choosing = example && !model.recording
        return DisplayPanel(left: choosing ? "Gurt wählen" : model.choice.name, right: choosing ? "" : contact.text,
                            rightColor: contact.color, big: model.battery.map { "\($0)%" } ?? "--%",
                            bigLabel: "Gurt-Akku \(model.battery.map { "\($0) %" } ?? "unbekannt")") {
            DisplayPair(left: "Gurt-Akku", right: example ? "kein Gurt gewählt" : model.linked ? "verbunden" : "wird gesucht")
        }
    }

    private var pulseSwitch: some View {
        TextStrip(title: "Sperrbildschirm") {
            Toggle("Puls auf dem Sperrbildschirm", isOn: $lockScreenPulse).tint(Palette.orange)
            Text("Auch in der Dynamic Island. Zeit und Gurtstatus stehen dort immer.")
                .font(.footnote).foregroundStyle(Palette.paperMuted)
        }
    }

    @ViewBuilder private var recordingFacts: some View {
        if let f = model.field {
            TextStrip(title: "Aufzeichnung läuft") {
                fact("Speicher", f.savedText ?? "")
                fact("Lücken", f.gapText)
                fact("Marker", f.markerText)
                if !model.choice.isExample { fact("Gurt-Akku", f.batteryText) }
            }
            Note(text: "Einen anderen Gurt kannst du wählen, sobald die Aufzeichnung beendet ist.")
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Palette.paperMuted)
            Spacer(minLength: 8)
            Text(value).font(.paper(14)).multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StrapList<Settings: View>: View {
    @StateObject var scanner: StrapScanner
    let choice: StrapChoice
    let choose: (StrapChoice) -> Void
    let settings: Settings

    init(scanner: @autoclosure @escaping () -> StrapScanner, choice: StrapChoice, choose: @escaping (StrapChoice) -> Void,
         @ViewBuilder settings: () -> Settings) {
        _scanner = StateObject(wrappedValue: scanner())
        self.choice = choice
        self.choose = choose
        self.settings = settings()
    }

    var body: some View {
        Tray(bottom: 40) {
            headline("Polar H10")
            h10
            headline("Ohne Gurt").padding(.top, 8)
            option("Beispieldaten", "Nachgespieltes Signal zum Ausprobieren. Kein EKG von dir.", chosen: choice == .example,
                   id: "choice.example") { choose(.example) }
            option("Forschungs-EKG", MitBihSource.companion.ATTRIBUTION, chosen: choice == .mitbih,
                   id: "choice.mitbih") { choose(.mitbih) }
            settings.padding(.top, 8)
        }
        .onAppear { scanner.start() }
        .onDisappear { scanner.stop() }
    }

    private func headline(_ text: String) -> some View {
        Text(text).font(.paper(14, bold: true)).foregroundStyle(Palette.text).padding(.leading, 14)
            .accessibilityAddTraits(.isHeader)
    }

    /// A strip to choose from; tapping it takes it.
    private func option(_ title: String, _ text: String?, chosen: Bool, id: String, take: @escaping () -> Void) -> some View {
        Button(action: take) {
            PaperStrip {
                VStack(alignment: .leading, spacing: 6) {
                    Ends {
                        Text(title).font(.paper(16, bold: true, relativeTo: .callout))
                    } trailing: {
                        Text(chosen ? "✓ gewählt" : text == nil ? "verbinden ›" : "wählen ›").font(.paper(14)).layoutPriority(1)
                    }
                    if let text { Text(text).font(.footnote).foregroundStyle(Palette.paperMuted) }
                }
                .multilineTextAlignment(.leading)
                .padding(EdgeInsets(top: 13, leading: 14, bottom: 13, trailing: 24))
            }
        }
        .buttonStyle(StripButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var h10: some View {
        switch scanner.state {
        case .off:
            TextStrip(title: "Bluetooth ist aus.") { Text("Schalte Bluetooth im Kontrollzentrum oder in den Einstellungen ein.") }
            retry
        case .denied:
            TextStrip(title: "Die App darf Bluetooth nicht nutzen.") { Text("Erlaube Bluetooth für „EKG“ in den Einstellungen.") }
            key("Einstellungen öffnen") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        case .unsupported:
            TextStrip(title: "Dieses Gerät hat kein Bluetooth.") { Text("Mit Beispieldaten lässt sich alles ausprobieren.") }
        case .searching:
            TextStrip(title: "Suche läuft …") {
                Text("Gurt anlegen und Elektroden anfeuchten, sonst schaltet er sich nicht ein.")
                ProgressView().tint(Palette.ink)
            }
        case .nothingFound:
            TextStrip(title: "Kein Gurt gefunden.") { Text("Gurt anlegen, Elektroden anfeuchten und nah ans iPhone halten.") }
            retry
        case .found:
            ForEach(scanner.straps) { strap in
                option(strap.name, nil, chosen: isChosen(strap.id), id: "choice.h10") { choose(.h10(strap.id, strap.name)) }
            }
        }
    }

    private var retry: some View { key("Noch einmal suchen") { scanner.start() } }

    private func key(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { SmallKeyLabel { Text(title) } }
            .buttonStyle(KeyStyle())
            .padding(EdgeInsets(top: 2, leading: 14, bottom: 6, trailing: 14))
    }

    private func isChosen(_ id: UUID) -> Bool {
        if case let .h10(current, _) = choice { return current == id }
        return false
    }
}
