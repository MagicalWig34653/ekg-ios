import CoreBluetooth
import EkgCore
import Foundation
import UIKit

/**
 * iOS radio side of the Polar H10 (PMD); state and packets live in `H10Strap` from the shared core. Checked against
 * Polar's PMD specification and SDK (docs/bluetooth-h10.md), not yet against a real strap.
 */
final class BleRadio: NSObject, H10Radio, CBCentralManagerDelegate, CBPeripheralDelegate {
    let id: UUID
    private let fake: String?
    private(set) lazy var strap = H10Strap(radio: self)
    private let onData: @MainActor () -> Void
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wanted = false
    private var control: CBCharacteristic?
    private var data: CBCharacteristic?
    /// Released strap that still gets the stop command before the link goes down.
    private var leaving: CBPeripheral?
    private var awake = UIBackgroundTaskIdentifier.invalid

    private static let service = CBUUID(string: PolarPmd.shared.SERVICE)
    private static let controlId = CBUUID(string: PolarPmd.shared.CONTROL)
    private static let dataId = CBUUID(string: PolarPmd.shared.DATA)
    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    init(id: UUID, fake: String?, onData: @escaping @MainActor () -> Void) {
        self.id = id
        self.fake = fake
        self.onData = onData
        super.init()
    }

    /// Why no strap can be reached at all; nil while Bluetooth is usable or its state is still unknown.
    var blocked: ScanState? {
        if let fake { return ScanState.blocked(fake) }
        return central.flatMap { ScanState.blocked($0.state) }
    }

    // MARK: H10Radio

    func open() -> Bool {
        wanted = true
        if fake != nil && blocked != nil { return false }
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        switch central!.state {
        case .poweredOn: connect()
        case .poweredOff, .unauthorized, .unsupported: return false
        default: break // still unknown: connect() follows from centralManagerDidUpdateState
        }
        return true
    }

    func close() {
        wanted = false
        if let p = peripheral, p !== leaving { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        control = nil
        data = nil
        mayRest()
    }

    /// iOS keeps a pending attempt open without a time limit and wakes the app when the strap shows up.
    var connecting: Bool { peripheral?.state == .connecting }

    /**
     * Nobody needs the strap any more: stop the ECG, then disconnect. Otherwise the H10 stays on until its battery is
     * empty (Polar, KnownIssues.md). Holds on to itself until that is done.
     */
    func release() {
        if let p = peripheral, p.state == .connected, let control {
            leaving = p
            p.writeValue(Self.bytes(PolarPmd.shared.STOP_ECG), for: control, type: .withResponse)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.leave(p) }
        }
        strap.close()
        close()
    }

    private func leave(_ p: CBPeripheral) {
        guard leaving === p else { return }
        leaving = nil
        central?.cancelPeripheralConnection(p)
    }

    private func connect() {
        if let leaving { leave(leaving) } // wanted again right away: finish the old link first
        guard let p = central?.retrievePeripherals(withIdentifiers: [id]).first else { return }
        peripheral = p
        p.delegate = self
        central?.connect(p)
        mayRest() // the open attempt wakes the app
    }

    /// With the screen off iOS suspends the app seconds after a Bluetooth event. While a link is being set up, or a new
    /// attempt is still to come, nothing would wake it again: ask for time (about 30 s, longer than the core waits).
    private func stayAwake() {
        MainActor.assumeIsolated {
            guard awake == .invalid else { return }
            awake = UIApplication.shared.beginBackgroundTask(withName: "strap") { [weak self] in self?.mayRest() }
        }
    }

    private func mayRest() {
        guard awake != .invalid else { return }
        let task = awake
        awake = .invalid
        MainActor.assumeIsolated { UIApplication.shared.endBackgroundTask(task) }
    }

