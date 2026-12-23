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

    var isExample: Bool { if case .h10 = self { return false } else { return true } }
}

/** The app: one `EkgEngine` from the shared core, a tick and the chosen strap. All on the main thread. */
@MainActor
final class AppModel: ObservableObject {
    @Published var tab = Tab.record
    @Published private(set) var noticeAccepted: Bool
    @Published private(set) var choice: StrapChoice
    @Published private(set) var field: Field?
    @Published private(set) var live: [Int16] = []
    @Published private(set) var linked = false
    @Published private(set) var contact: ContactState?
    @Published private(set) var battery: Int?
    @Published private(set) var recordings: [RecordingSummary] = []
    @Published var error: String?

    let recordingsDir: URL
    let exportDir: URL
    let debug = DebugOptions()
    private let defaults = UserDefaults.standard
    private var engine: EkgEngine!
    private var replay: ReplayH10?
    private var ble: BleRadio?
    private var timer: Timer?
    private var inBackground = false
    /// In the background with nothing to record: the strap is released and nothing runs until the app is back.
    private var resting = false

    var recording: Bool { field.map { $0.kind != .off } ?? false }
    var activeId: String? { engine.activeId }

    init() {
        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = support.appendingPathComponent("recordings", isDirectory: true)
        exportDir = files.urls(for: .documentDirectory, in: .userDomainMask)[0]
        if debug.reset {
            try? files.removeItem(at: dir)
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!)
        }
        try? files.createDirectory(at: dir, withIntermediateDirectories: true)
        // health data stays on the device: not in the iCloud backup
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        recordingsDir = dir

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
        refreshList()
        tick()
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    nonisolated static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func freeBytes() -> Int64 {
        let v = try? recordingsDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? Int64.max
    }

    private func adapter() -> StrapAdapter {
        if case let .h10(id, _) = choice {
            replay = nil
            if ble?.id != id {
                ble?.release()
                ble = BleRadio(id: id) { [weak self] in self?.tick() }
            }
            return ble!.strap
        }
        ble?.release()
        ble = nil
        if replay == nil {
            let source: SampleSource = choice == .mitbih ? MitBihSource() :
                EcgSimulator(seed: AppModel.now(), sampleRateHz: 130, bpm: 72, noiseUv: 15, bpmVariation: 0.04)
            replay = ReplayH10(source: source, outagesMs: debug.outages)
        }
        return replay!.strap
    }

    /** Drives replay and core; also called from every Bluetooth packet (no tick runs in the background). */
    private func tick() {
        guard engine != nil, !resting else { return }
        replay?.pump(nowMs: AppModel.now())
        engine.tick()
        if inBackground { // nothing to draw; without a recording let go of the strap, or it never switches off
            if engine.activeId == nil {
                resting = true
                ble?.release()
            }
            return
        }
        let f = engine.field()
        let stopped = recording && f.kind == .off
        field = f
        linked = engine.linked()
        contact = engine.contactState()
        battery = (choice.isExample ? replay?.strap : ble?.strap)?.batteryPercent?.intValue
        let k = engine.recentSamples(seconds: 6)
        live = (0..<k.size).map { k.get(index: $0) }
        if stopped { refreshList() } // the 5 minutes of "continue recording" have run out
    }

    /** Screen off or another app: a running recording goes on, everything else pauses. */
    func setBackground(_ background: Bool) {
        guard background != inBackground else { return }
        inBackground = background
        if resting && !background {
            resting = false
            engine.applySettings() // connect again at once
        }
        tick()
    }

    func acceptNotice() {
        defaults.set(true, forKey: "notice")
        noticeAccepted = true
    }

    func choose(_ next: StrapChoice) {
        guard !recording else { return }
        choice = next
        replay = nil
        switch next {
        case .example: defaults.removeObject(forKey: "strap")
        case .mitbih: defaults.set("mitbih", forKey: "strap")
        case let .h10(id, name):
            defaults.set(id.uuidString, forKey: "strap")
            defaults.set(name, forKey: "strapName")
        }
        engine.applySettings()
        tick()
    }

    func start() {
        replay?.mark(nowMs: AppModel.now())
        do { try engine.startManual() } catch { self.error = "Die Aufzeichnung ließ sich nicht anlegen. Ist der Speicher voll?" }
        tick()
    }

    func stopTap() { _ = engine.stopTap(); tick(); refreshList() }
    func resume() { engine.resumeRecording(); tick() }
    func finish() { engine.finish(); tick(); refreshList() }
    func marker() { _ = engine.marker(source: .fieldTap); tick() }
    func dismissStorage() { engine.dismissStorage(); tick() }

    func refreshList() { recordings = engine.store.list() }

    func contents(_ id: String) -> JournalContents? {
        try? JournalReader.shared.read(file: journal(id))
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

    /// Files of an earlier export, so they can be shared again; empty unless all four are still there.
    func exportedFiles(_ item: RecordingSummary) -> [URL] {
        let name = exportName(item)
        let files = [".edf", ".csv", ".ereignisse.csv", ".sha256"].map { exportDir.appendingPathComponent(name + $0) }
        return item.exported && files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? files : []
    }

    /** EDF+, CSV, events and checksum into the app's folder (Files › On My iPhone › EKG). */
    func export(_ item: RecordingSummary) async -> Result<[URL], Error> {
        let name = exportName(item)
        let source = journal(item.id)
        let out = PlatformFile(path: debug.exportFails ? recordingsDir.appendingPathComponent("\(item.id).journal").path : exportDir.path)
        let delay = debug.exportSeconds
        let result: Result<[URL], Error> = await Task.detached {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            do {
                let r = try Exporter.shared.export(journal: source, outDir: out, baseName: name)
                return .success([r.edf, r.csv, r.events, r.checksums].map { URL(fileURLWithPath: $0.path) })
            } catch {
                return .failure(error)
            }
        }.value
        refreshList()
        return result
    }

    func delete(_ id: String) {
        do { try engine.store.delete(id: id, confirmed: true) } catch { self.error = "Löschen ist gescheitert." }
        refreshList()
    }
}

extension RecordingSummary {
    var date: Date { Date(timeIntervalSince1970: Double(startEpochMs) / 1000) }
}
