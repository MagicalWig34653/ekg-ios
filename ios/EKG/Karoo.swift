import EkgCore
import KarooTransfer
import SwiftUI

/**
 * What the list and the sheet show of the Karoo: the pairing, what is on its way, and the way from the QR code to the
 * recording. The work itself is done by `KarooSync`. All on the main thread.
 */
@MainActor
final class Karoo: ObservableObject {
    enum Step: Equatable {
        case overview, camera, cameraDenied, connecting, receiving
        /// With what had arrived until then.
        case failed(TransferError, KarooSync.Arriving?)
    }

    /// The sheet is open.
    @Published var showing = false { didSet { if !showing { cancel() } } }
    @Published private(set) var step = Step.overview {
        didSet { UIApplication.shared.isIdleTimerDisabled = [.connecting, .receiving].contains(step) }
    }
    /// On its way right now.
    @Published private(set) var arriving: KarooSync.Arriving?
    /// The QR code in front of the camera is not one of the Karoo.
    @Published private(set) var refused: TransferError?
    @Published private(set) var cameraReady = false
    /// The QR code pairs: everything that is missing comes, not only one recording.
    @Published private(set) var pairs = false

    /// Paired since then; nil: not paired.
    @Published private(set) var since: Date?
    @Published private(set) var lastArrival: Date?
    /// Recordings that came from there.
    @Published private(set) var ids: Set<String> = []
    /// The Karoo has just answered, nothing is missing.
    @Published private(set) var upToDate = false
    /// Why nothing comes by itself.
    @Published private(set) var problem: TransferError?
    /// The pairing is over on the Karoo: it does not know this iPhone, or answers with the key for another one.
    var forgotten: Bool { problem == .denied || problem == .anotherDevice }
    /// Arrived since the app was opened.
    @Published private(set) var justArrived: Set<String> = []
    /// New recordings come by themselves.
    @Published var automatic: Bool {
        didSet {
            guard automatic != oldValue else { return }
            UserDefaults.standard.set(automatic, forKey: "karooAutomatic")
            if !automatic { giveUp() } // also what still comes after pairing
            startOrStop()
        }
    }

    /// Only while the app is open and this iPhone records nothing itself.
    @Published private(set) var mayRun = false

    private var sync: KarooSync!
    private let onArrival: () -> Void
    /// What [sync] was told last: starts, stops and QR codes must not overtake each other.
    private var last: Task<Void, Never>?
    private var taking: Task<KarooSync.Taken, Error>?
    private var begun = false
    private var unpairing = false
    private var code: KarooCode?
    /// A QR code that would replace the pairing; it waits for the person's yes.
    @Published private(set) var replacement: KarooCode?
    /// Counts the QR codes: one that was cancelled has nothing to say any more.
    private var round = 0
    private var fails = DebugOptions().karooFails

    init(folder: URL, freeBytes: @escaping @Sendable () -> Int64, onArrival: @escaping () -> Void) {
        self.onArrival = onArrival
        automatic = UserDefaults.standard.object(forKey: "karooAutomatic") as? Bool ?? true
        sync = KarooSync(
            folder: folder, name: "iPhone", freeBytes: freeBytes,
            // the same reader the list uses, and only what a Karoo writes
            check: { url in try JournalReader.shared.checkImport(file: PlatformFile(path: url.path)) },
            // in the order it happens
            onState: { [weak self] state in DispatchQueue.main.async { MainActor.assumeIsolated { self?.show(state) } } },
            onArrival: { [weak self] id in DispatchQueue.main.async { MainActor.assumeIsolated { self?.arrived(id) } } }
        )
        inOrder { [self] in await refresh() }
    }

    // MARK: By itself

    /** Called with every tick. */
    func allow(_ may: Bool) {
        guard may != mayRun else { return }
        mayRun = may
        if !may {
            taking?.cancel()
            justArrived = []
        }
        startOrStop()
    }

    private func startOrStop() {
        inOrder { [self] in
            if mayRun && automatic { await sync.start() } else { await sync.stop() }
        }
    }

    private func inOrder(_ work: @escaping () async -> Void) {
        last = Task { [last] in
            await last?.value
            await work()
        }
    }