    // MARK: Connection

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            if wanted { connect() }
        } else if peripheral != nil {
            peripheral = nil // no longer valid once Bluetooth was off
            lost()
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === peripheral else { return }
        stayAwake()
        strap.onLinked(nowMs: AppModel.now())
        p.discoverServices([Self.service, Self.batteryService])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if p === peripheral { failed() }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        // The callback for an attempt we cancelled ourselves can arrive after the new one: then another is already running
        guard p === peripheral, p.state == .disconnected else { return }
        // Reconnect right here: with the screen off iOS suspends the app again within seconds, but completes the attempt
        // later. Pointless only when the strap has forgotten the pairing.
        if wanted && (error as? CBError)?.code != .peerRemovedPairingInformation {
            central.connect(p)
            mayRest()
        }
        lost()
    }

    /// Setup did not work out: the core tries again after its pause, the app has to live until then.
    private func failed() {
        stayAwake()
        lost()
    }

    /// The tick has to run now: in the background nothing else calls it.
    private func lost() {
        strap.onLost()
        MainActor.assumeIsolated { onData() }
    }

    // MARK: Setup. Order: subscribe to the control channel, subscribe to the data channel, then start the ECG

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === peripheral else { return }
        guard p.services?.contains(where: { $0.uuid == Self.service }) == true else { return failed() }
        for s in p.services ?? [] {
            p.discoverCharacteristics(s.uuid == Self.service ? [Self.controlId, Self.dataId] : [Self.batteryLevel], for: s)
        }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard p === peripheral else { return }
        if s.uuid == Self.batteryService {
            if let c = s.characteristics?.first { p.readValue(for: c) }
            return
        }
        control = s.characteristics?.first { $0.uuid == Self.controlId }
        data = s.characteristics?.first { $0.uuid == Self.dataId }
        guard let control, data != nil else { return failed() }
        p.setNotifyValue(true, for: control)
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard p === peripheral else { return }
        if let error { return refused(p, error) { p.setNotifyValue(true, for: c) } }
        if c.uuid == Self.controlId, let data {
            p.setNotifyValue(true, for: data)
        } else if c.uuid == Self.dataId {
            startEcg(p)
        }
    }

    private func startEcg(_ p: CBPeripheral) {
        guard let control else { return }
        p.writeValue(Self.bytes(PolarPmd.shared.START_ECG), for: control, type: .withResponse)
    }

    /// Only says that the command arrived; whether the ECG runs is in the answer on the control channel.
    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if p === leaving { return leave(p) }
        guard p === peripheral, let error else { return }
        refused(p, error) { [weak self] in self?.startEcg(p) }
    }

    /**
     * The first time iOS may ask to pair, and the running operation fails with an encryption error. Like Polar's SDK, keep
     * the link and try again until the core gives up on the setup; hanging up would close the pairing dialog.
     */
    private func refused(_ p: CBPeripheral, _ error: Error, retry: @escaping () -> Void) {
        let code = (error as? CBATTError)?.code
        guard code == .insufficientEncryption || code == .insufficientAuthentication else { return failed() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if let self, p === self.peripheral, p.state == .connected { retry() }
        }
    }

    // MARK: Values

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === peripheral, error == nil, let value = c.value else { return }
        switch c.uuid {
        case Self.batteryLevel:
            if let percent = value.first { strap.onBattery(percent: Int32(percent)) }
        case Self.controlId:
            switch strap.onControl(data: Self.kotlin(value)) {
            case nil: break
            case .started: mayRest() // from here on every packet wakes the app
            default: failed()
            }
        case Self.dataId:
            strap.onData(data: Self.kotlin(value), atMs: AppModel.now())
            MainActor.assumeIsolated { onData() }
        default: break
        }
    }

    private static func bytes(_ k: KotlinByteArray) -> Data {
        Data((0..<k.size).map { UInt8(bitPattern: k.get(index: $0)) })
    }

    private static func kotlin(_ d: Data) -> KotlinByteArray {
        let k = KotlinByteArray(size: Int32(d.count))
        for (i, b) in d.enumerated() { k.set(index: Int32(i), value: Int8(bitPattern: b)) }
        return k
    }
}

enum ScanState: Equatable {
    case off, denied, unsupported, searching, nothingFound, found

    static func blocked(_ state: CBManagerState) -> ScanState? {
        switch state {
        case .poweredOff: return .off
        case .unauthorized: return .denied
        case .unsupported: return .unsupported
        default: return nil
        }
    }

    /// Debug build only (launch argument -bt).
    static func blocked(_ fake: String) -> ScanState? {
        fake == "off" ? .off : fake == "denied" ? .denied : nil
    }

    /// Why Bluetooth cannot be used, in the same words on the recorder and in the strap choice; `short` is for the display.
    var reason: (short: String, title: String, advice: String)? {
        switch self {
        case .off:
            return ("Bluetooth ist aus", "Bluetooth ist aus.", "Schalte Bluetooth im Kontrollzentrum oder in den Einstellungen ein.")
        case .denied:
            return ("Bluetooth nicht erlaubt", "Die App darf Bluetooth nicht nutzen.", "Erlaube Bluetooth für „EKG“ in den Einstellungen.")
        case .unsupported:
            return ("kein Bluetooth", "Dieses Gerät hat kein Bluetooth.", "Mit Beispieldaten lässt sich alles ausprobieren.")
        case .searching, .nothingFound, .found:
            return nil
        }
    }
}

struct FoundStrap: Identifiable, Equatable {
    let id: UUID
    let name: String
}

/** Scans for straps for the selection page (name "Polar H10 …"). */
@MainActor
final class StrapScanner: NSObject, ObservableObject, CBCentralManagerDelegate {
    @Published private(set) var state = ScanState.searching
    @Published private(set) var straps: [FoundStrap] = []
    private var central: CBCentralManager?
    private var timeout: Task<Void, Never>?
    private let fake: String?
    private static let heartRate = CBUUID(string: "180D")

    init(fake: String?) {
        self.fake = fake
        super.init()
    }

    func start() {
        straps = []
        state = .searching
        timeout?.cancel()
        if let fake { return pretend(fake) }
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) } else { scan() }
    }

    func stop() {
        timeout?.cancel()
        if central?.state == .poweredOn { central?.stopScan() }
    }

    private func scan() {
        guard let central else { return }
        switch central.state {
        case .poweredOn:
            state = straps.isEmpty ? .searching : .found
            // A strap that is already connected (our own link or another app) no longer advertises
            for p in central.retrieveConnectedPeripherals(withServices: [Self.heartRate]) { add(p.identifier, p.name ?? "") }
            // The name can be missing in the first report of a strap
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            timeout?.cancel()
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self, self.straps.isEmpty else { return }
                self.state = .nothingFound
            }
        default: state = ScanState.blocked(central.state) ?? state
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { scan() }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        let id = p.identifier
        MainActor.assumeIsolated { add(id, name) }
    }

    private func add(_ id: UUID, _ name: String) {
        guard name.hasPrefix("Polar H10"), !straps.contains(where: { $0.id == id }) else { return }
        straps.append(FoundStrap(id: id, name: name))
        state = .found
    }

    /** Debug build only (launch argument -bt): states for the screenshots the simulator cannot produce. */
    private func pretend(_ what: String) {
        switch what {
        case "off": state = .off
        case "denied": state = .denied
        case "none", "found": // after 2 s of searching
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self else { return }
                if what == "none" { self.state = .nothingFound } else {
                    self.add(UUID(uuidString: "11111111-2222-3333-4444-555555555555")!, "Polar H10 9A3F2B21")
                }
            }
        default: state = .searching
        }
    }
}
