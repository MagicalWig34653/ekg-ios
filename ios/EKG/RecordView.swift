import EkgCore
import SwiftUI

/** The recorder: strap key, display, running paper and the two keys. */
struct RecordView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveValues // read through the model
    @State private var showingStrap = false

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let f = model.field {
                    VStack(spacing: 0) {
                        TopRow { strapKey } trailing: {}
                        display(f)
                        ViewModeSwitch(cleaned: $model.showLiveCleaned).padding(.top, 14)
                        RecorderBay(paper: model.paper, stamp: model.choice.isExample ? model.choice.name.uppercased() : nil,
                                    writing: model.stage == .running || model.stage == .asking, torn: model.stage == .stopped,
                                    cleaned: model.showLiveCleaned ? live.cleaned : nil)
                            .frame(minHeight: 188, maxHeight: .infinity)
                            .padding(.top, 12)
                        notes(f)
                    }
                    .frame(minHeight: geo.size.height)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
        }
        // The keys stay fixed above the tab bar, never behind it and never only after scrolling
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 20) { keys }
                .padding(EdgeInsets(top: 10, leading: 20, bottom: 16, trailing: 20))
                .background { // long hints scroll behind the keys
                    LinearGradient(stops: [.init(color: Palette.bodyBottom.opacity(0), location: 0), .init(color: Palette.bodyBottom, location: 0.1)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom) // down to the screen edge, behind the tab bar
                }
        }
        .background(DeviceBody())
        .sheet(isPresented: $showingStrap) { StrapView() }
        .alert("Fehler", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.error ?? "") }
    }

    private var strapKey: some View {
        Button { showingStrap = true } label: {
            SmallKeyLabel {
                Circle().fill(model.linked && !model.choice.isExample ? Palette.linked : Palette.hole).frame(width: 9, height: 9)
                Text(strapTitle)
            }
        }
        .buttonStyle(KeyStyle())
        .fixedSize()
        .accessibilityLabel(model.choice.isExample ? strapTitle : "Gurt: \(strapTitle)")
        .accessibilityHint(model.recording ? "Zeigt Akku und Speicherstand" : "Öffnet die Gurtwahl")
        .accessibilityIdentifier("strapKey")
    }

    /// Without a strap the key says what it is for; the sample data are named on the display and on the paper.
    private var strapTitle: String { model.choice.isExample && !model.recording ? "Gurt wählen" : model.choice.name }

    // MARK: Display

    private func display(_ f: Field) -> some View {
        let contact = ContactText(model.contact)
        return DisplayPanel(left: status, right: contact.text, rightColor: contact.color, big: model.clock,
                            bigLabel: "Dauer \(model.clock)") {
            switch model.stage {
            case .ready:
                DisplayPair(left: model.choice.isExample ? model.choice.name
                                : "Gurt-Akku \(model.battery.map { "\($0) %" } ?? "unbekannt")", right: "")
            case .stopped:
                DisplayPair(left: "gespeichert", right: summary(f))
            default:
                Ends(alignment: .center) {
                    SavedDots(text: f.savedText ?? "", seconds: f.secondsSinceSave?.intValue)
                } trailing: {
                    Text(summary(f)).foregroundStyle(Palette.displayText).accessibilityIdentifier("displaySummary")
                }
            }
        }
    }

    private var status: String {
        switch model.stage {
        case .ready: return model.linked ? "bereit" : model.blocked?.reason?.short ?? "Gurt wird gesucht"
        case .running: return "Aufzeichnung läuft"
        case .asking: return "wirklich stoppen?"
        case .stopped: return "gestoppt"
        }
    }

    private func summary(_ f: Field) -> String {
        // "keine Lücken" would contradict the grey stretches of the cleaned view
        let gaps = f.gapCount > 0 ? "Lücken \(f.gapText) · " : model.showLiveCleaned && live.cleaned != nil ? "" : "keine Lücken · "
        return "\(gaps)\(f.markerCount) Marker"
    }

    // MARK: Notes under the paper

    /// Same height while recording, so that the paper does not jump when a hint appears.
    private func notes(_ f: Field) -> some View {
        VStack(spacing: 8) {
            if let warning = f.storageWarning {
                let failing = f.storageWarningKind == .writeFailed
                Note(text: "⚠ \(warning)" + (failing ? "" : " Bitte Platz schaffen: Ist der Speicher voll, wird nichts mehr gesichert."),
                     color: Palette.warn)
                if !failing {
                    Button { model.dismissStorage() } label: { SmallKeyLabel { Text("Verstanden") } }.buttonStyle(KeyStyle())
                }
            }
            if let hint = hint(f) { Note(text: hint, color: Palette.warn) }
            if blockedReason != nil && model.blocked == .denied { SettingsKey() }
            if model.showLiveCleaned && live.cleaned == nil {
                Note(text: "Noch kein ruhiges Stück zum Bereinigen (etwa 8 ruhige Schläge). Du siehst Roh.", color: Palette.warn)
            }
            if model.showLiveCleaned && live.cleaned != nil {
                Note(text: "Bereinigt, Punkt: Schlag. Nicht zur Beurteilung geeignet. Kein Medizinprodukt.")
            } else if model.stage == .ready || (hint(f) == nil && f.storageWarning == nil) {
                Note(text: notMedical)
            }
        }
        .frame(minHeight: 50, alignment: .top)
        .padding(.top, 12)
    }

    /// Takes the place of every advice about the strap: nothing helps before Bluetooth does. What that means for the
    /// recording stays: it starts without ECG, or it is losing ECG right now.
    private var blockedReason: String? {
        guard model.stage == .ready || model.stage == .running, let r = model.blocked?.reason else { return nil }
        return "\(r.title) \(r.advice)"
    }

    private func blockedHint(_ f: Field, _ reason: String) -> String {
        if model.stage == .ready { return "\(reason) Startest du schon jetzt, beginnt das EKG erst mit dem Gurt." }
        let silent = f.kind == .strapLost ? "\(f.headline) " : ""
        return "\(silent)In dieser Zeit geht EKG verloren, der Gurt speichert nichts.\n\(reason)"
    }

    private func hint(_ f: Field) -> String? {
        if let blockedReason { return blockedHint(f, blockedReason) }
        switch model.stage {
        case .ready:
            if model.choice.isExample { return "Nachgespieltes Signal, kein EKG von dir. Für dein eigenes EKG tippe oben links auf „Gurt wählen“." }
            if !model.linked {
                return "Gurt anlegen und die Elektroden anfeuchten: Er schaltet sich erst auf der Haut ein. "
                    + "Startest du schon jetzt, beginnt das EKG erst mit dem Gurt."
            }
        case .asking:
            let left = f.stopConfirmRemainingSec?.intValue ?? 0
            return "Noch \(left) s. Ohne zweites Tippen läuft die Aufzeichnung weiter."
        case .stopped:
            let left = Format.shared.short(sec: Double(f.resumeRemainingSec?.intValue ?? 0))
            return "Weiter aufzeichnen geht noch \(left) min, in derselben Aufzeichnung."
        case .running:
            if f.kind == .strapLost { return "\(f.headline) \(f.detail ?? "")" }
        }
        return model.contact == .poor ? "Gurt anfeuchten, fester anlegen, direkt auf die Haut." : nil
    }

    // MARK: Keys

    @ViewBuilder private var keys: some View {
        switch model.stage {
        case .ready:
            main("Start", label: "Aufzeichnung starten") { Circle().frame(width: 20, height: 20) } action: { model.start() }
            markerKey.disabled(true)
        case .running:
            main("Stopp", label: "Stopp") { StopSymbol() } action: { model.stopTap() }
            markerKey
        case .asking:
            main("Sicher?", label: "Stopp bestätigen") { StopSymbol() } action: { model.stopTap() }
            continueKey
        case .stopped:
            main("Fertig", label: "Fertig") {} action: { model.finish() }
            continueKey
        }
    }

    private func main(_ title: String, label: String, @ViewBuilder symbol: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) { MainKeyLabel(title: title, symbol: symbol) }
            // "Start" and the second "Stopp" have their own haptic
            .buttonStyle(KeyStyle(orange: true, radius: 54, silent: model.stage == .ready || model.stage == .asking))
            .accessibilityLabel(label)
            .accessibilityIdentifier("mainKey")
    }

    private var markerKey: some View {
        Button { model.marker() } label: {
            WideKeyLabel(title: "Marker setzen") { MarkerRing(number: model.stage == .ready ? 1 : Int(model.field?.markerCount ?? 0) + 1) }
        }
        .buttonStyle(KeyStyle(silent: true)) // the marker has its own haptic
        .accessibilityLabel("Marker setzen")
    }

    private var continueKey: some View {
        Button { model.resume() } label: { WideKeyLabel(title: "Weiter aufzeichnen") {} }.buttonStyle(KeyStyle())
    }
}

private struct StopSymbol: View {
    var body: some View { RoundedRectangle(cornerRadius: 3).frame(width: 19, height: 19) }
}

/** Contact in the words of the display; symbol and colour only when something is wrong. */
struct ContactText {
    let text: String
    let color: Color

    init(_ state: ContactState?) {
        switch state {
        case .good?: (text, color) = ("Kontakt gut", Palette.displayText)
        case .poor?: (text, color) = ("▲ Kontakt schlecht", Palette.displayWarn)
        case .checking?: (text, color) = ("Kontakt wird geprüft", Palette.displayMuted)
        default: (text, color) = ("✕ kein Signal", Palette.displayError)
        }
    }
}

/** One dot per second since the last save (every 5 s); green right after saving. */
private struct SavedDots: View {
    let text: String // spoken as it is
    let seconds: Int? // nil before the first save

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<5, id: \.self) { i in
                Circle().fill(seconds == 0 ? Palette.displaySaved : i <= seconds ?? -1 ? Palette.displayText : Palette.displayOff)
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
        .accessibilityIdentifier("saved")
    }
}
