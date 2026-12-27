import EkgCore
import KarooTransfer
import SwiftUI

/** Everything about the Karoo: how recordings get here, the QR code, the pairing, and what helps when nothing comes. */
struct KarooView: View {
    @EnvironmentObject private var karoo: Karoo
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var phase
    @State private var asking = false

    var body: some View {
        VStack(spacing: 0) {
            TopRow {} trailing: {
                Button { waiting ? karoo.cancel() : (karoo.showing = false) } label: { SmallKeyLabel { Text(waiting ? "Abbrechen" : "Schließen") } }
                    .buttonStyle(KeyStyle()).fixedSize()
            }
            .padding(.top, 10)
            if karoo.step == .camera {
                Finder()
            } else {
                display
                Tray(bottom: 40) { content }
            }
        }
        .background(DeviceBody())
        .interactiveDismissDisabled(waiting)
        .alert("Kopplung aufheben?", isPresented: $asking) {
            Button("Kopplung aufheben", role: .destructive) { karoo.unpair() }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Neue Aufzeichnungen kommen dann nicht mehr von selbst vom Karoo. Was schon hier ist, bleibt.") }
        .alert("Kopplung ersetzen?", isPresented: Binding(get: { karoo.replacement != nil }, set: { _ in })) {
            Button("Ersetzen", role: .destructive) { karoo.replace(true) }
            Button("Abbrechen", role: .cancel) { karoo.replace(false) }
        } message: { Text("Dieser QR-Code koppelt neu. Der bisher gekoppelte Karoo wird dabei ersetzt. Nimm nur den QR-Code von deinem eigenen Karoo.") }
        .onChange(of: phase) { _, next in
            // allowed in the meantime: late in the question of iOS, or in the settings
            if next == .active, case .failed(.localNetworkForbidden, _) = karoo.step { karoo.again() }
        }
    }

    /// The person waits for this one; after pairing it goes on without the sheet.
    private var waiting: Bool { karoo.step == .connecting || (karoo.step == .receiving && !karoo.pairs) }

    // MARK: Display

    private var display: some View {
        var right = "", warns = false, big = "--", spoken = "noch nichts übertragen", below = "", state = ""
        func progress(_ a: KarooSync.Arriving?) {
            guard let a, a.done > 0 else { return state = "noch nichts übertragen" }
            big = "\(a.percent)%"
            spoken = "\(a.percent) % übertragen"
            below = a.start?.short ?? ""
            state = "schon hier"
        }
        switch karoo.step {
        case .overview, .camera:
            guard karoo.since != nil else { right = "nicht gekoppelt"; spoken = "keine Kopplung"; break }
            let n = model.recordings.filter { karoo.ids.contains($0.id) }.count
            right = "gekoppelt"
            big = String(format: "%02d", n)
            below = n == 1 ? "Aufzeichnung von dort" : "Aufzeichnungen von dort"
            spoken = "\(n) \(below)"
            if karoo.automatic { state = karoo.arriving != nil ? "eine kommt gerade" : karoo.upToDate ? "alle da" : problem?.short ?? "" }
            if let problem, state == problem.short, problem.insteadOfPaired { (right, state) = (state, "") }
        case .cameraDenied:
            (right, warns, state) = ("Kamera gesperrt", true, "noch nichts übertragen")
        case .connecting:
            (right, spoken) = ("verbindet …", "verbindet")
        case .receiving:
            progress(karoo.arriving)
            if let a = karoo.arriving { right = karoo.pairs ? "\(a.number) von \(a.count)" : a.amount; below = a.start?.short ?? "" }
            state = "kommt gerade an"
        case let .failed(e, reached):
            (right, warns) = (Words(e, begun: reached != nil).short, true)
            progress(reached)
        }
        return DisplayPanel(left: "Karoo", right: right, rightColor: warns ? Palette.displayWarn : Palette.displayText, big: big, bigLabel: spoken) {
            DisplayPair(left: below, right: state)
        }
    }

    // MARK: Paper

    @ViewBuilder private var content: some View {
        switch karoo.step {
        case .overview, .camera:
            if karoo.since == nil { howTo } else { paired }
        case .cameraDenied:
            TextStrip(title: "Die App darf die Kamera nicht nutzen.") { Text("Schalte in den Einstellungen für „EKG“ den Punkt „Kamera“ ein.") }
            settings
        case .connecting:
            TextStrip(title: "Einen Moment.") { Text("Das iPhone sucht den Karoo im WLAN und prüft, ob er es wirklich ist.") }
        case .receiving:
            if karoo.pairs {
                TextStrip(title: "Gekoppelt. Jetzt kommen die Aufzeichnungen.") {
                    Text("Bitte beide Apps offen lassen. Bricht die Verbindung ab, geht es danach an derselben Stelle weiter.")
                }
            } else {
                TextStrip(title: "Bitte beide Apps offen lassen.") { Text("Bricht die Verbindung ab, geht es danach an derselben Stelle weiter.") }
            }
        case let .failed(e, reached):
            let words = Words(e, begun: reached != nil)
            strip(words)
            switch words.next {
            case .scan: scan
            case .again: key("Noch einmal versuchen") { karoo.again() }
            case .settings: settings
            }
        }
    }

    @ViewBuilder private var howTo: some View {
        TextStrip(title: "Aufzeich\u{AD}nungen vom Karoo holen") {
            Text("**Alle, von selbst:** am Karoo unter „Einstellungen“ auf „iPhone koppeln“ tippen. Das ist nur einmal nötig.")
            Text("**Nur eine:** am Karoo die Aufzeichnung öffnen und auf „Ans iPhone übertragen“ tippen.")
            small("Der Karoo zeigt dann einen QR-Code. Beide Geräte müssen im selben WLAN sein.")
        }
        scan
    }

    @ViewBuilder private var paired: some View {
        PaperStrip {
            Toggle(isOn: $karoo.automatic) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Neue von selbst holen").font(.paper(16, bold: true, relativeTo: .callout))
                    small(karoo.automatic ? "sobald beide Apps offen und im selben WLAN sind"
                            : "aus: Neue kommen erst, wenn du es wieder einschaltest oder ihren QR-Code scannst")
                }
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 24))
        }
        if let problem {
            strip(problem)
            if problem.next == .settings { settings }
        }
        PaperStrip {
            VStack(spacing: 10) {
                if let since = karoo.since { fact("gekoppelt seit", since.day) }
                if let last = karoo.lastArrival { fact("zuletzt übertragen", last.moment) }
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 24))
        }
        scan
        key("Kopplung aufheben …") { asking = true }
        Text("Den QR-Code brauchst du nur für eine einzelne Aufzeichnung oder einen anderen Karoo. Koppelst du einen anderen, ersetzt er diesen.")
            .font(.footnote).foregroundStyle(Palette.muted).padding(.horizontal, 16)
    }

    private var problem: Words? { karoo.automatic && karoo.mayRun ? karoo.problem.map(Words.init(paired:)) : nil }

    @ViewBuilder private var scan: some View {
        if karoo.mayRun {
            key("QR-Code scannen") { karoo.scan() }
        } else {
            TextStrip(title: "Dieses iPhone zeichnet selbst auf.") { Text("Vom Karoo kommt erst wieder etwas, wenn diese Aufzeichnung fertig ist.") }
        }
    }

    private var settings: some View {
        key("Einstellungen öffnen") {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
    }

    private func strip(_ words: Words) -> some View {
        TextStrip(title: words.title) {
            ForEach(words.text, id: \.self) { Text($0) }
            if let text = words.small { small(text) }
        }
    }

    private func small(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Palette.paperMuted) }

    private func fact(_ label: String, _ value: String) -> some View {
        Ends {
            Text(label).font(.subheadline).foregroundStyle(Palette.paperMuted)
        } trailing: {
            Text(value).font(.paper(14))
        }
        .accessibilityElement(children: .combine)
    }

    private func key(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SmallKeyLabel { Text(title) }.frame(maxWidth: type.isAccessibilitySize ? .infinity : nil)
        }
        .buttonStyle(KeyStyle())
        .padding(EdgeInsets(top: 2, leading: 14, bottom: 6, trailing: 14))
    }
}

