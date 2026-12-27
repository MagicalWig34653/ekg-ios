import CryptoKit
import XCTest
@testable import KarooTransfer

/** The iPhone's side against the real server of the Karoo. Started by tools/transfer-test.sh. */
final class TransferTests: XCTestCase {
    private var java: Process!
    private var karoo: DemoKaroo!
    private var folder: URL!
    private var running: [KarooSync] = []

    override func setUpWithError() throws {
        let environment = ProcessInfo.processInfo.environment
        let classpath = try XCTUnwrap(environment["KAROO_CLASSPATH"], "run tools/transfer-test.sh")
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("transfer-\(UUID())")
        try FileManager.default.createDirectory(at: phoneFolder("phone"), withIntermediateDirectories: true)
        java = Process()
        java.executableURL = URL(fileURLWithPath: environment["JAVA_HOME"]! + "/bin/java")
        java.arguments = ["-cp", classpath, "ekg.transfer.DemoKarooKt", folder.appendingPathComponent("karoo").path]
        let out = Pipe()
        java.standardOutput = out
        try java.run()
        var line = ""
        while !line.hasSuffix("\n") { line += String(decoding: try XCTUnwrap(try out.fileHandleForReading.read(upToCount: 1)), as: UTF8.self) }
        karoo = DemoKaroo(port: try XCTUnwrap(UInt16(line.dropFirst("control ".count).dropLast())))
    }

    override func tearDown() async throws {
        for s in running { await s.stop() }
        java.terminate()
        try FileManager.default.removeItem(at: folder)
    }

    // MARK: An iPhone

