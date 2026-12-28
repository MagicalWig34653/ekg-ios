import CryptoKit
import Foundation
import Network

/** A finished recording on the Karoo, as it describes it. */
struct KarooRecording: Equatable {
    let id: String
    let size: Int64
    let sha256: String
    let start: Date?
    /// What it was recorded with.
    let source: String?

    /// More than 30 hours of recording are not from a Karoo.
    static let sizes: ClosedRange<Int64> = 1...(32 << 20)

    init?(_ o: [String: Any]) {
        guard let id = o["id"] as? String, id.range(of: #"\A[0-9]{8}-[0-9]{6}(-[0-9]{1,4})?\z"#, options: .regularExpression) != nil,
              let size = (o["size"] as? NSNumber)?.int64Value, KarooRecording.sizes.contains(size),
              let sha256 = o["sha256"] as? String, sha256.range(of: #"\A[0-9a-f]{64}\z"#, options: .regularExpression) != nil else { return nil }
        self.id = id
        self.size = size
        self.sha256 = sha256
        start = (o["start"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        let words = (o["source"] as? String)?.filter { $0.isLetter || $0.isNumber || " -_.()".contains($0) }.prefix(40).trimmingCharacters(in: .whitespaces)
        source = words?.isEmpty == false ? words : nil
    }
}

/**
 * One connection to the Karoo: TLS 1.3, the certificate has to be the one of the QR code, then this iPhone signs in with its
 * key. The messages are described in karoo/transfer, TransferServer.kt.
 */
final class KarooLink: @unchecked Sendable {
    enum Place {
        case address(String, UInt16)
        case service(NWEndpoint)
    }

    static let patience: TimeInterval = 8
    private static let maxMessage = 4 << 20
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "ekg.karoo")

    /** Where the Karoo really was; after Bonjour this is its new address. */
    private(set) var address: (host: String, port: UInt16)?

    private init(_ connection: NWConnection) { self.connection = connection }

    /** Connects, checks the Karoo and signs in. */
    static func open(_ place: Place, fingerprint: Data, key: PhoneKey, code: Data?, name: String, patience: TimeInterval = patience) async throws -> KarooLink {
        let pin = Pin(fingerprint)
        let endpoint: NWEndpoint
        switch place {
        case let .address(host, port): endpoint = .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)
        case let .service(found): endpoint = found
        }
        let link = KarooLink(NWConnection(to: endpoint, using: parameters(pin)))
        do {
            try await link.connect(pin, patience)
            // the Karoo only takes a signature for exactly this connection, this Karoo and this QR code
            guard let nonce = (try await link.read()["nonce"] as? String).flatMap({ Data(base64Encoded: $0) }), nonce.count == 32 else { throw TransferError.damaged }
            var hello: [String: Any] = ["name": name]
            do {
                hello["key"] = try key.publicKey().base64EncodedString()
                hello["signature"] = try key.sign(Data("ekg-transfer-1".utf8) + nonce + fingerprint + (code ?? Data())).base64EncodedString()
            } catch {
                karooLog.error("phone key unusable: \(errorKind(error), privacy: .public)")
                throw TransferError.noKey
            }
            hello["code"] = code?.base64EncodedString()
            _ = try await link.ask(hello)
            if case let .hostPort(host, port)? = link.connection.currentPath?.remoteEndpoint, case let .ipv4(ip) = host {
                link.address = (ip.rawValue.map(String.init).joined(separator: "."), port.rawValue)
            }
            return link
        } catch {
            link.close()
            throw error
        }
    }

    /// Called on the queue of the connection.
    private final class Pin: @unchecked Sendable {
        private let fingerprint: Data
        var refused = false
        init(_ fingerprint: Data) { self.fingerprint = fingerprint }

        func matches(_ trust: sec_trust_t) -> Bool {
            let chain = SecTrustCopyCertificateChain(sec_trust_copy_ref(trust).takeRetainedValue()) as? [SecCertificate]
            let matches = chain?.first.map { Data(SHA256.hash(data: SecCertificateCopyData($0) as Data)) == fingerprint } ?? false
            refused = !matches
            return matches
        }
    }

    private static func parameters(_ pin: Pin) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let o = tls.securityProtocolOptions
        sec_protocol_options_set_min_tls_protocol_version(o, .TLSv13)
        sec_protocol_options_set_max_tls_protocol_version(o, .TLSv13)
        // a resumed session would skip the look at the certificate
        sec_protocol_options_set_tls_resumption_enabled(o, false)
        sec_protocol_options_set_tls_tickets_enabled(o, false)
        sec_protocol_options_set_verify_block(o, { _, trust, done in done(pin.matches(trust)) }, .global())
        let p = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        p.prohibitedInterfaceTypes = [.cellular]
        p.preferNoProxies = true
        return p
    }

    /// Resumes once; only touched on the queue of the connection.
    private final class Answer: @unchecked Sendable {
        private var waiting: CheckedContinuation<Void, Error>?
        init(_ waiting: CheckedContinuation<Void, Error>) { self.waiting = waiting }

        func give(_ error: Error?) {
            if let error { waiting?.resume(throwing: error) } else { waiting?.resume() }
            waiting = nil
        }
    }

    private func connect(_ pin: Pin, _ patience: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { c in
            let answer = Answer(c)
            connection.stateUpdateHandler = { [self] state in
                switch state {
                case .ready: answer.give(nil)
                case .failed, .cancelled: answer.give(problem(pin))
                case .waiting:
                    // It would wait for a better network forever; a refused connection means nobody is there. Only while iOS asks
                    // whether EKG may use the local network it looks forbidden and then goes on.
                    let problem = problem(pin)
                    if problem != .localNetworkForbidden { answer.give(problem) }
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + patience) { [self] in answer.give(problem(pin)) }
        }
        connection.stateUpdateHandler = nil
    }

    private func problem(_ pin: Pin) -> TransferError {
        if pin.refused { return .anotherDevice }
        guard let path = connection.currentPath, path.status == .unsatisfied else { return .unreachable }
        return path.unsatisfiedReason == .localNetworkDenied ? .localNetworkForbidden : .noWifi
    }

    func close() { connection.forceCancel() }

    // MARK: Requests

    func list() async throws -> [KarooRecording] {
        guard let all = try await ask(["op": "list"])["recordings"] as? [[String: Any]] else { throw TransferError.damaged }
        return all.compactMap(KarooRecording.init)
    }

    /** The file from [offset] on, piece by piece. */
    func get(_ r: KarooRecording, from offset: Int64, piece: (Data) throws -> Void) async throws {
        let answer = try await ask(["op": "get", "id": r.id, "offset": offset])
        guard (answer["size"] as? NSNumber)?.int64Value == r.size, answer["sha256"] as? String == r.sha256 else { throw TransferError.damaged }
        var left = r.size - offset
        while left > 0 {
            try Task.checkCancellation()
            let data = try await receive(1, Int(min(left, 64 << 10)))
            try piece(data)
            left -= Int64(data.count)
        }
    }

    func received(_ r: KarooRecording) async throws { _ = try await ask(["op": "received", "id": r.id, "sha256": r.sha256]) }

    /// `reason` "not_saved": this iPhone cannot keep the pairing, and the Karoo says so.
    func unpair(reason: String? = nil) async throws {
        var request: [String: Any] = ["op": "unpair"]
        request["reason"] = reason
        _ = try await ask(request)
    }

    // MARK: Messages

    private func ask(_ request: [String: Any]) async throws -> [String: Any] {
        let body = try JSONSerialization.data(withJSONObject: request)
        try await send(withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body)
        let answer = try await read()
        switch answer["error"] as? String {
        case nil: return answer
        case "expired": throw TransferError.expired
        case "used": throw TransferError.used
        case "denied": throw TransferError.denied
        case "gone": throw TransferError.gone
        default: throw TransferError.damaged
        }
    }

    private func read() async throws -> [String: Any] {
        let size = try await receive(4, 4).reduce(0) { $0 << 8 | Int($1) }
        guard (2...KarooLink.maxMessage).contains(size) else { throw TransferError.damaged }
        let body = try await receive(size, size)
        guard let o = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { throw TransferError.damaged }
        return o
    }

    private func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if error != nil { c.resume(throwing: TransferError.interrupted) } else { c.resume() }
            })
        }
    }

    /// Between least and most bytes. A Karoo that falls silent for 20 s counts as lost.
    private func receive(_ least: Int, _ most: Int) async throws -> Data {
        let tooLong = DispatchWorkItem { [connection] in connection.forceCancel() }
        queue.asyncAfter(deadline: .now() + 20, execute: tooLong)
        defer { tooLong.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                connection.receive(minimumIncompleteLength: least, maximumLength: most) { data, _, _, _ in
                    if let data, data.count >= least { c.resume(returning: data) } else { c.resume(throwing: TransferError.interrupted) }
                }
            }
        } onCancel: { connection.forceCancel() }
    }
}