/** The camera with a frame for the QR code. */
private struct Finder: View {
    @EnvironmentObject private var karoo: Karoo

    var body: some View {
        ZStack {
            Color.black
            if karoo.cameraReady { CameraPreview { karoo.read($0) } }
            Corners().stroke(.yellow, lineWidth: 4).frame(width: 200, height: 200)
        }
        .overlay(alignment: .bottom) {
            if let refused {
                VStack(alignment: .leading, spacing: 4) {
                    Text(refused.title).font(.paper(16, bold: true, relativeTo: .callout))
                    Text(refused.text).font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(Palette.ink)
                .padding(14)
                .background(Palette.paper, in: RoundedRectangle(cornerRadius: 12))
                .padding(12)
                .accessibilityElement(children: .combine)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .background(RoundedRectangle(cornerRadius: 26).fill(Palette.well).padding(-6))
        .padding(.horizontal, 22)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kamera")
        VStack(spacing: 6) {
            Text("Halte die Kamera auf den QR-Code am Karoo.").font(.paper(16, bold: true, relativeTo: .callout))
                .foregroundStyle(Palette.text)
            Text("Die Übertragung ist verschlüsselt und geht nur an dieses iPhone.").font(.footnote).foregroundStyle(Palette.muted)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1) // the camera needs the room
        .padding(EdgeInsets(top: 26, leading: 40, bottom: 26, trailing: 40))
        .onChange(of: karoo.refused) { if let refused { AccessibilityNotification.Announcement(refused.title).post() } }
    }

    private var refused: (title: String, text: String)? {
        switch karoo.refused {
        case nil: nil
        case .newerKaroo: ("Dieser QR-Code ist von einer neueren Karoo-App.", "Aktualisiere EKG auf diesem iPhone, dann passt er.")
        default: ("Das ist kein QR-Code vom Karoo.", "Du findest ihn am Karoo unter „iPhone koppeln“ oder „Ans iPhone übertragen“.")
        }
    }
}

private struct Corners: Shape {
    func path(in r: CGRect) -> Path {
        let l = r.width / 6
        return Path { p in
            for (x, y) in [(r.minX, r.minY), (r.maxX, r.minY), (r.maxX, r.maxY), (r.minX, r.maxY)] {
                p.move(to: CGPoint(x: x + (x == r.minX ? l : -l), y: y))
                p.addLine(to: CGPoint(x: x, y: y))
                p.addLine(to: CGPoint(x: x, y: y + (y == r.minY ? l : -l)))
            }
        }
    }
}

/** Why nothing (more) came, and what helps. */
private struct Words {
    enum Next { case scan, again, settings }

    /// For the display.
    let short: String
    let title: String
    let text: [String]
    var small: String?
    var next = Next.scan
    /// Paired: the display says `short` where it otherwise says "gekoppelt".
    var insteadOfPaired = false

    /// After a QR code; `begun`: a part is already here.
    init(_ e: TransferError, begun: Bool) {
        let goOn = "Was schon hier ist, bleibt. Tippe am Karoo auf „Neuen Code zeigen“ und scanne ihn, dann geht es an derselben Stelle weiter."
        switch e {
        case .interrupted:
            short = "unterbrochen"
            title = begun ? "Die Verbindung ist weg, der Rest fehlt noch." : "Die Verbindung ist weg."
            text = [begun ? goOn : "Tippe am Karoo auf „Neuen Code zeigen“ und scanne ihn."]
            small = "Zeichnet der Karoo gerade auf? Dann geht es erst danach."
        case .expired where begun:
            short = "Zeit abgelaufen"
            title = "Die 5 Minuten sind um, der Rest fehlt noch."
            text = [goOn]
        case .expired:
            short = "Code abgelaufen"
            title = "Der QR-Code gilt nicht mehr."
            text = ["Er gilt 5 Minuten. Tippe am Karoo auf „Neuen Code zeigen“ und scanne ihn."]
        case .used:
            short = "Code schon benutzt"
            title = "Diesen QR-Code hat schon ein anderes iPhone benutzt."
            text = ["Zeige am Karoo einen neuen und scanne ihn.",
                    "Kennst du das andere iPhone nicht, hebe am Karoo unter „Einstellungen“ zuerst die Kopplung auf."]
        case .denied, .notFromKaroo, .newerKaroo:
            short = "nicht angenommen"
            title = "Der Karoo nimmt diesen QR-Code nicht an."
            text = ["Zeige am Karoo einen neuen und scanne ihn."]
        case .anotherDevice:
            short = "nicht der Karoo"
            title = "Hier antwortet ein anderes Gerät als der Karoo."
            text = ["Darum wurde nichts übertragen. Zeige am Karoo einen neuen QR-Code und scanne ihn."]
        case .gone:
            short = "nicht mehr da"
            title = "Diese Aufzeichnung gibt es am Karoo nicht mehr."
            text = ["Öffne dort eine andere und tippe auf „Ans iPhone übertragen“."]
        case .damaged:
            short = "nicht lesbar"
            title = "Die Aufzeichnung kam nicht unversehrt an."
            text = ["Hier wurde sie verworfen, am Karoo ist sie noch. Zeige dort einen neuen QR-Code und scanne ihn."]
        case .noSpace:
            short = "iPhone voll"
            title = begun ? "Kein Platz mehr auf dem iPhone, der Rest fehlt noch." : "Kein Platz mehr auf dem iPhone."
            text = ["Mach etwas Platz und versuche es noch einmal. Am Karoo bleibt die Aufzeichnung erhalten."]
            next = .again
        case .noWifi:
            short = "kein WLAN"
            title = "Dieses iPhone ist in keinem WLAN."
            text = ["Verbinde es mit dem WLAN, in dem auch der Karoo ist, und scanne den QR-Code noch einmal.",
                    "Unterwegs geht der Persönliche Hotspot dieses iPhones: einschalten, den Karoo damit verbinden, EKG am Karoo wieder öffnen und den neuen QR-Code hier scannen."]
        case .localNetworkForbidden:
            short = "Netzwerk gesperrt"
            title = Words.forbidden.title
            text = [Words.forbidden.text]
            next = .settings
        case .notSaved:
            short = "nicht gespeichert"
            title = "Das iPhone konnte die Kopplung nicht speichern."
            text = ["Starte das iPhone neu. Tippe dann am Karoo unter „Einstellungen“ auf „iPhone koppeln“ und scanne den QR-Code."]
        case .noKey:
            short = "kein Schlüssel"
            title = "Das iPhone konnte seinen Schlüssel nicht benutzen."
            text = ["Starte das iPhone neu. Zeige dann am Karoo einen neuen QR-Code und scanne ihn."]
        case .unreachable:
            short = "antwortet nicht"
            title = "Der Karoo antwortet nicht."
            text = ["Sind beide im selben WLAN? Gast-WLANs trennen Geräte oft voneinander. Dann hilft der Persönliche Hotspot:",
                    "1. Am iPhone den Hotspot einschalten.\n2. Den Karoo damit verbinden.\n3. EKG am Karoo wieder öffnen. Dort steht ein neuer QR-Code, scanne ihn hier."]
            small = "Ganz ohne WLAN: am Karoo exportieren und die Dateien per USB-C am Rechner holen."
        }
    }

    /// Paired, and nothing comes by itself.
    init(paired e: TransferError) {
        switch e {
        case .denied, .anotherDevice:
            short = "nicht mehr gekoppelt"
            title = "Der Karoo kennt dieses iPhone nicht mehr."
            text = ["Dort wurde die Kopplung aufgehoben oder ein anderes iPhone gekoppelt.",
                    "Zum Koppeln am Karoo unter „Einstellungen“ auf „iPhone koppeln“ tippen und den QR-Code hier scannen."]
        case .noWifi:
            short = "kein WLAN"
            title = "Dieses iPhone ist in keinem WLAN."
            text = ["Verbinde es mit dem WLAN, in dem auch der Karoo ist. Dann kommt Neues von selbst."]
        case .noKey:
            short = "kein Schlüssel"
            title = "Das iPhone konnte seinen Schlüssel nicht benutzen."
            text = ["Starte das iPhone neu. Bleibt es so, hebe die Kopplung auf und koppele neu."]
        case .localNetworkForbidden:
            short = "Netzwerk gesperrt"
            title = Words.forbidden.title
            text = [Words.forbidden.text]
            next = .settings
        case .noSpace:
            short = "iPhone voll"
            title = "Kein Platz mehr auf dem iPhone."
            text = ["Mach etwas Platz, dann kommt der Rest von selbst. Am Karoo bleiben die Aufzeichnungen erhalten."]
        case .damaged:
            short = "nicht lesbar"
            title = "Eine Aufzeichnung kam nicht unversehrt an."
            text = ["Am Karoo ist sie noch. Öffnest du die App das nächste Mal, versucht es das iPhone noch einmal."]
        default:
            short = "antwortet nicht"
            insteadOfPaired = true
            title = "Der Karoo antwortet nicht."
            text = ["Vielleicht zeichnet er gerade auf. Dann holt das iPhone Neues danach von selbst."]
            small = "Sonst: Ist EKG am Karoo offen? Sind beide im selben WLAN? Steht dieses iPhone dort noch als gekoppelt?"
        }
    }

    private static let forbidden = (title: "Die App darf dein WLAN nicht nutzen.",
                                    text: "Schalte in den Einstellungen für „EKG“ den Punkt „Lokales Netzwerk“ ein.")
}

extension KarooSync.Arriving {
    var percent: Int { size > 0 ? Int(done * 100 / size) : 0 }

    /** `0,6 von 1,3 MB` */
    var amount: String {
        guard size >= 1_000_000 else { return "\(done / 1000) von \(Format.shared.bytes(n: size))" }
        return String(format: "%.1f von %.1f MB", locale: Locale(identifier: "de_DE"), Double(done) / 1e6, Double(size) / 1e6)
    }
}
