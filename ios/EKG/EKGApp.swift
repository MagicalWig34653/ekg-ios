import SwiftUI

@main
struct EKGApp: App {
    @StateObject private var model: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        // made here, not on the first screen: a key of the Live Activity may start the app without showing one
        let model = AppModel()
        _model = StateObject(wrappedValue: model)
        RecordingRemote.handler = { await model.remote($0) }
        // Apple's bar with its own glass and selection; only the colours of the active item: orange symbol, label in text colour
        let bar = UITabBarAppearance()
        bar.configureWithDefaultBackground()
        for item in [bar.stackedLayoutAppearance, bar.inlineLayoutAppearance, bar.compactInlineLayoutAppearance] {
            item.selected.iconColor = UIColor(Palette.orange)
            item.selected.titleTextAttributes = [.foregroundColor: UIColor(Palette.text)]
        }
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model).environmentObject(model.live).environmentObject(model.karoo)
                .preferredColorScheme(model.debug.look) // nil outside the UI tests: the system decides
                .onOpenURL { _ in model.showRecordings() } // "In der App ansehen" on the lock screen
        }
        .onChange(of: phase) { _, next in
            if next != .inactive { model.setBackground(next == .background) }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if !model.noticeAccepted {
            NoticeView()
        } else {
            TabView(selection: $model.tab) {
                RecordView()
                    .tabItem { Label("Aufnahme", image: "TabRecord") }
                    .tag(Tab.record)
                ListView()
                    .tabItem { Label("Aufzeichnungen", image: "TabList") }
                    .tag(Tab.list)
            }
        }
    }
}

/** First launch: the notice of the Karoo app, without its words about cycling. */
struct NoticeView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            TopRow {} trailing: {}
            DisplayPanel(left: "Vor dem ersten Start", big: "EKG") { DisplayPair(left: "bitte lesen", right: "") }
            Tray(bottom: 24) {
                TextStrip(title: "Kein Medizinprodukt") {
                    Text("Diese App zeichnet das EKG deines Brustgurts auf. Sie stellt keine Diagnose und ersetzt keine ärztliche Untersuchung.")
                    Text("Bei Beschwerden (Brustschmerz, Atemnot, Schwindel, Herzstolpern) aufhören und zum Arzt, im Notfall 112.").bold()
                    Text("Die Daten bleiben auf diesem iPhone, bis du sie selbst exportierst oder löschst.")
                    // said before iOS asks for the permission at the first recording
                    Text("Fällt der Gurt beim Aufzeichnen länger als 30 s aus, meldet sich die App mit einer Mitteilung.")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { model.acceptNotice() } label: { WideKeyLabel(title: "Verstanden") {} }
                .buttonStyle(KeyStyle())
                .padding(EdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 20))
                .background(Palette.bodyBottom.ignoresSafeArea(edges: .bottom))
        }
        .background(DeviceBody())
    }
}
