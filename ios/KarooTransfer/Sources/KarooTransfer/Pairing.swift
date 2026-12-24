import CryptoKit
import Foundation
import Security

/** The one Karoo this iPhone may come back to without a QR code. */
public struct Pairing: Codable, Equatable {
    public let since: Date
    let key: PhoneKey
    let fingerprint: Data
    /// Where it was last; Bonjour finds it again elsewhere.
    var host: String
    var port: UInt16

    /// The Bonjour name; to everybody else in the Wi-Fi it is random.
    var serviceName: String {
        SHA256.hash(data: Data("service".utf8) + fingerprint).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

public protocol PairingStore {
    func load() -> Pairing?
    /// nil removes it.
    func save(_ pairing: Pairing?) throws
}

/** In the keychain, only on this device, only while it is unlocked, in no backup. */
public struct KeychainPairing: PairingStore {
    private let query: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword, kSecAttrService: "karoo-pairing", kSecAttrAccount: "karoo",
        kSecUseDataProtectionKeychain: true,
    ]

    public init() {}

    public func load() -> Pairing? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Pairing.self, from: data)
    }

    public func save(_ pairing: Pairing?) throws {
        guard let pairing else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
            return
        }
        let values: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(pairing), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(values) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
}
