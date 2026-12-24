import SwiftUI

@main
struct EKGApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model).environmentObject(model.live).environmentObject(model.karoo)
                .preferredColorScheme(model.debug.look) // nil outside the UI tests: the system decides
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
                RecordView().toolbar(.hidden, for: .tabBar).tag(Tab.record)
                ListView().toolbar(.hidden, for: .tabBar).tag(Tab.list)
            }
            .overlay(alignment: .bottom) {
                if model.tab == .record || model.opened.isEmpty {
                    TabPill(tab: $model.tab).padding(.bottom, 18)
                }
            }
            .ignoresSafeArea(edges: .bottom)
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
