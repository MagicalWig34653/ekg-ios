import EkgCore
import SwiftUI

enum Tab { case record, list }

/** Where the values come from. Without a chosen H10 it is sample data, labelled as such everywhere (as on the Karoo). */
enum StrapChoice: Equatable {
    case example, mitbih, h10(UUID, String)

    var name: String {
        switch self {
        case .example: return "Beispieldaten"
        case .mitbih: return "Beispieldaten MIT-BIH"
        case .h10: return "Polar H10" // the same name appears next to the recording and in the export name
        }
    }

    var isExample: Bool { Origin.companion.of(strap: name) == .sample }
}

/**
 * What changes five times a second. Only the recorder and the strap sheet observe it; list and detail stay still, or an
 * open menu there would never come to rest and lose taps.
 */
@MainActor
final class LiveValues: ObservableObject {
    @Published fileprivate(set) var field: Field?
    @Published fileprivate(set) var paper = LivePaper()
    @Published fileprivate(set) var linked = false
    @Published fileprivate(set) var contact: ContactState?
    @Published fileprivate(set) var battery: Int?
    /// Set while a chosen strap cannot be reached because of Bluetooth itself.
    @Published fileprivate(set) var blocked: ScanState?
    /// Cleaned copy of the live paper's memory; nil while that view is off or no quiet stretch was seen yet.
    @Published fileprivate(set) var cleaned: Cleaned?
}

/** The app: one `EkgEngine` from the shared core, a tick and the chosen strap. All on the main thread. */
@MainActor
final class AppModel: ObservableObject {
    @Published var tab = Tab.record
    @Published private(set) var noticeAccepted: Bool
    @Published private(set) var choice: StrapChoice
    @Published private(set) var recordings: [RecordingSummary] = []
    /// The opened recording (path of the list).
    @Published var opened: [String] = []
    /// Just torn off: called "Gerade eben" in the list until the next one starts.
    @Published private(set) var justFinished: String?
    /// The strip of [justFinished] has already fallen into the tray.
    var dropped = false
    @Published private var seenAbort = UserDefaults.standard.string(forKey: "seenAbort")
    @Published var error: String? { didSet { if error != nil { Haptics.app.signal(.failure) } } }

    let live = LiveValues()
    private(set) var field: Field? { get { live.field } set { live.field = newValue } }
    private(set) var paper: LivePaper { get { live.paper } set { live.paper = newValue } }
    private(set) var linked: Bool { get { live.linked } set { live.linked = newValue } }
    private(set) var contact: ContactState? { get { live.contact } set { live.contact = newValue } }
    private(set) var battery: Int? { get { live.battery } set { live.battery = newValue } }

    private(set) var blocked: ScanState? { get { live.blocked } set { live.blocked = newValue } }

    let recordingsDir: URL
    let exportDir: URL
    let debug = DebugOptions()
    private let defaults = UserDefaults.standard
    private var engine: EkgEngine!
    private(set) var karoo: Karoo!
    private var replay: ReplayH10?
    private var ble: BleRadio?
    private var timer: Timer?
    private var inBackground = false
    /// In the background with nothing to record: the strap is released and nothing runs until the app is back.
    private var resting = false
    private var startedAt: Int64 = 0
    private var paperStart: Int64 = 0
    private var indexer = PacketIndexer(sampleRateHz: 130)
    /// "Continue" was tapped while the core still waits for the second tap on STOPP (at most 5 s).
    private var keepGoing = false
    private var hapticWatch = HapticWatch()
    private var previews: [String: Preview] = [:]
    private var livePattern: BeatPattern?
    private var cleanedEnd = -1

    /// The last recording lost its end (iOS or the user closed the app) and nobody has been told yet.
    var aborted: RecordingSummary? {
        recordings.first.flatMap { $0.state == .recovered && $0.id != seenAbort ? $0 : nil }
    }

    func acknowledgeAbort() {
        seenAbort = recordings.first?.id
        defaults.set(seenAbort, forKey: "seenAbort")
    }

    var recording: Bool { field.map { $0.kind != .off } ?? false }
    var activeId: String? { engine.activeId }

