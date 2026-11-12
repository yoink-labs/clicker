import Foundation
import Testing
@testable import Clicker

struct ADBMessageTests {
    @Test func roundTripsAnOpenPacket() {
        let message = ADBMessage(
            command: .open,
            arg0: 7,
            arg1: 0,
            payload: Data("shell:input keyevent 23\0".utf8)
        )
        #expect(ADBMessage.decode(message.encoded) == message)
    }

    @Test func checksumIsTheByteSum() {
        #expect(ADBMessage.checksum(Data([1, 2, 3])) == 6)
        #expect(ADBMessage.checksum(Data()) == 0)
    }

    @Test func rejectsATamperedMagic() {
        let message = ADBMessage(command: .cnxn, arg0: 1, arg1: 2, payload: Data())
        var bytes = message.encoded
        bytes[0] ^= 0xFF
        #expect(ADBMessage.decode(bytes) == nil)
    }
}

struct ADBKeyTests {
    @Test func buildsTheAndroidPublicKeyBlob() throws {
        let key = try ADBKey.loadOrCreate()
        let blob = key.publicKey.blob
        #expect(blob.count == 524)
        #expect(blob.uint32(at: 0) == 64)
        #expect(blob.uint32(at: 520) == 65537)
        #expect(key.publicKey.base64.count > 600)
        #expect(String(decoding: key.publicKey.wire, as: UTF8.self).hasSuffix(" clicker@iphone\u{0}"))
    }

    @Test func signsATokenWithTheStoredKey() throws {
        let key = try ADBKey.loadOrCreate()
        let signature = try key.sign(Data(repeating: 0xA5, count: 20))
        #expect(signature.count == 256)
    }
}

actor FakeADBTransport: ADBTransport {
    private var incoming: [Data] = []
    private var sent: [Data] = []

    func open(host: String, port: Int) async throws {}
    func close() async {}

    func send(_ data: Data) async throws {
        sent.append(data)
    }

    func receive(timeout: Duration) async throws -> Data {
        guard !incoming.isEmpty else {
            throw ADBError.timedOut
        }
        return incoming.removeFirst()
    }

    func enqueue(_ message: ADBMessage) {
        incoming.append(message.encoded)
    }

    func sentMessages() -> [ADBMessage] {
        sent.compactMap(ADBMessage.decode)
    }
}

@MainActor
final class ADBStateRecorder: @unchecked Sendable {
    var states: [TVConnectionState] = []
}

@MainActor
struct ADBClientTests {
    @Test func connectsAfterCNXN() async throws {
        let transport = FakeADBTransport()
        await transport.enqueue(ADBMessage(
            command: .cnxn,
            arg0: ADBMessage.version,
            arg1: ADBMessage.maxPayload,
            payload: Data()
        ))
        let client = ADBClient(transport: transport, key: try ADBKey.loadOrCreate())
        let recorder = ADBStateRecorder()
        await client.setStateHandler { recorder.states.append($0) }

        try await client.connect(host: "mock", port: 5555)

        #expect(recorder.states.contains(.connected))
        let sent = await transport.sentMessages()
        #expect(sent.first?.command == .cnxn)
    }

