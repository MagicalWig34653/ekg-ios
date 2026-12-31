import EkgCore
import QuickLook
import SwiftUI

/** One recording: the strip in 6 s windows, markers to jump to, export; deleting is in the menu. */
struct DetailView: View {
    let id: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var contents: JournalContents?
    @State private var start = 0.0 // start of the window in s
    @State private var exporting = false
    @State private var files: [URL] = []
    @State private var exportError = false
    @State private var confirmDelete = false
    @State private var showShortGaps = false
    @State private var showCleaned = false
    @State private var cleaned: Cleaned?
    @State private var cannotClean = false
    @State private var viewing: URL?

    private let window = 6.0
    private let shortGap = 10.0 // gaps below this many seconds are collapsed when there are several
    private var item: RecordingSummary? { model.recordings.first { $0.id == id } }
    private var active: Bool { id == model.activeId }

    var body: some View {
        ScrollView {
            if let item {
                VStack(spacing: 0) {
                    topRow
                    display(item)
                    // right under the head: the report can be opened without scrolling
                    if !files.isEmpty && !active { exported }
                    strip(item)
                    Note(text: notMedical).padding(.vertical, 16)
                }
            }
        }
        .scrollIndicators(.hidden)
        // scrolled, the dark display must not run under the status bar
        .overlay(alignment: .top) {
            GeometryReader { g in
                Palette.bodyTop.frame(height: g.safeAreaInsets.top).offset(y: -g.safeAreaInsets.top)
            }
            .allowsHitTesting(false)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if let item { actions(item) } }
        .background(DeviceBody())
        .toolbar(.hidden, for: .navigationBar)
        .background(SwipeBack())
        .task(id: showCleaned) {
            guard showCleaned, cleaned == nil else { return }
            let result = await model.cleaned(id)
            guard !Task.isCancelled else { return }
            cleaned = result
            if result == nil { // no switch that says one thing over paper that shows another
                cannotClean = true
                showCleaned = false
            }
        }
        .quickLookPreview($viewing)
        .onAppear {
            contents = model.contents(id)
            files = item.map(model.exportedFiles) ?? []
        }
        // alert instead of action sheet: "Abbrechen" stays visible there
        .alert("Aufzeichnung löschen?", isPresented: $confirmDelete) {
            Button("Endgültig löschen", role: .destructive) {
                model.delete(id)
                dismiss()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            if let item {
                Text("\(item.date.full) · \(Format.shared.duration(sec: item.durationSec)) wird vom iPhone gelöscht. "
                     + (item.exported ? "Schon exportiert. Die Dateien in der Dateien-App bleiben."
                                      : "Noch nicht exportiert: danach ist sie unwiederbringlich weg."))
            }
        }
    }

    private var topRow: some View {
        TopRow {
            Button { dismiss() } label: {
                SmallKeyLabel {
                    Image(systemName: "chevron.left")
                    Text("Zurück")
                }
            }
            .buttonStyle(KeyStyle())
            .fixedSize()
            .accessibilityLabel("Zurück zu den Aufzeichnungen")
            .accessibilityIdentifier("back")
        } trailing: {
            if !active {
                Menu {
                    Button("Löschen", systemImage: "trash", role: .destructive) { confirmDelete = true }.disabled(exporting)
                } label: {
                    SmallKeyLabel { Image(systemName: "ellipsis") }
                }
                .menuStyle(.button)
                .buttonStyle(KeyStyle())
                .fixedSize()
                .accessibilityLabel("Mehr")
                .accessibilityIdentifier("more")
            }
        }
    }

    private func display(_ item: RecordingSummary) -> some View {
        let status = Status(item, active: active)
        let count = contents?.gaps.count ?? 0
        var gaps = item.gapSeconds > 0
            ? "\(count) \(count == 1 ? "Lücke" : "Lücken") \(Format.shared.short(sec: item.gapSeconds))" : "keine Lücken"
        if showCleaned, let cleaned { // "keine Lücken" would contradict the grey stretches
            let grey = "gestört \(Format.shared.short(sec: cleaned.disturbedSeconds))"
            gaps = item.gapSeconds > 0 ? "\(grey) · \(gaps)" : grey
        }
        return DisplayPanel(left: item.date.full, right: item.source, big: status.duration, bigLabel: status.spokenDuration) {
            DisplayPair(left: Format.shared.bytes(n: item.sizeBytes),
                        right: item.state == .unreadable ? "nicht lesbar" : "\(gaps) · \(item.markerCount) Marker")
        }
    }

    // MARK: Strip

    @ViewBuilder private func strip(_ item: RecordingSummary) -> some View {
        if let c = contents, c.sampleCount > 0 {
            let rate = Double(c.sampleRateHz)
            let total = Double(c.sampleCount) / rate
            let slots = Int(window * rate)
            let paper = paper(c, item, slots)
            if cannotClean {
                Note(text: "⚠ Kein ruhiges Stück: lässt sich nicht bereinigen.",
                     color: Palette.warn)
                    .padding(.top, 14)
            } else {
                ViewModeSwitch(cleaned: $showCleaned).padding(.top, 14)
            }
            PaperStrip {
                Ends {
                    Text("\(time(start)) – \(time(min(start + window, total)))").font(.paper(16, bold: true, relativeTo: .callout))
                        .accessibilityIdentifier("windowLabel")
                } trailing: {
                    Text("von \(time(total))").font(.paper(14))
                }
                .padding(EdgeInsets(top: 10, leading: 14, bottom: 1, trailing: 24))
                // the line above counts from the start; this is the time of day of the same window
                Text("Uhrzeit \(date(item, start).hourMinuteSecond) – \(date(item, min(start + window, total)).hourMinuteSecond)")
                    .font(.paper(14)).foregroundStyle(Palette.paperMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 0, leading: 14, bottom: 5, trailing: 24))
                PaperView(content: paper, from: Double(paper.origin), slots: Double(slots))
                    .frame(height: 198)
                    .overlay {
                        if showCleaned && cleaned == nil {
                            ProgressView("Wird bereinigt …")
                                .padding(12).background(Palette.paper, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Aufgezeichnetes EKG")
                    .accessibilityValue(paper.spoken)
                    .accessibilityIdentifier("recordedTrace")
                    .overlay(SidewaysSwipe { move($0 * window, total: total) })
                VStack(alignment: .leading, spacing: 2) {
                    Text(Status(item, active: active).text).accessibilityIdentifier("status")
                    // one line each, so that the paging keys stay where they are
                    Text(!showCleaned ? "Raster 0,2 s und 0,1 mV, ungefiltert"
                         : cleaned == nil ? "Noch Roh, wird bereinigt."
                         : "Punkt: Schlag. Nicht zur Beurteilung geeignet.")
                }
                .font(.footnote).foregroundStyle(Palette.paperMuted)
                .padding(EdgeInsets(top: 6, leading: 14, bottom: 10, trailing: 24))
            }
            .padding(.vertical, 9)
            .background(Well(shape: Rectangle()))
            .padding(.top, 10) // little air: the marker keys belong on the first screen
            if total > window { paging(total) }
            if !c.markers.isEmpty { markers(c.markers.map { Double($0.sampleIndex) / rate }, item, total: total) }
            if !c.gaps.isEmpty {
                gaps(c.gaps.map { (Double($0.afterIndex) / rate, Double($0.nextIndex - $0.afterIndex) / rate) }, item, total: total)
            }
        } else {
            TextStrip(title: "⚠ Diese Aufzeichnung lässt sich nicht anzeigen.") {
                Text("Die Datei ist leer oder nicht lesbar. Du kannst sie über „Mehr“ oben rechts löschen.")
            }
            .padding(.vertical, 9)
            .background(Well(shape: Rectangle()))
            .padding(.top, 24)
        }
    }

    private func paper(_ c: JournalContents, _ item: RecordingSummary, _ slots: Int) -> PaperContent {
        var paper = c.paper(from: Int(start * Double(c.sampleRateHz)), slots: slots)
        paper.stamp = item.origin == .sample ? item.strap?.uppercased() : item.stamp
        if showCleaned, let cleaned { return paper.cleaned(cleaned) }
        return paper
    }

    private func paging(_ total: Double) -> some View {
        HStack(spacing: 14) {
            Button { move(-window, total: total) } label: { SmallKeyLabel { Image(systemName: "chevron.left") } }
                .disabled(start <= 0)
                .accessibilityLabel("6 Sekunden zurück")
                .accessibilityIdentifier("previous")
            Slider(value: $start, in: 0...(total - window)).tint(Palette.orange)
                .accessibilityLabel("Stelle in der Aufzeichnung")
                .accessibilityValue(time(start))
            Button { move(window, total: total) } label: { SmallKeyLabel { Image(systemName: "chevron.right") } }
                .disabled(start >= total - window)
                .accessibilityLabel("6 Sekunden weiter")
                .accessibilityIdentifier("next")
        }
        .buttonStyle(KeyStyle())
        .padding(EdgeInsets(top: 10, leading: 20, bottom: 0, trailing: 20))
    }

    /// Jump to a marker: it ends up in the middle of the window.
    private func markers(_ times: [Double], _ item: RecordingSummary, total: Double) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(Array(times.enumerated()), id: \.offset) { n, at in
                    Button { start = max(0, min(at - window / 2, total - window)) } label: {
                        SmallKeyLabel {
                            MarkerRing(number: n + 1)
                            Text("\(date(item, at).hourMinute) Uhr")
                        }
                    }
                    .buttonStyle(KeyStyle())
                    .accessibilityLabel("Marker \(n + 1) um \(date(item, at).hourMinute) Uhr")
                    .accessibilityIdentifier("marker\(n + 1)")
                }
            }
            .padding(EdgeInsets(top: 10, leading: 20, bottom: 18, trailing: 20))
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    /// Jump to a gap: without this, a few minutes without signal cannot be found in a whole night. One below the other,
    /// so that none is off screen; many short stalls are collapsed, the long ones stay in sight.
    @ViewBuilder private func gaps(_ list: [(at: Double, length: Double)], _ item: RecordingSummary, total: Double) -> some View {
        let short = list.filter { $0.length < shortGap }.count
        let collapsible = short > 3
        let shown = list.indices.filter { !collapsible || showShortGaps || list[$0].length >= shortGap }
        VStack(spacing: 12) {
            Text("\(list.count) \(list.count == 1 ? "Lücke" : "Lücken") · zusammen \(Format.shared.short(sec: item.gapSeconds))")
                .font(.headline).foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            ForEach(shown, id: \.self) { n in
                let gap = list[n]
                Button { start = max(0, min(gap.at - window / 2, total - window)) } label: {
                    SmallKeyLabel {
                        Text("\(date(item, gap.at).hourMinute) Uhr · \(time(gap.length)) lang").frame(maxWidth: .infinity)
                    }
                }
                .accessibilityLabel("Lücke \(n + 1) um \(date(item, gap.at).hourMinute) Uhr, \(time(gap.length)) lang")
                .accessibilityIdentifier("gap\(n + 1)")
            }
            if collapsible {
                Button { showShortGaps.toggle() } label: {
                    SmallKeyLabel {
                        Text(showShortGaps ? "Kurze Lücken ausblenden" : "\(short) kurze Lücken unter \(Int(shortGap)) s zeigen")
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityIdentifier("shortGaps")
            }
        }
        .buttonStyle(KeyStyle())
        .multilineTextAlignment(.center)
        .padding(EdgeInsets(top: 20, leading: 20, bottom: 4, trailing: 20))
    }

    private func date(_ item: RecordingSummary, _ seconds: Double) -> Date { item.date.addingTimeInterval(seconds) }

    private func time(_ seconds: Double) -> String { Format.shared.short(sec: seconds) }

    private func move(_ by: Double, total: Double) {
        start = max(0, min(start + by, max(0, total - window)))
    }

    // MARK: Export

    /// The orange key does the next step, next to it is what it means.
    private func actions(_ item: RecordingSummary) -> some View {
        HStack(spacing: 20) {
            if active {
                Button { model.tab = .record } label: { MainKeyLabel(title: "Aufnahme") { Circle().frame(width: 20, height: 20) } }
                    .accessibilityLabel("Zur Aufnahme")
                explain("Läuft gerade", "Export und Löschen gehen, sobald die Aufzeichnung beendet ist.")
            } else if exporting {
                Button {} label: { MainKeyLabel(title: "Export") { ProgressView().tint(Palette.onOrange) } }.disabled(true)
                explain("Export läuft …", "Bitte die App offen lassen.")
            } else if !files.isEmpty {
                ShareLink(items: files) { MainKeyLabel(title: "Teilen") { symbol("square.and.arrow.up") } }
                    .accessibilityLabel("Teilen")
                explain("✓ Exportiert", "Nur das PDF: oben „Ansehen“, dort teilen. „Teilen“ hier gibt alle Dateien weiter.")
            } else if exportError {
                Button { export(item) } label: { MainKeyLabel(title: "Nochmal") { symbol("arrow.clockwise") } }
                    .accessibilityLabel("Noch einmal versuchen")
                explain("⚠ Export gescheitert", "Es wurde nichts Halbes abgelegt, die Aufzeichnung ist unverändert. Ist der Speicher voll?")
            } else if item.state != .unreadable {
                Button { export(item) } label: { MainKeyLabel(title: "Exportieren") { symbol("square.and.arrow.down") } }
                    .accessibilityLabel("Exportieren")
                explain("Als PDF, EDF+ und CSV", showCleaned ? "Immer die Rohwerte, nie die bereinigte Ansicht."
                        : "PDF mit Puls und deinen Markern, dazu die Messwerte. Zum Teilen und in der Dateien-App.")
            }
        }
        .buttonStyle(KeyStyle(orange: true, radius: 54))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1) // fixed at the bottom: must leave room for the recording
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 12, leading: 20, bottom: 14, trailing: 20))
        .background {
            Palette.bodyBottom.overlay(alignment: .top) { Palette.line.frame(height: 1) }.ignoresSafeArea(edges: .bottom)
        }
    }

    private func symbol(_ name: String) -> some View { Image(systemName: name).font(.system(size: 20, weight: .bold)) }

    private func explain(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline).foregroundStyle(Palette.text)
            Text(text).font(.footnote).foregroundStyle(Palette.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var exported: some View {
        TextStrip(title: "Exportierte Dateien") {
            Text("Auch in der Dateien-App unter „Auf meinem iPhone › EKG“.").font(.footnote).foregroundStyle(Palette.paperMuted)
            ForEach(files, id: \.self) { url in
                if url.pathExtension == "pdf" {
                    // side by side the two squeeze each other into syllables at accessibility sizes
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
                    Button { viewing = url } label: {
                        layout {
                            file(url)
                            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                            HStack(spacing: 8) {
                                Text("Ansehen")
                                Image(systemName: "chevron.right")
                            }
                            .font(.subheadline.bold())
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("viewReport")
                } else {
                    file(url)
                }
            }
        }
        .padding(.vertical, 9)
        .background(Well(shape: Rectangle()))
        .padding(.top, 16)
    }

    private func file(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            // wrap only before the extension, not in the middle of "ereignisse"
            Text(url.lastPathComponent.replacingFirst(".", with: "\u{200B}."))
            Text(size(url)).font(.footnote).foregroundStyle(Palette.paperMuted)
        }
    }

    private func size(_ url: URL) -> String {
        Format.shared.bytes(n: Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
    }

    private func export(_ item: RecordingSummary) {
        exporting = true
        exportError = false
        Task {
            switch await model.export(item) {
            case .success(let urls): files = urls
            case .failure: exportError = true
            }
            exporting = false
        }
    }
}

extension String {
    func replacingFirst(_ target: String, with: String) -> String {
        guard let r = range(of: target) else { return self }
        return replacingCharacters(in: r, with: with)
    }
}

/**
 * Pages the strip with a finger going sideways. UIKit, because the recognizer must not even begin for a finger going up
 * or down: a SwiftUI drag on the strip kept slow and very fast swipes from scrolling the page, also as a simultaneous one.
 */
private struct SidewaysSwipe: UIViewRepresentable {
    let page: (Double) -> Void // 1: later, -1: earlier

    func makeCoordinator() -> Coordinator { Coordinator(page) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.panned))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.page = page }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var page: (Double) -> Void
        init(_ page: @escaping (Double) -> Void) { self.page = page }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            // a finger coming from the left edge means "back"
            if pan.location(in: nil).x - pan.translation(in: nil).x < 30 { return false }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        @objc func panned(_ pan: UIPanGestureRecognizer) {
            let x = pan.translation(in: pan.view).x
            if pan.state == .ended, abs(x) >= 20 { page(x < 0 ? 1 : -1) }
        }
    }
}

/** The design has its own top row; swiping back from the left edge must work without the system bar as well. */
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        private weak var previous: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let gesture = navigationController?.interactivePopGestureRecognizer, gesture.delegate !== self else { return }
            previous = gesture.delegate
            gesture.delegate = self
            gesture.isEnabled = true
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if let gesture = navigationController?.interactivePopGestureRecognizer, gesture.delegate === self { gesture.delegate = previous }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