    private func show(_ state: KarooSync.State) {
        if let taking { // how this one ends says take
            if state == .connecting { // what came by itself until now has stopped
                begun = true
                arriving = nil
            }
            guard begun, !taking.isCancelled else { return }
            if case let .receiving(a) = state { arriving = a } else if state != .paired { return }
            guard step == .connecting else { return }
            step = .receiving
            Task { await refresh() } // paired is paired from here on
            return
        }
        if case let .receiving(a) = state { arriving = a } else { arriving = nil }
        if case let .failed(e) = state { problem = e } else { problem = nil }
        upToDate = state == .upToDate
    }

    private func arrived(_ id: String) {
        justArrived.insert(id)
        onArrival()
        Task { await refresh() }
    }

    private func refresh() async {
        since = unpairing ? nil : await sync.pairing?.since
        lastArrival = await sync.lastArrival
        ids = await sync.fromKaroo
    }

    func unpair() {
        giveUp()
        unpairing = true
        inOrder { [self] in
            try? await sync.unpair() // the Karoo hears of it if it is there
            unpairing = false
            problem = nil
            upToDate = false
            await refresh()
        }
        since = nil // here in any case
    }

    /// Ends what the QR code has begun. What arrived of a file stays for the next one.
    private func giveUp() {
        round += 1
        taking?.cancel()
        if taking != nil { arriving = nil }
    }

    // MARK: By QR code

    func scan() {
        refused = nil
        step = CameraAccess.denied ? .cameraDenied : .camera
        cameraReady = !CameraAccess.unasked
        guard step == .camera, !cameraReady else { return }
        Task {
            cameraReady = await CameraAccess.ask()
            if !cameraReady && step == .camera { step = .cameraDenied }
        }
    }

    /** Whatever the camera reads; several times a second as long as it sees a QR code. */
    func read(_ text: String) {
        guard step == .camera, replacement == nil else { return }
        do {
            let code = try KarooCode(text)
            if code.kind == .pairing && since != nil { replacement = code } else { take(code) }
        } catch {
            refused = error as? TransferError
        }
    }

    /** The answer to the question whether the new QR code may replace the pairing. */
    func replace(_ yes: Bool) {
        guard let next = replacement else { return }
        replacement = nil
        if yes { take(next) } else { step = .overview }
    }

    /** Once more with the same QR code, after making room. */
    func again() {
        if let code { take(code) }
    }

    private func take(_ next: KarooCode) {
        taking?.cancel() // after pairing, another Karoo may still be sending without the sheet
        code = next
        pairs = next.kind == .pairing
        round += 1
        step = .connecting
        inOrder { [self, round] in
            guard round == self.round else { return }
            let before = since
            begun = false
            arriving = nil
            let made = fails.isEmpty ? nil : fails.removeFirst()
            let task = Task { [sync] in
                if let made { throw made }
                return try await sync!.take(next)
            }
            taking = task
            if !mayRun { task.cancel() }
            let result = await task.result
            await refresh()
            taking = nil
            let reached = arriving
            arriving = nil
            if round == self.round { ended(result, reached, paired: pairs && since != before) }
            if mayRun && automatic { await sync.start() }
        }
    }

    private func ended(_ result: Result<KarooSync.Taken, Error>, _ reached: KarooSync.Arriving?, paired: Bool) {
        if case let .failure(error) = result, !paired { // paired is paired, also if the first recordings broke off
            let e = error as? TransferError ?? .interrupted
            switch e {
            case .damaged, .gone: step = .failed(e, nil) // nothing is left of it
            case .unreachable where reached != nil: step = .failed(.interrupted, reached) // it was there a moment ago
            default: step = .failed(e, reached)
            }
            Haptics.app.signal(.failure)
            return
        }
        step = .overview
        if paired { automatic = true } else { showing = false } // the list shows the one recording
        Haptics.app.signal(.recordingSaved)
    }

    /** Back to the start of the sheet. Once paired, it goes on without the sheet. */
    func cancel() {
        replacement = nil
        guard step != .overview else { return }
        if !(pairs && step == .receiving) { giveUp() }
        step = .overview
    }
}