    @Test func signsTheTokenThenSendsThePublicKey() async throws {
        let token = Data(repeating: 0xAB, count: 20)
        let transport = FakeADBTransport()
        await transport.enqueue(ADBMessage(command: .auth, arg0: 1, arg1: 0, payload: token))
        await transport.enqueue(ADBMessage(command: .auth, arg0: 1, arg1: 0, payload: token))
        await transport.enqueue(ADBMessage(command: .cnxn, arg0: ADBMessage.version, arg1: ADBMessage.maxPayload, payload: Data()))
        let client = ADBClient(transport: transport, key: try ADBKey.loadOrCreate())
        let recorder = ADBStateRecorder()
        await client.setStateHandler { recorder.states.append($0) }

        try await client.connect(host: "mock", port: 5555)

        let sent = await transport.sentMessages()
        #expect(sent.contains { $0.command == .auth && $0.arg0 == 2 && $0.payload.count == 256 })
        #expect(sent.contains {
            $0.command == .auth
                && $0.arg0 == 3
                && String(decoding: $0.payload, as: UTF8.self).contains("clicker@iphone")
        })
        #expect(recorder.states.contains(.pairing))
        #expect(recorder.states.contains(.connected))
    }

    @Test func runsAShellStreamAndReturnsItsOutput() async throws {
        let transport = FakeADBTransport()
        await transport.enqueue(ADBMessage(command: .okay, arg0: 100, arg1: 1, payload: Data()))
        await transport.enqueue(ADBMessage(command: .wrte, arg0: 100, arg1: 1, payload: Data("ok\n".utf8)))
        await transport.enqueue(ADBMessage(command: .clse, arg0: 100, arg1: 1, payload: Data()))
        let client = ADBClient(transport: transport, key: try ADBKey.loadOrCreate())

        let output = try await client.shell("echo ok")

        #expect(output == "ok\n")
        let sent = await transport.sentMessages()
        #expect(sent.contains {
            $0.command == .open
                && String(decoding: $0.payload, as: UTF8.self) == "shell:echo ok\u{0}"
        })
    }
}

struct FireTVCommandMapperTests {
    @Test func mapsTheRemoteKeys() {
        #expect(FireTVCommandMapper.keyCode(for: .up) == 19)
        #expect(FireTVCommandMapper.keyCode(for: .down) == 20)
        #expect(FireTVCommandMapper.keyCode(for: .left) == 21)
        #expect(FireTVCommandMapper.keyCode(for: .right) == 22)
        #expect(FireTVCommandMapper.keyCode(for: .select) == 23)
        #expect(FireTVCommandMapper.keyCode(for: .back) == 4)
        #expect(FireTVCommandMapper.keyCode(for: .home) == 3)
        #expect(FireTVCommandMapper.keyCode(for: .power) == 26)
        #expect(FireTVCommandMapper.keyCode(for: .volumeUp) == 24)
        #expect(FireTVCommandMapper.keyCode(for: .mute) == 164)
    }

    @Test func escapesTextForInput() {
        #expect(FireTVCommandMapper.escapedText("hello world") == "'hello%sworld'")
        #expect(FireTVCommandMapper.escapedText("it's") == "'it'\\''s'")
        #expect(FireTVCommandMapper.escapedText("a&b") == "'a\\&b'")
    }

    @Test func buildsAMonkeyLaunch() {
        #expect(
            FireTVCommandMapper.launchCommand(package: "com.netflix.ninja")
                == "monkey -p com.netflix.ninja -c android.intent.category.LAUNCHER 1"
        )
    }
}

@MainActor
struct FireTVControllerTests {
    @Test func connectsAndSendsAKeyevent() async throws {
        let transport = FakeADBTransport()
        await transport.enqueue(ADBMessage(
            command: .cnxn,
            arg0: ADBMessage.version,
            arg1: ADBMessage.maxPayload,
            payload: Data()
        ))
        await transport.enqueue(ADBMessage(command: .okay, arg0: 100, arg1: 1, payload: Data()))
        await transport.enqueue(ADBMessage(command: .clse, arg0: 100, arg1: 1, payload: Data()))

        let device = TVDevice(
            id: UUID(),
            name: "Mock Fire TV",
            brand: .fireTV,
            host: "127.0.0.1",
            port: 5555,
            model: nil,
            discovery: .manual,
            lastSeen: .now
        )
        let controller = FireTVController(device: device) { transport }

        try await controller.connect()
        #expect(controller.state == .connected)

        try await controller.send(.select)

        let sent = await transport.sentMessages()
        #expect(sent.contains {
            $0.command == .open
                && String(decoding: $0.payload, as: UTF8.self) == "shell:input keyevent 23\u{0}"
        })
    }
}
