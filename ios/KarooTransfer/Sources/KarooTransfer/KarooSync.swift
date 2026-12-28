import CryptoKit
import Foundation
import Network

/**
 * Fetches finished recordings from the Karoo into [folder]: one by QR code, or after pairing every new one by itself.
 *
 * It only works between [start] and [stop]: the app calls them so that nothing runs in the background, during a recording on
 * this iPhone, or with the automatic turned off. The Karoo for its part is only there while its app is open and records nothing.
 * A file gets its real name only once it is complete, its checksum is right and the app can read it. What was here once is
 * remembered by its checksum: it is never fetched twice, and not again after the person has deleted it.
 */
public actor KarooSync {
    public enum State: Equatable, Sendable {
        /// Paired or not, nothing is going on.
        case idle
        case connecting
        case receiving(Arriving)
        /// The paired Karoo has just answered, and everything from there is here.
        case upToDate
        /// By QR code: the pairing is kept, the recordings follow.
        case paired
        case failed(TransferError)
    }

    /// A recording on its way.
    public struct Arriving: Equatable, Sendable {
        public let id: String
        public let start: Date?
        public fileprivate(set) var done: Int64
        public let size: Int64
        /// Which one it is of how many that are missing here.
        public let number: Int
        public let count: Int
    }

    public enum Taken: Equatable, Sendable {
        case paired
        /// The recording is on this iPhone under this id.
        case recording(String)
    }

    /// What has to survive the end of the app; lies next to the recordings.
    private struct Memory: Codable {
        /// Checksum of every file ever fetched -> its id here.
        var taken: [String: String] = [:]
        /// The Karoo knows that these have arrived.
        var confirmed: Set<String> = []
        /// When something last came from the paired Karoo.
        var lastArrival: Date?
    }

    private let folder: URL
    private let store: PairingStore
    private let name: String
    private let interval: TimeInterval
    private let patience: TimeInterval
    /// So long after a start a Karoo that does not answer is asked again and nothing is said.
    private var quietUntil = Date.distantPast
    private let freeBytes: @Sendable () -> Int64
    private let check: @Sendable (URL) throws -> Void
    private let onState: @Sendable (State) -> Void
    private let onArrival: @Sendable (String) -> Void
    private var memory: Memory
    private var loop: Task<Void, Never>?
    private var taking: Task<Taken, Error>?
    /// Came completely and could not be read. Not again until the next [start], or it would come every time.
    private var refused: Set<String> = []
    /// A second try with the same QR code has to come with the same key.
    private var attempt: (code: KarooCode, key: PhoneKey)?
    /// Tests replace it: only a real device can fail here.
    private var makeKey: @Sendable () throws -> PhoneKey = { try PhoneKey() }
    func setKeys(_ make: @escaping @Sendable () throws -> PhoneKey) { makeKey = make }

    /**
     * - Parameters:
     *   - patience: see `quietUntil`. Right after pairing the Karoo may need a moment, or Bonjour its new address.
     *   - check: throws if the file is no complete recording.
     *   - onArrival: a recording is there; called with its id.
     */
    public init(folder: URL, store: PairingStore = KeychainPairing(), name: String, interval: TimeInterval = 20, patience: TimeInterval = 8,
                freeBytes: @escaping @Sendable () -> Int64, check: @escaping @Sendable (URL) throws -> Void,
                onState: @escaping @Sendable (State) -> Void = { _ in }, onArrival: @escaping @Sendable (String) -> Void = { _ in }) {
        self.folder = folder
        self.store = store
        self.name = name
        self.interval = interval
        self.patience = patience
        self.freeBytes = freeBytes
        self.check = check
        self.onState = onState
        self.onArrival = onArrival
        let known = (try? Data(contentsOf: folder.appendingPathComponent(".karoo.json"))).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
        // the keychain outlives the app: a pairing without its memory is from before the app was deleted
        if known == nil { try? store.save(nil) }
        memory = known ?? Memory()
        // half files nobody came back for
        for part in KarooSync.parts(in: folder) {
            let changed = (try? part.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if changed.timeIntervalSinceNow < -86_400 { try? FileManager.default.removeItem(at: part) }
        }
    }

    public var pairing: Pairing? { store.load() }
    public var lastArrival: Date? { memory.lastArrival }
    /// The recordings that came from a Karoo, also those deleted here since.
    public var fromKaroo: Set<String> { Set(memory.taken.values) }

    // MARK: By itself

    /** From now on, new recordings come by themselves (if paired). */
    public func start() {
        guard loop == nil, taking == nil, let pairing = store.load() else { return }
        refused = []
        quietUntil = Date(timeIntervalSinceNow: patience)
        loop = Task {
            let finder = Finder(pairing.serviceName)
            let (moments, moment) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
            finder.onFound = { moment.yield() }
            let clock = Task { [interval] in
                while !Task.isCancelled { moment.yield(); try? await Task.sleep(for: .seconds(interval)) }
            }
            await withTaskCancellationHandler {
                for await _ in moments where !Task.isCancelled {
                    while await !sync(finder), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(500)) }
                }
            } onCancel: { clock.cancel(); moment.finish() }
            finder.stop()
        }
    }

    /** At once, also in the middle of a file; the next [start] goes on from there. */
    public func stop() async {
        taking?.cancel()
        loop?.cancel()
        await loop?.value
        loop = nil
        _ = try? await taking?.value
    }

    /** False: the Karoo was not there, and it is too early to say so. */
    private func sync(_ finder: Finder) async -> Bool {
        guard var pairing = store.load() else { return true }
        do {
            let places = (finder.found.map { [KarooLink.Place.service($0)] } ?? []) + [.address(pairing.host, pairing.port)]
            let link = try await open(places, pairing)
            defer { link.close() }
            if let (host, port) = link.address, (host, port) != (pairing.host, pairing.port) {
                pairing.host = host
                pairing.port = port
                try? store.save(pairing)
            }
            try await fetchNew(link)
            onState(.upToDate)
        } catch is CancellationError {
            onState(.idle)
        } catch {
            let problem = error as? TransferError ?? .damaged
            if Task.isCancelled { onState(.idle) } else if (problem == .unreachable || problem == .interrupted) && Date() < quietUntil {
                onState(.idle)
                return false
            } else { onState(.failed(problem)) }
        }
        return true
    }

    private func open(_ places: [KarooLink.Place], _ pairing: Pairing) async throws -> KarooLink {
        var problem = TransferError.unreachable
        for place in places {
            do {
                return try await KarooLink.open(place, fingerprint: pairing.fingerprint, key: pairing.key, code: nil, name: name)
            } catch let e as TransferError {
                try Task.checkCancellation()
                if e == .denied || e == .noKey { throw e }
                problem = e
            }
        }
        throw problem
    }

    /** Everything finished that was never here. */
    private func fetchNew(_ link: KarooLink) async throws {
        let there = try await link.list()
        // half files of recordings that no longer exist
        let known = Set(there.map(\.sha256))
        for part in KarooSync.parts(in: folder) where !known.contains(String(part.lastPathComponent.dropFirst().dropLast(5))) {
            try? FileManager.default.removeItem(at: part)
        }
        func missing(_ r: KarooRecording) -> Bool { memory.taken[r.sha256] == nil && !refused.contains(r.sha256) }
        let count = there.filter(missing).count
        var number = 0
        for r in there {
            if missing(r) {
                number += 1
                do {
                    let id = try await fetch(r, link, number, count)
                    memory.lastArrival = Date()
                    remember()
                    onArrival(id)
                } catch is Unreadable { refused.insert(r.sha256) } // must not hold up the others
            }
            try await confirm(r, link)
        }
        if there.contains(where: { refused.contains($0.sha256) }) { throw TransferError.damaged }
    }

    // MARK: By QR code

    /** Pairs, or fetches the one recording, depending on what the QR code is for. */
    public func take(_ code: KarooCode) async throws -> Taken {
        await stop()
        let task = Task { try await self.follow(code) }
        taking = task
        defer { taking = nil }
        do {
            let taken = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            if case .recording = taken { attempt = nil } // this key has done its work
            onState(.idle)
            return taken
        } catch {
            onState(.idle) // whoever asked shows the error
            if let problem = error as? TransferError { karooLog.error("QR code: \(problem.rawValue, privacy: .public)") }
            throw error
        }
    }

    private func follow(_ code: KarooCode) async throws -> Taken {
        if attempt?.code != code {
            do { attempt = (code, try makeKey()) } catch {
                karooLog.error("phone key not made: \(errorKind(error), privacy: .public)")
                throw TransferError.noKey
            }
        }
        let key = attempt!.key
        onState(.connecting)
        var tries = 0
        while true {
            do {
                let link = try await KarooLink.open(.address(code.host, code.port), fingerprint: code.fingerprint, key: key, code: code.code, name: name)
                defer { link.close() }
                if code.kind == .pairing { return try await pair(code, key, link) }
                guard let r = try await link.list().first else { throw TransferError.gone }
                let id: String
                if let here = memory.taken[r.sha256], FileManager.default.fileExists(atPath: file(here).path) { id = here } else {
                    id = try await fetch(r, link)
                    onArrival(id)
                }
                // The page with the QR code waits for this answer. It is not remembered: the key was only for this one recording,
                // a paired Karoo hears it again from the paired iPhone.
                try? await link.received(r) // it is here either way
                return .recording(id)
            } catch is Unreadable {
                throw TransferError.damaged
            } catch TransferError.interrupted where tries < 3 {
                tries += 1
                try await Task.sleep(for: .milliseconds(500))
            } catch let e as TransferError where e == .unreachable && code.validUntil < Date() {
                throw TransferError.expired // by now the Karoo has closed the door
            }
        }
    }

    private func pair(_ code: KarooCode, _ key: PhoneKey, _ link: KarooLink) async throws -> Taken {
        do {
            try store.save(Pairing(since: Date(), key: key, fingerprint: code.fingerprint, host: code.host, port: code.port))
        } catch {
            karooLog.error("pairing not saved: \(errorKind(error), privacy: .public)")
            try? await link.unpair(reason: "not_saved") // or the Karoo would believe in a pairing this iPhone cannot keep
            throw TransferError.notSaved
        }
        memory.lastArrival = nil
        memory.confirmed = [] // a new pairing on the Karoo knows nothing yet
        remember()
        // said before anything is asked for: cancelling must not look as if nothing had happened
        onState(.paired)
        // paired is paired, also if the first fetching breaks off
        do { try await fetchNew(link) } catch { try Task.checkCancellation() }
        return .paired
    }

    /** Ends the pairing here first, then on the Karoo if it can be reached right now. */
    public func unpair() async throws {
        await stop()
        let pairing = store.load()
        try store.save(nil)
        KarooSync.parts(in: folder).forEach { try? FileManager.default.removeItem(at: $0) }
        memory.lastArrival = nil
        remember()
        onState(.idle)
        if let pairing,
           let link = try? await KarooLink.open(.address(pairing.host, pairing.port), fingerprint: pairing.fingerprint, key: pairing.key, code: nil, name: name, patience: 3) {
            try? await link.unpair()
            link.close()
        }
    }

    // MARK: One file

    /// The whole file has come, and it is not what the Karoo has announced, or no recording.
    private struct Unreadable: Error {}

    private func fetch(_ r: KarooRecording, _ link: KarooLink, _ number: Int = 1, _ count: Int = 1) async throws -> String {
        let files = FileManager.default
        // the app was ended between the last two steps below
        if try size(file(r.id)) == r.size, try sha256(file(r.id)) == r.sha256 { return try keep(r, r.id) }

        let part = folder.appendingPathComponent(".\(r.sha256).part")
        var done = try size(part) ?? 0
        if done > r.size { try files.removeItem(at: part); done = 0 }
        guard freeBytes() > r.size - done + (50 << 20) else { throw TransferError.noSpace }
        if done == 0 { try Data().write(to: part) }
        var arriving = Arriving(id: r.id, start: r.start, done: done, size: r.size, number: number, count: count)
        onState(.receiving(arriving))
        if done < r.size {
            let out = try FileHandle(forWritingTo: part)
            defer { try? out.close() }
            try out.seekToEnd()
            try await link.get(r, from: done) { piece in
                do { try out.write(contentsOf: piece) } catch { throw TransferError.noSpace }
                arriving.done += Int64(piece.count)
                onState(.receiving(arriving))
            }
            try out.synchronize()
        }
        do {
            guard try sha256(part) == r.sha256 else { throw TransferError.damaged }
            try check(part)
        } catch {
            try? files.removeItem(at: part) // from the start next time
            throw Unreadable()
        }
        var id = r.id
        var n = 2
        while files.fileExists(atPath: file(id).path) { id = "\(r.id)-\(n)"; n += 1 }
        // first what it was recorded with: sample data must never look like a real recording, not even for a moment
        if let source = r.source { try Data(source.utf8).write(to: folder.appendingPathComponent("\(id).journal.strap"), options: .atomic) }
        try files.moveItem(at: part, to: file(id))
        return try keep(r, id)
    }

    private func keep(_ r: KarooRecording, _ id: String) throws -> String {
        memory.taken[r.sha256] = id
        remember()
        return id
    }

    /** Only what is really here: whoever reads "on the iPhone" on the Karoo may delete it there. */
    private func confirm(_ r: KarooRecording, _ link: KarooLink) async throws {
        guard !memory.confirmed.contains(r.sha256), let id = memory.taken[r.sha256], FileManager.default.fileExists(atPath: file(id).path) else { return }
        try await link.received(r)
        memory.confirmed.insert(r.sha256)
        remember()
    }

    // MARK: Files

    private func file(_ id: String) -> URL { folder.appendingPathComponent("\(id).journal") }

    private static func parts(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "part" }
    }

    private func size(_ url: URL) throws -> Int64? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
    }

    private func sha256(_ url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let piece = try file.read(upToCount: 1 << 20), !piece.isEmpty { hash.update(data: piece) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func remember() {
        try? JSONEncoder().encode(memory).write(to: folder.appendingPathComponent(".karoo.json"), options: .atomic)
    }
}

/** Looks for the paired Karoo in the Wi-Fi (Bonjour): after it got another address, and as a sign that it is back. */
private final class Finder {
    private let browser: NWBrowser
    private let lock = NSLock()
    private var endpoint: NWEndpoint?
    var onFound: (() -> Void)?
    var found: NWEndpoint? { lock.withLock { endpoint } }

    init(_ name: String) {
        let parameters = NWParameters.tcp
        parameters.prohibitedInterfaceTypes = [.cellular]
        browser = NWBrowser(for: .bonjour(type: "_krsync._tcp", domain: "local."), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            let next = results.map(\.endpoint).first { if case let .service(n, _, _, _) = $0 { return n == name } else { return false } }
            let new = self.lock.withLock { () -> Bool in defer { self.endpoint = next }; return next != nil && self.endpoint == nil }
            if new { self.onFound?() }
        }
        browser.start(queue: .global())
    }

    func stop() { browser.cancel() }
}
