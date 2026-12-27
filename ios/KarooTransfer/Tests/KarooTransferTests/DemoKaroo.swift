import Foundation

/**
 * Tells the demo Karoo (karoo/transfer, DemoKaroo.kt: the real server with sample data) what to do. Also used by the UI tests
 * in the simulator, which shares the network of the Mac.
 */
struct DemoKaroo {
    let port: UInt16

    @discardableResult
    func callAsFunction(_ command: String) throws -> String {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(s) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard connected == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        _ = Array((command + "\n").utf8).withUnsafeBytes { write(s, $0.baseAddress, $0.count) }
        var answer = [UInt8]()
        var byte = UInt8(0)
        while read(s, &byte, 1) == 1, byte != 10 { answer.append(byte) }
        let text = String(decoding: answer, as: UTF8.self)
        guard !text.isEmpty, text != "?", !text.hasPrefix("failed") else { throw NSError(domain: "DemoKaroo", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(command): \(text)"]) }
        return text
    }

    struct State: Decodable { let port: Int, paired: Bool, connections: Int, onPhone: [String], pieces: Int, service: String }

    func state() throws -> State { try JSONDecoder().decode(State.self, from: Data(try self("state").utf8)) }
}