    enum Stage { case ready, running, asking, stopped }

    var stage: Stage {
        switch field?.kind {
        case nil, .off?: return .ready
        case .stopped?: return .stopped
        case .stopArmed?: return keepGoing ? .running : .asking
        default: return .running
        }
    }

    /// Running time for the display; once stopped, what has been saved.
    var clock: String {
        switch stage {
        case .ready: return Format.shared.duration(sec: 0)
        case .stopped: return field?.savedDurationSec.map { Format.shared.duration(sec: $0.doubleValue) } ?? ""
        default: return Format.shared.duration(sec: Double(AppModel.now() - startedAt) / 1000)
        }
    }

    init() {
        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = support.appendingPathComponent("recordings", isDirectory: true)
        exportDir = files.urls(for: .documentDirectory, in: .userDomainMask)[0]
        if debug.reset {
            try? files.removeItem(at: dir)
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
            seenAbort = nil
        }
        try? files.createDirectory(at: dir, withIntermediateDirectories: true)
        // health data stays on the device: not in the iCloud backup
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        recordingsDir = dir
        if !debug.strapNotes.isEmpty { debug.rewriteStrapNotes(in: dir) }
        if let path = debug.hapticLog { Haptics.record(into: path) }
        if debug.brokenFile { try? Data("broken".utf8).write(to: dir.appendingPathComponent("20261220-083000.journal")) }

        noticeAccepted = UserDefaults.standard.bool(forKey: "notice")
        switch UserDefaults.standard.string(forKey: "strap") {
        case nil: choice = .example
        case "mitbih": choice = .mitbih
        case let id?:
            choice = UUID(uuidString: id).map { .h10($0, UserDefaults.standard.string(forKey: "strapName") ?? "Polar H10") } ?? .example
        }

        engine = EkgEngine(
            dir: PlatformFile(path: recordingsDir.path),
            clock: { KotlinLong(value: AppModel.now()) },
            settings: { Settings(startMode: .manual, stopOnManualPause: false) },
            adapter: { [unowned self] in MainActor.assumeIsolated { self.adapter() } },
            freeBytes: { [unowned self] in MainActor.assumeIsolated { KotlinLong(value: self.freeBytes()) } },
            strapName: { [unowned self] in MainActor.assumeIsolated { self.choice.name } },
            sampleRateHz: 130
        )
        karoo = Karoo(folder: recordingsDir, freeBytes: { [dir, free = debug.freeBytes] in free ?? AppModel.freeBytes(at: dir) },
                      onArrival: { [weak self] in self?.refreshList() })
        refreshList()
        newPaper()
        tick()
        #if DEBUG
        if debug.nightHours > 0 { // only now: the engine above would have "recovered" a half written night
            let dir = recordingsDir, hours = debug.nightHours, stalls = debug.nightStalls
            Task {
                await Task.detached { DebugNight.write(into: dir, hours: hours, stalls: stalls) }.value
                refreshList()
            }
        }
        #endif
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    nonisolated static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func freeBytes() -> Int64 {
        debug.freeBytes ?? AppModel.freeBytes(at: recordingsDir)
    }

    nonisolated private static func freeBytes(at dir: URL) -> Int64 {
        let v = try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? Int64.max
    }

    private func adapter() -> StrapAdapter {
        if case let .h10(id, _) = choice {
            replay = nil
            if ble?.id != id {
                ble?.release()
                ble = BleRadio(id: id, fake: debug.bluetooth) { [weak self] in self?.tick() }
            }
            return ble!.strap
        }
        ble?.release()
        ble = nil
        if replay == nil {
            let source: SampleSource = choice == .mitbih ? MitBihSource() :
                EcgSimulator(seed: AppModel.now(), sampleRateHz: 130, bpm: 72, noiseUv: debug.noiseUv ?? 15, bpmVariation: 0.04, shaken: debug.shaken)
            replay = ReplayH10(source: source, outagesMs: debug.outages)
        }
        return replay!.strap
    }

    /** Drives replay and core; also called from every Bluetooth packet (no tick runs in the background). */
    private func tick() {
        guard engine != nil, !resting else { return }
        replay?.pump(nowMs: AppModel.now())
        engine.tick()
        allowKaroo()
        if inBackground { // nothing to draw; without a recording let go of the strap, or it never switches off
            if engine.activeId == nil {
                resting = true
                ble?.release()
                hapticWatch.startOver() // let go on purpose: connecting again is no recovery from a loss
            }
            return
        }
        let f = engine.field()
        let stopped = recording && f.kind == .off
        field = f
        linked = engine.linked()
        battery = choice.isExample ? nil : ble?.strap.batteryPercent?.intValue // sample data have no strap, so no battery either
        blocked = ble?.blocked
        contact = blocked == nil ? engine.contactState() : nil // without Bluetooth no contact is being checked
        if f.kind != .stopArmed { keepGoing = false }
        if f.kind != .stopped { // a torn-off strip stays as it is
            let now = AppModel.now()
            paper.update(recent: recent(), time: Double(now) / 1000) { [indexer, paperStart] count in
                Int(indexer.place(msSinceOrigin: now - paperStart, count: Int32(count)))
            }
        }
        if stopped { refreshList() } // the 5 minutes of "continue recording" have run out
        cleanLive()
        signalChanges(f)
    }

    /// Strap, contact and storage warning as haptics, once per change.
    private func signalChanges(_ f: Field) {
        let state = engine.contactState()
        hapticWatch.observe(
            up: engine.linked() && state != ContactState.none,
            realStrap: !choice.isExample,
            contact: state == ContactState.good ? .good : state == ContactState.poor ? .poor : .other,
            storage: f.storageWarningKind.map { $0 == .writeFailed ? "failing" : "low" },
            at: Double(AppModel.now()) / 1000
        ).forEach(Haptics.app.signal)
    }

    /** Screen off or another app: a running recording goes on, everything else pauses. */
    func setBackground(_ background: Bool) {
        guard background != inBackground else { return }
        inBackground = background
        allowKaroo()
        if resting && !background {
            resting = false
            engine.applySettings() // connect again at once
        }
        tick()
    }

    /** Recordings only come from the Karoo while the app is open and this iPhone records nothing itself. */
    private func allowKaroo() { karoo.allow(!inBackground && engine.activeId == nil) }

    private func recent() -> [Int16] {
        let k = engine.recentSamples(seconds: 10)
        return (0..<k.size).map { k.get(index: $0) }
    }

    private func newPaper() {
        paper = LivePaper(after: recent())
        indexer = PacketIndexer(sampleRateHz: 130)
        cleanLive()
        paperStart = AppModel.now()
    }

    func acceptNotice() {
        defaults.set(true, forKey: "notice")
        noticeAccepted = true
    }

    func choose(_ next: StrapChoice) {
        livePattern = nil // another strap, another beat shape
        guard !recording else { return }
        choice = next
        replay = nil
        hapticWatch.startOver()
        switch next {
        case .example: defaults.removeObject(forKey: "strap")
        case .mitbih: defaults.set("mitbih", forKey: "strap")
        case let .h10(id, name):
            defaults.set(id.uuidString, forKey: "strap")
            defaults.set(name, forKey: "strapName")
        }
        engine.applySettings()
        newPaper()
        tick()
    }

    func start() {
        replay?.mark(nowMs: AppModel.now())
        do {
            try engine.startManual()
            Haptics.app.signal(.recordingStarted)
            startedAt = AppModel.now()
            justFinished = nil
            newPaper()
        } catch {
            self.error = "Die Aufzeichnung ließ sich nicht anlegen. Ist der Speicher voll?"
        }
        tick()
    }

    func stopTap() {
        if keepGoing { keepGoing = false } // the core would stop at once: ask again first
        else if engine.stopTap() == .stopped { Haptics.app.signal(.recordingSaved) }
        tick()
        refreshList()
    }

    /** "Weiter aufzeichnen": instead of the second tap on STOPP, or within 5 minutes after it. */
    func resume() {
        if stage == .asking {
            keepGoing = true
        } else {
            engine.resumeRecording()
            newPaper()
        }
        tick()
    }

    /** The strip goes into the tray. */
    func finish() {
        justFinished = engine.activeId
        dropped = false
        engine.finish()
        newPaper()
        tick()
        refreshList()
        opened = []
        tab = .list
    }

    func marker() {
        if engine.marker(source: .fieldTap) {
            Haptics.app.signal(.marker)
            paper.mark(Int(engine.field().markerCount))
        }
        tick()
    }

    func dismissStorage() { engine.dismissStorage(); tick() }

    /// The live view "Bereinigt".
    @Published var showLiveCleaned = false { didSet { cleanLive() } }

    /// The beat shape is learned once per strap and kept, so that a fresh paper is cleaned at once.
    private func cleanLive() {
        guard showLiveCleaned, !paper.history.isEmpty else {
            if live.cleaned != nil { live.cleaned = nil }
            cleanedEnd = -1
            return
        }
        guard paper.end != cleanedEnd else { return }
        cleanedEnd = paper.end
        var result = Cleaned(paper.history, known: livePattern, origin: paper.historyOrigin)
        // the learned shape fits no beat any more (strap moved or turned): learn again, if there is a quiet stretch
        if result?.beats.isEmpty == true { result = Cleaned(paper.history, origin: paper.historyOrigin) ?? result }
        live.cleaned = result
        livePattern = live.cleaned?.pattern ?? livePattern
    }

    /// The whole recording cleaned, computed off the main thread; nil if there is no quiet stretch to learn from.
    func cleaned(_ id: String) async -> Cleaned? {
        let file = journal(id)
        let delay = debug.cleanSeconds
        return await Task.detached(priority: .userInitiated) {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard let c = try? JournalReader.shared.read(file: file), c.sampleCount > 0 else { return nil }
            return Cleaned(c.paper(from: 0, slots: Int(c.sampleCount)).values)
        }.value
    }

    func refreshList() { recordings = engine.store.list() }

    func contents(_ id: String) -> JournalContents? {
        try? JournalReader.shared.read(file: journal(id))
    }

    /// The 6 s around the first marker, or the first 6 s; read off the main thread and kept until the file grows.
    func preview(_ item: RecordingSummary) async -> PaperContent? {
        if let known = previews[item.id], known.size == item.sizeBytes { return known.content }
        let file = journal(item.id)
        let content: PaperContent? = await Task.detached(priority: .userInitiated) {
            guard let c = try? JournalReader.shared.read(file: file), c.sampleCount > 0 else { return nil }
            let slots = Int(6 * LivePaper.rate)
            let marker = c.markers.first.map { Int($0.sampleIndex) } ?? 0
            return c.paper(from: max(0, min(marker - slots / 2, Int(c.sampleCount) - slots)), slots: slots)
        }.value
        if let content { previews[item.id] = Preview(size: item.sizeBytes, content: content) }
        return content
    }

    private struct Preview {
        let size: Int64
        let content: PaperContent
    }

    private func journal(_ id: String) -> PlatformFile {
        PlatformFile(path: recordingsDir.appendingPathComponent("\(id).journal").path)
    }

    private func exportName(_ item: RecordingSummary) -> String {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd_HHmmss"
        return Exporter.shared.baseName(localStamp: stamp.string(from: item.date), strap: item.strap)
    }

    /// Files of an earlier export, so they can be shared again; empty unless all of them are still there.
    func exportedFiles(_ item: RecordingSummary) -> [URL] {
        let name = exportName(item)
        let files = [".pdf", ".edf", ".csv", ".ereignisse.csv", ".sha256"].map { exportDir.appendingPathComponent(name + $0) }
        return item.exported && files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? files : []
    }

    /** PDF report, EDF+, CSV, events and checksum into the app's folder (Files › On My iPhone › EKG). */
    func export(_ item: RecordingSummary) async -> Result<[URL], Error> {
        let name = exportName(item)
        let source = journal(item.id)
        let out = PlatformFile(path: debug.exportFails ? recordingsDir.appendingPathComponent("\(item.id).journal").path : exportDir.path)
        let delay = debug.exportSeconds
        let pdf = exportDir.appendingPathComponent(name + ".pdf")
        let (start, strap, stamp) = (item.date, item.strap, item.stamp)
        let result: Result<[URL], Error> = await Task.detached {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            do {
                let r = try Exporter.shared.export(journal: source, outDir: out, baseName: name,
                                                   device: "iPhone-EKG", tapLabel: "Marker-Taste")
                let files = [r.edf, r.csv, r.events, r.checksums].map { URL(fileURLWithPath: $0.path) }
                do {
                    let report = try JournalReader.shared.read(file: source).report(start: start, strap: strap, stamp: stamp)
                    try reportPDF(report).write(to: pdf, options: .atomic)
                } catch { // all or nothing
                    files.forEach { try? FileManager.default.removeItem(at: $0) }
                    throw error
                }
                return .success([pdf] + files)
            } catch {
                return .failure(error)
            }
        }.value
        if case .failure = result { Haptics.app.signal(.failure) }
        refreshList()
        return result
    }

    func delete(_ id: String) {
        do {
            try engine.store.delete(id: id, confirmed: true)
            Haptics.app.signal(.deleted)
        } catch { self.error = "Löschen ist gescheitert." }
        refreshList()
    }
}

extension JournalContents {
    /** Everything the PDF report draws. */
    func report(start: Date, strap: String?, stamp: String?) -> ReportInput {
        let k = window(from: 0, count: sampleCount)
        let values = (0..<k.size).map { k.get(index: $0) }
        return ReportInput(start: start, strap: strap, rate: Int(sampleRateHz), values: values,
                           markers: markers.map { Int($0.sampleIndex) }, poor: poorSignal(values), stamp: stamp)
    }

