import CryptoKit
import Foundation

/** The key this iPhone shows the Karoo who it is with. In the Secure Enclave where there is one: it cannot be read out. */
struct PhoneKey: Codable, Equatable {
    /// Secure Enclave: a handle only this device can use. Without one (simulator): the key itself.
    private let blob: Data
    private let inEnclave: Bool

    init(enclave: Bool = SecureEnclave.isAvailable) throws {
        inEnclave = enclave
        blob = enclave ? try SecureEnclave.P256.Signing.PrivateKey().dataRepresentation : P256.Signing.PrivateKey().rawRepresentation
    }

    /// X.509, 91 bytes.
    func publicKey() throws -> Data {
        inEnclave ? try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob).publicKey.derRepresentation
            : try P256.Signing.PrivateKey(rawRepresentation: blob).publicKey.derRepresentation
    }

    func sign(_ data: Data) throws -> Data {
        inEnclave ? try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob).signature(for: data).derRepresentation
            : try P256.Signing.PrivateKey(rawRepresentation: blob).signature(for: data).derRepresentation
    }
}