    private final class Store: PairingStore {
        private let lock = NSLock()
        private var pairing: Pairing?
        func load() -> Pairing? { lock.withLock { pairing } }
        /// The keychain says no to a new pairing.
        var full = false
        func save(_ next: Pairing?) throws {
            if full && next != nil { throw NSError(domain: NSOSStatusErrorDomain, code: -34018) }
            lock.withLock { pairing = next }
        }
    }

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [KarooSync.State] = []
        var states: [KarooSync.State] { lock.withLock { all } }
        func add(_ s: KarooSync.State) { lock.withLock { all.append(s) } }
        var onReceiving: (() -> Void)?
    }

    private func phoneFolder(_ name: String) -> URL { folder.appendingPathComponent(name) }

    private func phone(_ name: String = "phone", store: PairingStore, seen: Seen = Seen(), interval: TimeInterval = 0.3, patience: TimeInterval = 0, free: Int64 = 1 << 40, readable: Bool = true) throws -> KarooSync {
        let dir = phoneFolder(name)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let s = KarooSync(folder: dir, store: store, name: name, interval: interval, patience: patience, freeBytes: { free }, check: { url in
            guard readable, try Data(contentsOf: url).starts(with: Data("EKGJ".utf8)) else { throw CocoaError(.fileReadCorruptFile) }
        }, onState: { seen.add($0); if case .receiving = $0 { seen.onReceiving?() } })
        running.append(s)
        return s
    }

    /// Names of all recordings on the iPhone.
    private func here(_ name: String = "phone") throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: phoneFolder(name).path).filter { $0.hasSuffix(".journal") }.map { String($0.dropLast(8)) }.sorted()
    }

    private func leftovers(_ name: String = "phone") throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: phoneFolder(name).path).filter { $0.hasSuffix(".part") }
    }

    private func same(_ id: String, _ name: String = "phone") throws -> Bool {
        try Data(contentsOf: phoneFolder(name).appendingPathComponent("\(id).journal")) == Data(contentsOf: folder.appendingPathComponent("karoo/\(id).journal"))
    }

    private func dns(_ name: String, _ port: String) throws -> Process {
        let dns = Process()
        dns.executableURL = URL(fileURLWithPath: "/usr/bin/dns-sd")
        dns.arguments = ["-lo", "-P", name, "_krsync._tcp", "local.", port, "demo-karoo.local.", "127.0.0.1"]
        dns.standardOutput = FileHandle.nullDevice
        try dns.run()
        return dns
    }

    private func eventually(_ what: String, _ check: () throws -> Bool, line: UInt = #line) async throws {
        for _ in 0..<100 { if try check() { return }; try await Task.sleep(for: .milliseconds(100)) }
        XCTFail("not reached: \(what)", line: line)
    }

    private func fails(_ expected: TransferError, line: UInt = #line, _ work: () async throws -> KarooSync.Taken) async {
        do { let t = try await work(); XCTFail("came through: \(t)", line: line) } catch { XCTAssertEqual(error as? TransferError, expected, "\(error)", line: line) }
    }

    /// Paired, and the page with the QR code on the Karoo is left.
    private func paired(_ store: Store, seen: Seen = Seen()) async throws -> KarooSync {
        let p = try phone(store: store, seen: seen)
        let taken = try await p.take(KarooCode(karoo("pair")))
        XCTAssertEqual(taken, .paired)
        try karoo("leave")
        return p
    }

    // MARK: Pairing

    func testPairedOnceThenNewRecordingsComeByThemselves() async throws {
        let first = try karoo("add")
        let store = Store()
        let p = try await paired(store)
        XCTAssertEqual(try here(), [first], "what is there already comes with the pairing")
        XCTAssertTrue(try same(first))
        XCTAssertEqual(try String(contentsOf: phoneFolder("phone").appendingPathComponent("\(first).journal.strap"), encoding: .utf8), "Beispieldaten")
        XCTAssertEqual(try karoo.state().onPhone, [first])

        await p.start()
        try karoo("ride on")
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(try here(), [first], "nothing comes during a recording on the Karoo")
        let second = try karoo("ride off")
        try await eventually("the new recording comes by itself") { try karoo.state().onPhone == [first, second] }
        XCTAssertEqual(try here(), [first, second])
        XCTAssertTrue(try same(second))
        let last = await p.lastArrival
        XCTAssertNotNil(last)

        // the app is started again
        await p.stop()
        let third = try karoo("add")
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(try here(), [first, second], "nothing runs while the app is closed")
        await (try phone(store: store)).start()
        try await eventually("it goes on after a new start") { try karoo.state().onPhone == [first, second, third] }
    }

    func testThePageHearsWhatIsOnItsWay() async throws {
        let first = try karoo("add"), second = try karoo("add 60")
        let store = Store(), seen = Seen()
        let p = try await paired(store, seen: seen)
        let arriving = seen.states.compactMap { state in if case let .receiving(a) = state { a } else { nil } }
        XCTAssertEqual(arriving.filter { $0.id == first }.map { [$0.number, $0.count] }.last, [1, 2])
        let last = try XCTUnwrap(arriving.last)
        XCTAssertEqual([last.number, last.count], [2, 2])
        XCTAssertEqual(last.id, second)
        XCTAssertEqual(last.done, last.size)
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "yyyyMMdd-HHmmss"
        XCTAssertEqual(try utc.string(from: XCTUnwrap(last.start)), second)

        XCTAssertFalse(seen.states.contains(.upToDate))
        let before = await p.lastArrival
        await p.start()
        try await eventually("everything is here") { seen.states.contains(.upToDate) }
        let from = await p.fromKaroo, after = await p.lastArrival
        XCTAssertEqual(from, [first, second])
        XCTAssertNotNil(before)
        XCTAssertEqual(after, before, "looking alone brings nothing")
    }

    func testTheQrCodeWorksForOnePhoneOnly() async throws {
        let code = try KarooCode(karoo("pair"))
        let a = Store(), b = Store()
        _ = try await phone(store: a).take(code)
        let other = try phone("other", store: b)
        await fails(.used) { try await other.take(code) }
        XCTAssertNil(b.load())
        XCTAssertNotNil(a.load())
    }

    func testTheSamePhoneMayTryAgain() async throws {
        try karoo("add")
        let p = try phone(store: Store())
        let code = try KarooCode(karoo("pair"))
        for _ in 0..<2 {
            let taken = try await p.take(code)
            XCTAssertEqual(taken, .paired)
        }
    }

    /// The page says "paired" from here on, also if the Karoo never sends its list.
    func testPairedIsSaidBeforeAnythingIsFetched() async throws {
        try karoo("add")
        let seen = Seen()
        _ = try await paired(Store(), seen: seen)
        let paired = try XCTUnwrap(seen.states.firstIndex(of: .paired))
        XCTAssertLessThan(paired, try XCTUnwrap(seen.states.firstIndex { if case .receiving = $0 { true } else { false } }))
    }

    /// The app may be ended while the Karoo is told: the pairing has to be gone here before that.
    func testUnpairingIsDoneHereBeforeTheKarooIsAsked() async throws {
        let store = Store()
        let p = try await paired(store)
        var pairing = try XCTUnwrap(store.load())
        pairing.host = "10.255.255.1" // nobody answers there
        try store.save(pairing)
        let unpairing = Task { try await p.unpair() }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(store.load())
        try await unpairing.value
    }

    func testExpiredQrCode() async throws {
        let code = try KarooCode(karoo("pair 300"))
        try await Task.sleep(for: .milliseconds(1500))
        let store = Store()
        let p = try phone(store: store)
        await fails(.expired) { try await p.take(code) }
        XCTAssertNil(store.load())
        XCTAssertFalse(try karoo.state().paired)
    }

    func testAnotherDeviceAtTheSameAddressGetsNothing() async throws {
        try karoo("add")
        let code = try KarooCode(karoo("pair"))
        try karoo("impostor")
        let store = Store()
        let p = try phone(store: store)
        await fails(.anotherDevice) { try await p.take(code) }
        XCTAssertNil(store.load())
        XCTAssertEqual(try here(), [])
        XCTAssertEqual(try karoo.state().connections, 0, "the iPhone hangs up before it says who it is")
    }

    func testAPhoneWithAnotherKeyIsTurnedAway() async throws {
        try karoo("add")
        let store = Store()
        _ = try await paired(store)
        let known = try XCTUnwrap(store.load())
        let stolen = Store()
        try stolen.save(Pairing(since: Date(), key: try PhoneKey(), fingerprint: known.fingerprint, host: known.host, port: known.port))
        let seen = Seen()
        _ = try FileManager.default.createDirectory(at: phoneFolder("thief"), withIntermediateDirectories: true)
        try Data("{\"taken\":{},\"confirmed\":[]}".utf8).write(to: phoneFolder("thief").appendingPathComponent(".karoo.json"))
        await (try phone("thief", store: stolen, seen: seen)).start()
        try await eventually("denied") { seen.states.contains(.failed(.denied)) }
        XCTAssertEqual(try here("thief"), [])
    }

    func testUnpairingFromEitherSide() async throws {
        let store = Store()
        let p = try await paired(store)
        try await p.unpair()
        XCTAssertNil(store.load())
        XCTAssertFalse(try karoo.state().paired, "the Karoo hears of it")

        let seen = Seen()
        let again = try await paired(store, seen: seen)
        try karoo("unpair")
        await again.start()
        try await eventually("the Karoo is not there any more") { seen.states.contains(.failed(.unreachable)) }
    }

    func testThePairingIsGoneAfterTheAppWasDeleted() async throws {
        let store = Store()
        _ = try await paired(store)
        _ = try phone("fresh", store: store)
        XCTAssertNil(store.load())
    }

    // MARK: Right after pairing

    private func said(_ seen: Seen) -> [KarooSync.State] { seen.states.filter { if case .failed = $0 { true } else { false } } }

    /// The Karoo is not there for a moment: with the interval of the app, nothing is said and nobody waits 20 seconds.
    func testAShortGapRightAfterPairingIsNotSaid() async throws {
        let store = Store(), seen = Seen()
        let p = try phone(store: store, seen: seen, interval: 20, patience: 8)
        let taken = try await p.take(KarooCode(karoo("pair"))) // nothing to fetch yet
        XCTAssertEqual(taken, .paired)
        try karoo("ride on") // nobody answers
        await p.start()
        try await Task.sleep(for: .seconds(1.5))
        let id = try karoo("ride off")
        for _ in 0..<50 where try karoo.state().onPhone != [id] { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(try karoo.state().onPhone, [id], "within a few seconds, not with the next interval")
        XCTAssertEqual(said(seen), [])
    }

    /// The old port is taken and Bonjour needs a moment to tell the new one.
    func testATakenPortIsNotSaidWhileBonjourIsOnItsWay() async throws {
        let store = Store(), seen = Seen()
        let p = try phone(store: store, seen: seen, interval: 20, patience: 8)
        _ = try await p.take(KarooCode(karoo("pair")))
        try karoo("leave")
        let port = try karoo("move")
        await p.start()
        try await Task.sleep(for: .seconds(1.5))
        let bonjour = try dns(store.load()!.serviceName, port)
        defer { bonjour.terminate() }
        try await eventually("there") { seen.states.contains(.upToDate) }
        XCTAssertEqual(said(seen), [])
    }

    func testAKarooThatStaysAwayIsReportedAfterAWhile() async throws {
        let store = Store(), seen = Seen()
        let p = try phone(store: store, seen: seen, interval: 20, patience: 2)
        _ = try await p.take(KarooCode(karoo("pair")))
        try karoo("ride on")
        await p.start()
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(said(seen), [])
        try await eventually("said") { !said(seen).isEmpty }
        XCTAssertEqual(said(seen).first, .failed(.unreachable))
    }

    // MARK: What only a real device gets wrong

    func testAPairingThatCannotBeKeptIsSaidAndEndedOnBothSides() async throws {
        let store = Store()
        store.full = true
        let p = try phone(store: store)
        await fails(.notSaved) { try await p.take(KarooCode(karoo("pair"))) }
        XCTAssertNil(store.load())
        XCTAssertFalse(try karoo.state().paired, "the Karoo hears of it")
    }

    func testAKeyThatCannotBeMadeOrUsedIsSaid() async throws {
        let p = try phone(store: Store())
        await p.setKeys { throw NSError(domain: "CryptoTokenKit", code: -3) }
        await fails(.noKey) { try await p.take(KarooCode(karoo("pair"))) }
        // made, and then it cannot sign
        let broken = try JSONDecoder().decode(PhoneKey.self, from: Data(#"{"blob":"AAAA","inEnclave":false}"#.utf8))
        await p.setKeys { broken }
        await fails(.noKey) { try await p.take(KarooCode(karoo("pair"))) }
        XCTAssertFalse(try karoo.state().paired)
    }

    // MARK: While it waits

    /// The Karoo is back and has nothing new: it is said that all is there, not that it waits.
    func testBackWithNothingNewIsUpToDate() async throws {
        let store = Store(), seen = Seen()
        let p = try phone(store: store, seen: seen)
        _ = try await p.take(KarooCode(karoo("pair")))
        try karoo("leave")
        let real = try XCTUnwrap(store.load())
        var away = real
        away.port = 1
        try store.save(away)
        await p.start()
        try await eventually("waiting") { seen.states.last == .failed(.unreachable) }
        await p.stop()
        try store.save(real)
        await p.start()
        try await eventually("back") { seen.states.last == .upToDate }
        XCTAssertEqual(try here(), [])
    }

    func testUnpairingWhileItWaitsEndsTheWaiting() async throws {
        let store = Store(), seen = Seen()
        let p = try phone(store: store, seen: seen)
        _ = try await p.take(KarooCode(karoo("pair")))
        try karoo("ride on")
        await p.start()
        try await eventually("waiting") { seen.states.last == .failed(.unreachable) }
        try await p.unpair()
        XCTAssertEqual(seen.states.last, .idle)
        let said = seen.states.count
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(seen.states.count, said, "nothing waits any more")
    }

    // MARK: One recording

    func testOneRecordingByQrCode() async throws {
        let ids = try (0..<3).map { _ in try karoo("add") }
        let store = Store()
        let p = try phone(store: store)
        let code = try KarooCode(karoo("one \(ids[1])"))
        let taken = try await p.take(code)
        XCTAssertEqual(taken, .recording(ids[1]))
        XCTAssertEqual(try here(), [ids[1]])
        XCTAssertTrue(try same(ids[1]))
        XCTAssertEqual(try karoo.state().onPhone, [ids[1]])
        XCTAssertNil(store.load(), "one recording is no pairing")
        await fails(.unreachable) { try await p.take(code) }

        // once more: nothing is doubled, and the Karoo hears that it is there
        let again = try await p.take(KarooCode(karoo("one \(ids[1])")))
        XCTAssertEqual(again, .recording(ids[1]))
        XCTAssertEqual(try here(), [ids[1]])
        // deleted on the iPhone and asked for again
        try FileManager.default.removeItem(at: phoneFolder("phone").appendingPathComponent("\(ids[1]).journal"))
        _ = try await p.take(KarooCode(karoo("one \(ids[1])")))
        XCTAssertEqual(try here(), [ids[1]])
    }

    // MARK: Interruptions

    func testALostConnectionGoesOnWhereItStopped() async throws {
        let id = try karoo("add 60") // some 480 KB in pieces of 32 KB
        let p = try phone(store: Store())
        let code = try KarooCode(karoo("one \(id)"))
        try karoo("drop 9")
        let taken = try await p.take(code)
        XCTAssertEqual(taken, .recording(id))
        XCTAssertTrue(try same(id))
        let state = try karoo.state()
        XCTAssertEqual(state.connections, 2)
        XCTAssertLessThan(state.pieces, 20, "from the start it would be more")
        XCTAssertEqual(try leftovers(), [])
    }

    func testTheAppEndedInTheMiddle() async throws {
        let store = Store()
        let seen = Seen()
        let p = try await paired(store, seen: seen)
        let id = try karoo("add 60")
        try karoo("drop 9")
        await p.start()
        try await eventually("lost") { seen.states.contains(.failed(.interrupted)) }
        await p.stop()
        let pieces = try karoo.state().pieces
        await (try phone(store: store)).start()
        try await eventually("goes on") { try karoo.state().onPhone == [id] }
        XCTAssertTrue(try same(id))
        XCTAssertLessThan(try karoo.state().pieces - pieces, 14)
    }

    func testStopEndsItAtOnce() async throws {
        let store = Store()
        let seen = Seen()
        let p = try await paired(store, seen: seen)
        let id = try karoo("add 2000") // 16 MB
        let begun = expectation(description: "begun")
        begun.assertForOverFulfill = false
        seen.onReceiving = { begun.fulfill() }
        await p.start()
        await fulfillment(of: [begun], timeout: 10)
        await p.stop() // a recording on the iPhone begins
        XCTAssertEqual(try here(), [])
        XCTAssertEqual(try leftovers().count, 1)
        let connections = try karoo.state().connections
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(try karoo.state().connections, connections)
        await p.start()
        try await eventually("goes on") { try karoo.state().onPhone == [id] }
        XCTAssertTrue(try same(id))
    }

    // MARK: No duplicates, nothing broken

    func testNothingComesTwice() async throws {
        let first = try karoo("add"), second = try karoo("add")
        let store = Store()
        let p = try await paired(store)
        await p.start()
        try await Task.sleep(for: .seconds(1.5))
        XCTAssertEqual(try here(), [first, second])
        // deleted by the person: does not come back
        try FileManager.default.removeItem(at: phoneFolder("phone").appendingPathComponent("\(first).journal"))
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(try here(), [second])
        // paired anew, and the app was ended before it could remember the second one
        await p.stop()
        let file = phoneFolder("phone").appendingPathComponent(".karoo.json")
        try Data("{\"taken\":{},\"confirmed\":[]}".utf8).write(to: file)
        try FileManager.default.copyItem(at: folder.appendingPathComponent("karoo/\(first).journal"), to: phoneFolder("phone").appendingPathComponent("\(first).journal"))
        let before = try karoo.state().pieces
        _ = try await phone(store: store).take(KarooCode(karoo("pair")))
        XCTAssertEqual(try here(), [first, second])
        XCTAssertEqual(try karoo.state().pieces, before)
    }

    func testARecordingOfTheIPhoneWithTheSameNameStays() async throws {
        let id = try karoo("add")
        try Data("mine".utf8).write(to: phoneFolder("phone").appendingPathComponent("\(id).journal"))
        _ = try await paired(Store())
        XCTAssertEqual(try here(), [id, "\(id)-2"])
        XCTAssertEqual(try Data(contentsOf: phoneFolder("phone").appendingPathComponent("\(id).journal")), Data("mine".utf8))
    }

    func testAWrongByteIsNoticed() async throws {
        let id = try karoo("add")
        try karoo("spoil \(id)")
        let p = try phone(store: Store())
        await fails(.damaged) { try await p.take(KarooCode(self.karoo("one \(id)"))) }
        XCTAssertEqual(try here(), [])
        XCTAssertEqual(try leftovers(), [])
        XCTAssertEqual(try karoo.state().onPhone, [])
    }

    func testOnlyWhatTheAppCanReadStays() async throws {
        let id = try karoo("add")
        let p = try phone(store: Store(), readable: false)
        await fails(.damaged) { try await p.take(KarooCode(self.karoo("one \(id)"))) }
        XCTAssertEqual(try here(), [])
        XCTAssertEqual(try karoo.state().onPhone, [])
    }

    func testOneThatCannotBeReadDoesNotHoldUpTheOthers() async throws {
        let bad = try karoo("add")
        try karoo("spoil \(bad)")
        let good = try karoo("add")
        let store = Store(), seen = Seen()
        let p = try await paired(store, seen: seen)
        XCTAssertEqual(try here(), [good])
        XCTAssertEqual(try karoo.state().onPhone, [good])
        await p.start()
        try await eventually("said") { seen.states.contains(.failed(.damaged)) }
        let pieces = try karoo.state().pieces
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(try karoo.state().pieces, pieces, "not again every time")
        let last = try karoo("add")
        try await eventually("a new one comes") { try karoo.state().onPhone == [good, last] }
    }

    func testDeletedBeforeTheKarooHeardOfIt() async throws {
        let store = Store()
        await (try await paired(store)).stop()
        let id = try karoo("add")
        let sum = SHA256.hash(data: try Data(contentsOf: folder.appendingPathComponent("karoo/\(id).journal"))).map { String(format: "%02x", $0) }.joined()
        try Data("{\"taken\":{\"\(sum)\":\"\(id)\"},\"confirmed\":[]}".utf8).write(to: phoneFolder("phone").appendingPathComponent(".karoo.json"))
        let before = try karoo.state().connections
        await (try phone(store: store)).start()
        try await eventually("asked again and again") { try karoo.state().connections > before + 1 }
        XCTAssertEqual(try karoo.state().onPhone, [], "it is not here")
        XCTAssertEqual(try here(), [], "and does not come back")
    }

    func testTheKarooKnowsWhatThePairedIPhoneHas() async throws {
        let first = try karoo("add")
        let store = Store()
        let p = try phone(store: store)
        _ = try await p.take(KarooCode(karoo("one \(first)")))
        XCTAssertEqual(try karoo.state().onPhone, [first])
        let pieces = try karoo.state().pieces
        _ = try await p.take(KarooCode(karoo("pair")))
        XCTAssertEqual(try karoo.state().onPhone, [first], "said again as the paired one")
        XCTAssertEqual(try karoo.state().pieces, pieces, "but not fetched again")

        // somebody else gets one by QR code: that says nothing about the paired iPhone
        let second = try karoo("add")
        _ = try await phone("friend", store: Store()).take(KarooCode(karoo("one \(second)")))
        XCTAssertEqual(try here("friend"), [second])
        XCTAssertEqual(try karoo.state().onPhone, [first])
        // the paired one gets one by QR code
        let third = try karoo("add")
        _ = try await p.take(KarooCode(karoo("one \(third)")))
        try karoo("leave")
        await p.start()
        try await eventually("all of them") { try karoo.state().onPhone.sorted() == [first, second, third] }
        XCTAssertEqual(try here(), [first, second, third])
    }

    // MARK: Something else behind the QR code

    func testWhatDoesNotKeepToTheProtocolGetsNowhere() async throws {
        let expected: [(String, TransferError)] = [
            ("old", .unreachable), ("huge", .damaged), ("negative", .damaged), ("noise", .damaged), ("deep", .damaged), ("array", .damaged), ("short", .damaged),
            ("number", .damaged), ("path", .gone), ("endless", .gone), ("other", .damaged),
        ]
        for (what, error) in expected {
            let connections = try karoo.state().connections
            let store = Store()
            let p = try phone(store: store)
            await fails(error) { try await p.take(KarooCode(self.karoo("babble \(what)"))) }
            XCTAssertEqual(try here(), [], what)
            XCTAssertNil(store.load(), what)
            if what == "old" { XCTAssertEqual(try karoo.state().connections, connections, "the iPhone does not say who it is") }
        }
    }

    func testNoSpace() async throws {
        let id = try karoo("add")
        let p = try phone(store: Store(), free: 1000)
        await fails(.noSpace) { try await p.take(KarooCode(self.karoo("one \(id)"))) }
        XCTAssertEqual(try here(), [])
    }

    // MARK: Another address

    func testFoundAgainByBonjourAtAnotherPort() async throws {
        let store = Store()
        let p = try await paired(store)
        let id = try karoo("add")
        let port = try karoo("move")
        let bonjour = try dns(store.load()!.serviceName, port)
        defer { bonjour.terminate() }
        XCTAssertEqual(try karoo.state().service, store.load()!.serviceName)
        await p.start()
        try await eventually("found") { store.load().map { String($0.port) } == port }
        try await eventually("arrived") { try karoo.state().onPhone == [id] }
    }

    // MARK: What the QR code says

    func testQrCodes() throws {
        let text = try karoo("pair")
        let code = try KarooCode(text)
        XCTAssertEqual(code.kind, .pairing)
        XCTAssertEqual(code.host, "127.0.0.1")
        XCTAssertEqual(code.validUntil.timeIntervalSinceNow, 300, accuracy: 5)
        for wrong in ["", "https://example.com", "EKG1:", "EKG1:abc", String(text.dropLast()), text + "AAAA"] {
            XCTAssertThrowsError(try KarooCode(wrong), wrong) { XCTAssertEqual($0 as? TransferError, .notFromKaroo) }
        }
        XCTAssertThrowsError(try KarooCode("EKG2:abc")) { XCTAssertEqual($0 as? TransferError, .newerKaroo) }
        // 8.8.8.8 instead of 127.0.0.1
        var b = [UInt8](Data(base64Encoded: String(text.dropFirst(5)).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") + "=")!)
        b.replaceSubrange(1...4, with: [8, 8, 8, 8])
        XCTAssertThrowsError(try KarooCode("EKG1:" + Data(b).base64EncodedString())) { XCTAssertEqual($0 as? TransferError, .notFromKaroo) }
    }

    func testOnlySoundEntriesOfTheListCount() {
        let good: [String: Any] = ["id": "20261224-101112", "size": 100, "sha256": String(repeating: "a", count: 64), "source": "Polar\u{202E} H10\n"]
        XCTAssertEqual(KarooRecording(good)?.source, "Polar H10")
        for (key, value) in [("id", "../../x"), ("id", "20261224-101112/../a"), ("id", "20261224-101112\n"), ("size", 33 << 20), ("size", 0), ("size", 1 << 40), ("sha256", "../x"), ("id", 5)] as [(String, Any)] {
            XCTAssertNil(KarooRecording(good.merging([key: value]) { $1 }), "\(key) \(value)")
        }
    }
}