    /**
     * Where the contact was poor, by the same monitor as during the recording, fed second by second. It switches after
     * three equal windows, so a change is dated back to where those began.
     */
    private func poorSignal(_ values: [Int16]) -> [Range<Int>] {
        var now: Int64 = 0
        let monitor = ContactMonitor(sampleRateHz: sampleRateHz, clock: { KotlinLong(value: now) })
        let rate = Int(sampleRateHz)
        var ranges: [Range<Int>] = []
        var since: Int?
        for second in 0..<(values.count + rate - 1) / rate {
            let present = values[second * rate..<min((second + 1) * rate, values.count)].filter { $0 != ReportInput.missing }
            guard !present.isEmpty else { continue }
            let packet = KotlinShortArray(size: Int32(present.count))
            for (i, v) in present.enumerated() { packet.set(index: Int32(i), value: v) }
            now = Int64(second) * 1000
            monitor.feed(values: packet)
            let state = monitor.state()
            if state == .poor, since == nil {
                since = ranges.isEmpty && second < 10 ? 0 : max(ranges.last?.upperBound ?? 0, (second - 3) * rate)
            } else if state == .good, let from = since {
                ranges.append(from..<max(from + rate, (second - 2) * rate))
                since = nil
            }
        }
        if let since { ranges.append(since..<values.count) }
        return ranges
    }

    /** A section of the recording as paper. */
    func paper(from: Int, slots: Int) -> PaperContent {
        let k = window(from: Int32(from), count: Int32(max(0, min(slots, Int(sampleCount) - from))))
        let values = (0..<k.size).map { k.get(index: $0) }
        return PaperContent(
            values: values, origin: from,
            markers: markers.enumerated().map { PaperMarker(index: Int($1.sampleIndex), number: $0 + 1) },
            gaps: gaps.map { Int($0.afterIndex)..<Int($0.nextIndex) },
            scale: PaperScale(values: values)
        )
    }
}

extension RecordingSummary {
    /** Stamp next to a recording that is not certainly from a strap; a real one has none. The core decides which. */
    var stamp: String? {
        if origin == .real { return nil }
        return origin == .sample ? "BEISPIELDATEN" : "HERKUNFT UNBEKANNT"
    }
    /** Where the values came from, in words. */
    var source: String { origin == .unknown ? "Herkunft unbekannt" : strap ?? "" }
    var date: Date { Date(timeIntervalSince1970: Double(startEpochMs) / 1000) }
    var end: Date { date.addingTimeInterval(durationSec) }
}
