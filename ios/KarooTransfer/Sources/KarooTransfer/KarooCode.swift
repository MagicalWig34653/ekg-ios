import os
import Foundation

/** Why nothing (more) came from the Karoo. Every case has its own words in the app. */
/// Only the kind of an error and never what it was about: nothing personal gets into the log.
let karooLog = Logger(subsystem: "de.linolaske.ekg", category: "karoo")
func errorKind(_ e: Error) -> String { "\((e as NSError).domain) \((e as NSError).code)" }

public enum TransferError: String, Error {
    /// The QR code belongs to something else.
    case notFromKaroo
    /// The QR code is from a newer Karoo app.
    case newerKaroo
    /// The five minutes are over.
    case expired
    /// Another phone was faster with this QR code.
    case used
    /// The Karoo does not know this iPhone (any more).
    case denied
    /// The recording is not there any more.
    case gone
    /// This iPhone has no Wi-Fi.
    case noWifi
    /// The iPhone's settings forbid EKG the local network.
    case localNetworkForbidden
    /// Nobody answers: another Wi-Fi, a guest Wi-Fi that keeps devices apart, or the app on the Karoo is closed.
    case unreachable
    /// Something answers that is not the Karoo of the QR code.
    case anotherDevice
    /// Connected, then lost. The next try goes on where this one stopped.
    case interrupted
    /// What arrived is not what the Karoo sent, or no recording.
    case damaged
    case noSpace
    /// The pairing worked, and this iPhone could not keep it.
    case notSaved
    /// This iPhone could not make or use its own key.
    case noKey
}

/** What the QR code on the screen of the Karoo says. The layout is described in karoo/transfer, QrCode.kt. */
public struct KarooCode: Equatable, Sendable {
    public enum Kind: UInt8, Sendable { case oneRecording = 1, pairing = 2 }

    public let kind: Kind
    public let host: String
    public let port: UInt16
    public let validUntil: Date
    let code: Data
    let fingerprint: Data

    public init(_ text: String) throws {
        guard text.hasPrefix("EKG1:") else {
            throw text.range(of: "^EKG[0-9]+:", options: .regularExpression) == nil ? TransferError.notFromKaroo : .newerKaroo
        }
        var base64 = text.dropFirst(5).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let b = Data(base64Encoded: base64).map([UInt8].init), b.count == 59, let kind = Kind(rawValue: b[0]),
              KarooCode.isLocal(b[1], b[2]) else { throw TransferError.notFromKaroo }
        self.kind = kind
        host = b[1...4].map(String.init).joined(separator: ".")
        port = UInt16(b[5]) << 8 | UInt16(b[6])
        guard port > 0 else { throw TransferError.notFromKaroo }
        validUntil = Date(timeIntervalSince1970: Double(b[7...10].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }))
        code = Data(b[11..<27])
        fingerprint = Data(b[27..<59])
    }

    /// Only addresses that never leave the own network: a forged QR code must not send the iPhone out into the internet.
    private static func isLocal(_ a: UInt8, _ b: UInt8) -> Bool {
        switch (a, b) {
        case (10, _), (192, 168), (172, 16...31), (169, 254), (100, 64...127), (127, _): return true
        default: return false
        }
    }
}
