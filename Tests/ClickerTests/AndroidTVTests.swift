import Foundation
import Security
import Testing
@testable import Clicker

private func hex(_ string: String) -> Data {
    let cleaned = string.filter { !$0.isWhitespace }
    var data = Data()
    var index = cleaned.startIndex
    while index < cleaned.endIndex {
        let next = cleaned.index(index, offsetBy: 2)
        data.append(UInt8(cleaned[index..<next], radix: 16)!)
        index = next
    }
    return data
}

private func hexString(_ data: Data) -> String {
    data.map { String(format: "%02X", $0) }.joined()
}

// MARK: - Protobuf

struct ProtobufTests {
    @Test(arguments: [
        (UInt64(0), "00"),
        (UInt64(1), "01"),
        (UInt64(127), "7F"),
        (UInt64(128), "8001"),
        (UInt64(200), "C801"),
        (UInt64(300), "AC02"),
        (UInt64(16_384), "808001"),
        (UInt64.max, "FFFFFFFFFFFFFFFFFF01")
    ])
    func varintsRoundTrip(value: UInt64, expected: String) throws {
        let encoded = ProtoVarint.encode(value)
        #expect(hexString(encoded) == expected)
        var index = 0
        #expect(try ProtoVarint.decode(encoded, at: &index) == value)
        #expect(index == encoded.count)
    }

    @Test func truncatedVarintWaitsForMoreBytes() throws {
        var index = 0
        #expect(try ProtoVarint.decode(hex("C8"), at: &index) == nil)
        #expect(index == 0)
    }

    @Test func overlongVarintIsRejected() {
        var index = 0
        #expect(throws: ProtobufError.self) {
            _ = try ProtoVarint.decode(hex("FFFFFFFFFFFFFFFFFFFF01"), at: &index)
        }
    }

    @Test func negativeInt32IsSignExtended() throws {
        var writer = ProtoWriter()
        writer.int(1, -1)
        #expect(hexString(writer.data) == "08FFFFFFFFFFFFFFFFFF01")
        #expect(try ProtoMessage(writer.data).int32(1) == -1)
    }

    @Test func decodesNestedAndSkipsUnknownFields() throws {
        // field 1 varint 150, field 3 fixed32, field 2 { field 1 "hi" }
        let data = hex("089601 1D01000000 1204 0A026869")
        let message = try ProtoMessage(data)
        #expect(message.uint(1) == 150)
        #expect(try message.message(2)?.string(1) == "hi")
        #expect(message.uint(9) == nil)
    }

    @Test func truncatedMessageThrows() {
        #expect(throws: ProtobufError.truncated) {
            _ = try ProtoMessage(hex("1205 0A02"))
        }
    }

    @Test func frameBufferHandlesSplitsAnywhere() throws {
        let first = Data(repeating: 0xAB, count: 200)  // length 200 is the 2-byte varint C8 01
        let second = hex("5204 0813 1003")
        var stream = ProtoFrame.frame(first)
        stream.append(ProtoFrame.frame(second))

        for split in 0...stream.count {
            var buffer = ProtoFrameBuffer()
            var frames: [Data] = []
            buffer.append(stream.prefix(split))
            while let frame = try buffer.nextFrame() { frames.append(frame) }
            buffer.append(stream.dropFirst(split))
            while let frame = try buffer.nextFrame() { frames.append(frame) }
            #expect(frames == [first, second], "split at \(split)")
            #expect(buffer.bufferedByteCount == 0)
        }
    }

    @Test func absurdFrameLengthIsRejected() {
        var buffer = ProtoFrameBuffer()
        buffer.append(ProtoVarint.encode(UInt64(ProtoFrame.maximumLength + 1)))
        #expect(throws: ProtobufError.self) { _ = try buffer.nextFrame() }
    }
}

// MARK: - Pairing messages

struct PoloMessageTests {
    @Test func encodesPairingRequest() {
        let data = PoloMessages.pairingRequest(serviceName: "dev.yoinklabs.clicker", clientName: "Clicker")
        let expected = hex("0802 10C801 5220")
            + hex("0A15") + Data("dev.yoinklabs.clicker".utf8)
            + hex("1207") + Data("Clicker".utf8)
        #expect(data == expected)
        #expect(hexString(ProtoFrame.frame(data).prefix(1)) == "27")  // 39 bytes
    }

    @Test func encodesOptionsAndConfiguration() {
        // options (20): input_encodings { HEX, 6 }, preferred_role INPUT
        #expect(hexString(PoloMessages.options()) == "080210C801A201080A0408031006" + "1801")
        // configuration (30): encoding { HEX, 6 }, client_role INPUT
        #expect(hexString(PoloMessages.configuration()) == "080210C801F201080A0408031006" + "1001")
    }

    @Test func encodesSecret() {
        let secret = Data(repeating: 0x5A, count: 32)
        let expected = hex("0802 10C801 C20222 0A20") + secret
        #expect(PoloMessages.secret(secret) == expected)
    }

    @Test func decodesReplies() throws {
        let ack = try PoloMessages.parse(hex("0802 10C801 5A08 0A06") + Data("BRAVIA".utf8))
        #expect(ack == .init(status: 200, message: .pairingRequestAck(serverName: "BRAVIA")))
        #expect(try PoloMessages.parse(hex("0802 10C801 A20100")).message == .options)
        #expect(try PoloMessages.parse(hex("0802 10C801 FA0100")).message == .configurationAck)
        #expect(try PoloMessages.parse(hex("0802 10C801 CA02020A00")).message == .secretAck)

        let bad = try PoloMessages.parse(hex("0802 109203"))
        #expect(bad.status == 402)
        #expect(!bad.isOK)
    }
}

// MARK: - Remote messages

struct RemoteMessageTests {
    @Test func encodesKeyInject() {
        let data = RemoteMessages.keyInject(19)
        #expect(hexString(data) == "52040813" + "1003")
        #expect(hexString(ProtoFrame.frame(data)) == "065204081310" + "03")
        #expect(hexString(RemoteMessages.keyInject(164)) == "520508A4011003")
    }

    @Test func encodesPingResponseAndSetActive() {
        #expect(hexString(RemoteMessages.pingResponse(5)) == "4A020805")
        #expect(hexString(RemoteMessages.pingResponse(0)) == "4A00")
        #expect(hexString(RemoteMessages.setActive(features: AndroidTVFeatures(rawValue: 615))) == "120308E704")
    }

    @Test func encodesAppLink() {
        let link = "market://launch?id=com.netflix.ninja"
        #expect(AndroidTVKeyMap.appLink(for: "com.netflix.ninja") == link)
        #expect(AndroidTVKeyMap.appLink(for: "https://www.youtube.com") == "https://www.youtube.com")
        let expected = hex("D205") + Data([UInt8(link.utf8.count + 2), 0x0A, UInt8(link.utf8.count)]) + Data(link.utf8)
        #expect(RemoteMessages.appLink(link) == expected)
    }

    @Test func encodesConfigure() throws {
        let data = RemoteMessages.configure(
            features: [.key, .ime],
            model: "M",
            vendor: "V",
            packageName: "p",
            appVersion: "1"
        )
        // configure (1) { code1 6, device_info { "M", "V", 1, "1", "p", "1" } }
        #expect(hexString(data) == "0A15" + "0806" + "1211" + "0A014D" + "120156" + "1801" + "220131" + "2A0170" + "320131")
    }

    @Test func encodesImeBatchEdit() {
        let data = RemoteMessages.imeBatchEdit(imeCounter: 3, fieldCounter: 5, text: "hi")
        // batch_edit (21) { 3, 5, edit_info { insert 1, object { 2, 2, "hi" } } }
        #expect(hexString(data) == "AA0112" + "0803" + "1005" + "1A0C" + "0801" + "1208" + "0802" + "1002" + "1A026869")
    }

    @Test func decodesSampleFrames() throws {
        let deviceInfo = hex("0A06") + Data("BRAVIA".utf8)
            + hex("1204") + Data("Sony".utf8)
            + hex("1801") + hex("220131")
            + hex("3203") + Data("5.0".utf8)
        let configure = hex("0A1D 08EE04 1218") + deviceInfo
        var stream = ProtoFrame.frame(configure)
        stream.append(ProtoFrame.frame(hex("1200")))
        stream.append(ProtoFrame.frame(hex("4204 0807 1002")))
        stream.append(ProtoFrame.frame(hex("C20202 0801")))

        var buffer = ProtoFrameBuffer()
        buffer.append(stream)
        var messages: [RemoteMessages.Inbound] = []
        while let frame = try buffer.nextFrame() {
            messages.append(try RemoteMessages.parse(frame))
        }
        #expect(messages == [
            .configure(features: AndroidTVFeatures(rawValue: 622), model: "BRAVIA", vendor: "Sony", version: "5.0"),
            .setActive,
            .pingRequest(value: 7),
            .start(isOn: true)
        ])
    }

    @Test func decodesImeKeyInject() throws {
        let package = Data("com.netflix.ninja".utf8)
        let appInfo = hex("0803 6211") + package
        let frame = hex("A2011B 0A15") + appInfo + hex("1202 0805")
        #expect(try RemoteMessages.parse(frame) == .imeKeyInject(appPackage: "com.netflix.ninja", imeCounter: 3, fieldCounter: 5))
    }

    @Test func mapsKeysToAndroidKeyCodes() {
        #expect(AndroidTVKeyMap.keyCode(for: .up) == 19)
        #expect(AndroidTVKeyMap.keyCode(for: .select) == 23)
        #expect(AndroidTVKeyMap.keyCode(for: .digit(0)) == 7)
        #expect(AndroidTVKeyMap.keyCode(for: .digit(9)) == 16)
        #expect(AndroidTVKeyMap.keyCode(for: .digit(10)) == nil)
        #expect(AndroidTVKeyMap.keyCode(for: .color(.blue)) == 186)
        #expect(AndroidTVKeyMap.keyCode(for: .input) == 178)
        #expect(AndroidTVKeyMap.keyCode(for: .power) == 26)
        #expect(AndroidTVKeyMap.keyCode(for: .text("x")) == nil)
    }
}

// MARK: - Pairing secret

struct PairingSecretTests {
    @Test func validatesCodes() {
        #expect(AndroidTVPairingSecret.codeBytes("ECABCD") == [0xEC, 0xAB, 0xCD])
        #expect(AndroidTVPairingSecret.codeBytes("ecabcd") == [0xEC, 0xAB, 0xCD])
        #expect(AndroidTVPairingSecret.codeBytes(" EC AB CD ") == [0xEC, 0xAB, 0xCD])
        #expect(AndroidTVPairingSecret.codeBytes("ECABC") == nil)
        #expect(AndroidTVPairingSecret.codeBytes("ECABCDE") == nil)
        #expect(AndroidTVPairingSecret.codeBytes("GHIJKL") == nil)
        #expect(AndroidTVPairingSecret.codeBytes("") == nil)
    }

    @Test func stripsLeadingZerosFromComponents() {
        let components = RSAPublicComponents(modulus: hex("0000C10203"), exponent: hex("00010001"))
        #expect(components.modulus == hex("C10203"))
        #expect(components.exponent == hex("010001"))
    }

    /// Expected digest computed independently:
    /// `sha256(bytes.fromhex("C10203" "010001" "D40506" "010001" "ABCD"))`.
    @Test func computesSecretForSmallVector() throws {
        let client = RSAPublicComponents(modulus: hex("00C10203"), exponent: hex("010001"))
        let server = RSAPublicComponents(modulus: hex("D40506"), exponent: hex("00010001"))
        let secret = try AndroidTVPairingSecret.secret(client: client, server: server, code: "ECABCD")
        #expect(hexString(secret) == "EC8B1368EA1170D3A9F12B8EC8D7853B047D580F197C053F2A768DE2B2F62A18")
        #expect(AndroidTVPairingSecret.codeMatches(secret, code: "ECABCD"))
        #expect(AndroidTVPairingSecret.codeMatches(secret, code: "ecabcd"))
        #expect(!AndroidTVPairingSecret.codeMatches(secret, code: "EDABCD"))
    }

    /// 2048-bit sized keys passed as PKCS#1 DER, with the sign byte DER adds
    /// to a modulus whose top bit is set. Expected digest computed with
    /// Python's hashlib over the unpadded 256-byte moduli.
    @Test func computesSecretFromPKCS1Keys() throws {
        func pattern(first: UInt8, _ byte: (Int) -> Int) -> Data {
            var data = Data([first])
            for index in 1..<256 {
                data.append(UInt8(truncatingIfNeeded: byte(index)))
            }
            return data
        }
        let clientModulus = pattern(first: 0x80) { $0 * 13 }
        let serverModulus = pattern(first: 0xC0) { $0 * 31 + 5 }
        func pkcs1(_ modulus: Data) -> Data {
            hex("3082010A 02820101 00") + modulus + hex("0203010001")
        }
        let client = try RSAPublicComponents(pkcs1: pkcs1(clientModulus))
        let server = try RSAPublicComponents(pkcs1: pkcs1(serverModulus))
        #expect(client.modulus.count == 256)
        #expect(client.modulus == clientModulus)
        #expect(client.exponent == hex("010001"))

        let secret = try AndroidTVPairingSecret.secret(client: client, server: server, code: "521F2E")
        #expect(hexString(secret) == "52C29A643A669B5A8E062CD13AD325E941119AB182D9C6D24A08F2E72917AC86")
        #expect(AndroidTVPairingSecret.codeMatches(secret, code: "521F2E"))
    }

    @Test func rejectsMalformedPKCS1() {
        #expect(throws: AndroidTVPairingError.self) {
            _ = try RSAPublicComponents(pkcs1: hex("3005 0203010001"))
        }
        #expect(throws: AndroidTVPairingError.self) {
            _ = try RSAPublicComponents(pkcs1: hex("3082010A 0282"))
        }
    }
}

// MARK: - Certificate and identity

private func makeEphemeralKey() throws -> SecKey {
    let attributes: [String: Any] = [
        kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
        kSecAttrKeySizeInBits as String: 2048
    ]
    var error: Unmanaged<CFError>?
    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
        throw error!.takeRetainedValue() as Error
    }
    return key
}

struct CertificateTests {
    @Test func encodesDERPrimitives() {
        #expect(hexString(DER.length(5)) == "05")
        #expect(hexString(DER.length(0x80)) == "8180")
        #expect(hexString(DER.length(0x10A)) == "82010A")
        #expect(hexString(DER.integer(2)) == "020102")
        #expect(hexString(DER.unsignedInteger(hex("0080"))) == "02020080")
        #expect(hexString(DER.unsignedInteger(hex("000001"))) == "020101")
        #expect(hexString(DER.objectIdentifier([1, 2, 840, 113549, 1, 1, 11])) == "06092A864886F70D01010B")
        #expect(hexString(DER.objectIdentifier([2, 5, 4, 3])) == "0603550403")
        #expect(hexString(DER.time(Date(timeIntervalSince1970: 0))) == "170D" + hexString(Data("700101000000Z".utf8)))
        // 2050-01-01 00:00:00 UTC must use GeneralizedTime.
        #expect(hexString(DER.time(Date(timeIntervalSince1970: 2_524_608_000))) == "180F" + hexString(Data("20500101000000Z".utf8)))
    }

    @Test func buildsAParseableSelfSignedCertificate() throws {
        let key = try makeEphemeralKey()
        let certificate = try AndroidTVIdentity.makeCertificate(for: key)

        #expect(SecCertificateCopySubjectSummary(certificate) as String? == "Clicker")
        let der = SecCertificateCopyData(certificate) as Data
        #expect(der.first == 0x30)

        // The certificate carries our public key.
        let publicKey = try #require(SecKeyCopyPublicKey(key))
        let fromCertificate = try RSAPublicComponents(certificate: certificate)
        #expect(fromCertificate == (try RSAPublicComponents(publicKey: publicKey)))
        #expect(fromCertificate.modulus.count == 256)
        #expect(fromCertificate.exponent == hex("010001"))

        // Certificate ::= SEQUENCE { tbs, sha256WithRSA, BIT STRING }
        var outer = DERReader(der)
        var certificateBody = try outer.read(tag: 0x30)
        #expect(outer.isEmpty)
        let tbs = try certificateBody.read(tag: 0x30)
        let algorithm = try certificateBody.read(tag: 0x30)
        let signatureBits = try certificateBody.read(tag: 0x03)
        #expect(certificateBody.isEmpty)
        #expect(DER.sequence([algorithm.remaining]) == SelfSignedCertificate.sha256WithRSA)

        // The signature verifies over the TBS bytes.
        let signature = signatureBits.remaining.dropFirst()  // unused-bits byte
        #expect(signatureBits.remaining.first == 0)
        let tbsDER = DER.sequence([tbs.remaining])
        var error: Unmanaged<CFError>?
        let verified = SecKeyVerifySignature(
            publicKey,
            .rsaSignatureMessagePKCS1v15SHA256,
            tbsDER as CFData,
            Data(signature) as CFData,
            &error
        )
        #expect(verified)

        // TBS starts with [0] EXPLICIT version v3.
        var tbsReader = tbs
        let version = try tbsReader.read(tag: 0xA0)
        #expect(version.remaining == hex("020102"))
    }

    @Test func storesAKeychainIdentity() throws {
        let tag = "dev.yoinklabs.clicker.tests.androidtv.\(UUID().uuidString)"
        defer { AndroidTVIdentity.delete(tag: tag) }

        let first = try AndroidTVIdentity.loadOrCreate(tag: tag)
        var certificate: SecCertificate?
        #expect(SecIdentityCopyCertificate(first.identity, &certificate) == errSecSuccess)
        #expect((certificate.map { SecCertificateCopyData($0) as Data }) == first.certificateData)
        var privateKey: SecKey?
        #expect(SecIdentityCopyPrivateKey(first.identity, &privateKey) == errSecSuccess)
        #expect(privateKey != nil)

        let again = try AndroidTVIdentity.loadOrCreate(tag: tag)
        #expect(again.fingerprint == first.fingerprint)

        AndroidTVIdentity.delete(tag: tag)
        let fresh = try AndroidTVIdentity.loadOrCreate(tag: tag)
        #expect(fresh.fingerprint != first.fingerprint)
    }
}

// MARK: - Controller against a fake channel

final class FakeAndroidTVChannel: AndroidTVChannel, @unchecked Sendable {
    private let lock = NSLock()
    private var incoming: [Data] = []
    private var waiter: CheckedContinuation<Data, Error>?
    private var sentMessages: [Data] = []
    private var closed = false
    private var port: Int?
    private let openError: AndroidTVChannelError?
    private let peerKey: RSAPublicComponents?

    init(openError: AndroidTVChannelError? = nil, peerKey: RSAPublicComponents? = nil, replies: [Data] = []) {
        self.openError = openError
        self.peerKey = peerKey
        self.incoming = replies
    }

    var sent: [Data] { lock.withLock { sentMessages } }
    var openedPort: Int? { lock.withLock { port } }

    func open(host: String, port: Int, identity: AndroidTVIdentity) async throws {
        lock.withLock { self.port = port }
        if let openError { throw openError }
    }

    func peerPublicKey() -> RSAPublicComponents? { peerKey }

    func send(_ message: Data) async throws {
        try lock.withLock {
            if closed { throw AndroidTVChannelError.closed }
            sentMessages.append(message)
        }
    }

    func receive(timeout: Duration) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if !incoming.isEmpty {
                let data = incoming.removeFirst()
                lock.unlock()
                continuation.resume(returning: data)
            } else if closed {
                lock.unlock()
                continuation.resume(throwing: AndroidTVChannelError.closed)
            } else {
                waiter = continuation
                lock.unlock()
            }
        }
    }

    func enqueue(_ data: Data) {
        lock.lock()
        if let waiter {
            self.waiter = nil
            lock.unlock()
            waiter.resume(returning: data)
        } else {
            incoming.append(data)
            lock.unlock()
        }
    }

    func close() async {
        let waiter: CheckedContinuation<Data, Error>? = lock.withLock {
            closed = true
            let pending = self.waiter
            self.waiter = nil
            return pending
        }
        waiter?.resume(throwing: AndroidTVChannelError.closed)
    }
}

/// Hands out prepared channels in order.
final class FakeChannelQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var channels: [FakeAndroidTVChannel]

    init(_ channels: [FakeAndroidTVChannel]) {
        self.channels = channels
    }

    func next() -> any AndroidTVChannel {
        lock.withLock {
            channels.isEmpty ? FakeAndroidTVChannel(openError: .unreachable("No more fakes.")) : channels.removeFirst()
        }
    }
}

private enum Frames {
    static let configure = hex("0A05 08EE04 1200")  // code1 622
    static let setActive = hex("1200")
    static let start = hex("C20202 0801")
    static func ping(_ value: UInt8) -> Data { hex("4202 08") + Data([value]) }

    static let pairingAck = hex("0802 10C801 5A00")
    static let options = hex("0802 10C801 A20100")
    static let configurationAck = hex("0802 10C801 FA0100")
    static let secretAck = hex("0802 10C801 CA02020A00")
}

@MainActor
final class AndroidTVStateRecorder {
    var states: [TVConnectionState] = []
}

@MainActor
private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<300 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
}

@MainActor
@Suite(.serialized)
struct AndroidTVControllerTests {
    let tag = "dev.yoinklabs.clicker.tests.androidtv.controller"
    let device = TVDevice(
        id: UUID(),
        name: "Living Room",
        brand: .androidTV,
        host: "192.0.2.10",
        port: nil,
        model: nil,
        discovery: .manual,
        lastSeen: .now
    )

    private func makeStore() -> AndroidTVPairingStore {
        let suite = "dev.yoinklabs.clicker.tests.androidtv.\(UUID().uuidString)"
        return AndroidTVPairingStore(defaults: UserDefaults(suiteName: suite)!)
    }

    @Test func handshakesAnswersPingsAndSendsKeys() async throws {
        let identity = try AndroidTVIdentity.loadOrCreate(tag: tag)
        let store = makeStore()
        store.remember(device.id, fingerprint: identity.fingerprint)

        let remote = FakeAndroidTVChannel(replies: [Frames.configure, Frames.setActive, Frames.start])
        let queue = FakeChannelQueue([remote])
        let controller = AndroidTVController(
            device: device,
            channelFactory: { queue.next() },
            identityTag: tag,
            pairingStore: store
        )

        try await controller.connect()
        #expect(controller.state == .connected)
        #expect(remote.openedPort == 6466)

        // 622 ∩ Clicker's 615 = key | ime | power | volume | app link = 614
        let active = AndroidTVFeatures(rawValue: 614)
        #expect(remote.sent.count == 2)
        guard case .configure(let features, let model, let vendor, _) = try RemoteMessages.parse(remote.sent[0]) else {
            Issue.record("Expected a configure reply first")
            return
        }
        #expect(features == active)
        #expect(model == "iPhone")
        #expect(vendor == "Apple")
        #expect(remote.sent[1] == RemoteMessages.setActive(features: active))
        #expect(controller.supports(.text("x")))
        #expect(controller.supports(.launchApp("x")))

        try await controller.send(.up)
        #expect(remote.sent.last == hex("52040813 1003"))
        try await controller.send(.launchApp("com.netflix.ninja"))
        #expect(remote.sent.last == RemoteMessages.appLink("market://launch?id=com.netflix.ninja"))

        // Text needs an IME status from the TV first.
        await #expect(throws: TVControllerError.self) { try await controller.send(.text("hi")) }

        #expect(await controller.ping() == nil)
        remote.enqueue(Frames.ping(9))
        await waitUntil { remote.sent.last == RemoteMessages.pingResponse(9) }
        #expect(remote.sent.last == RemoteMessages.pingResponse(9))
        var latency: Duration?
        for _ in 0..<100 where latency == nil {
            latency = await controller.ping()
            if latency == nil { try? await Task.sleep(for: .milliseconds(10)) }
        }
        #expect(latency != nil)

        // IME status, then text uses its counters.
        let appInfo = hex("0803 6203") + Data("app".utf8)
        remote.enqueue(hex("A2010D 0A07") + appInfo + hex("1202 0805"))
        await waitUntil { controller.currentApp == "app" }
        try await controller.send(.text("hi"))
        #expect(remote.sent.last == RemoteMessages.imeBatchEdit(imeCounter: 3, fieldCounter: 5, text: "hi"))

        await controller.disconnect()
        #expect(controller.state == .disconnected)
        await #expect(throws: TVControllerError.notConnected) { try await controller.send(.up) }
    }

    @Test func pairsWithACodeThenConnects() async throws {
        let identity = try AndroidTVIdentity.loadOrCreate(tag: tag)
        let store = makeStore()
        let serverKey = RSAPublicComponents(modulus: hex("D40506"), exponent: hex("010001"))

        let pairing = FakeAndroidTVChannel(
            peerKey: serverKey,
            replies: [Frames.pairingAck, Frames.options, Frames.configurationAck, Frames.secretAck]
        )
        let remote = FakeAndroidTVChannel(replies: [Frames.configure, Frames.setActive, Frames.start])
        let queue = FakeChannelQueue([pairing, remote])
        let controller = AndroidTVController(
            device: device,
            channelFactory: { queue.next() },
            identityTag: tag,
            pairingStore: store
        )
        let recorder = AndroidTVStateRecorder()
        controller.onStateChange = { recorder.states.append($0) }

        let connecting = Task { try await controller.connect() }
        await waitUntil { controller.state == .awaitingCode }
        #expect(controller.state == .awaitingCode)
        #expect(pairing.openedPort == 6467)
        #expect(pairing.sent == [
            PoloMessages.pairingRequest(serviceName: "dev.yoinklabs.clicker", clientName: "Clicker"),
            PoloMessages.options(),
            PoloMessages.configuration()
        ])

        // Work out the code the TV would show for tail "ABCD".
        let probe = try AndroidTVPairingSecret.secret(client: identity.publicComponents, server: serverKey, code: "00ABCD")
        let code = String(format: "%02X", probe[0]) + "ABCD"
        let wrong = String(format: "%02X", probe[0] &+ 1) + "ABCD"

        await #expect(throws: TVControllerError.self) { try await controller.submitPairingCode(wrong) }
        await #expect(throws: TVControllerError.self) { try await controller.submitPairingCode("12") }
        #expect(controller.state == .awaitingCode)
        #expect(pairing.sent.count == 3)

        try await controller.submitPairingCode(code.lowercased())
        try await connecting.value
        #expect(controller.state == .connected)
        #expect(pairing.sent.last == PoloMessages.secret(probe))
        #expect(store.isPaired(device.id, fingerprint: identity.fingerprint))
        #expect(recorder.states.contains(.awaitingCode))
        #expect(remote.openedPort == 6466)

        await controller.disconnect()
    }

    @Test func certificateErrorAfterPairingGoesBackToPairing() async throws {
        let identity = try AndroidTVIdentity.loadOrCreate(tag: tag)
        let store = makeStore()
        store.remember(device.id, fingerprint: identity.fingerprint)

        let refused = FakeAndroidTVChannel(openError: .tls("TLS error -9825."))
        let pairing = FakeAndroidTVChannel(
            peerKey: identity.publicComponents,
            replies: [Frames.pairingAck, Frames.options, Frames.configurationAck]
        )
        let queue = FakeChannelQueue([refused, pairing])
        let controller = AndroidTVController(
            device: device,
            channelFactory: { queue.next() },
            identityTag: tag,
            pairingStore: store
        )

        let connecting = Task { try await controller.connect() }
        await waitUntil { controller.state == .awaitingCode }
        #expect(controller.state == .awaitingCode)
        #expect(refused.openedPort == 6466)
        #expect(pairing.openedPort == 6467)
        #expect(!store.isPaired(device.id, fingerprint: identity.fingerprint))

        await controller.disconnect()
        await #expect(throws: CancellationError.self) { try await connecting.value }
        #expect(controller.state == .disconnected)
    }

    @Test func unreachableTVFailsWithAMessage() async throws {
        let store = makeStore()
        let queue = FakeChannelQueue([FakeAndroidTVChannel(openError: .unreachable("Refused."))])
        let controller = AndroidTVController(
            device: device,
            channelFactory: { queue.next() },
            identityTag: tag,
            pairingStore: store
        )
        await #expect(throws: TVControllerError.self) { try await controller.connect() }
        guard case .failed(let message) = controller.state else {
            Issue.record("Expected a failed state, got \(controller.state)")
            return
        }
        #expect(message.contains("Living Room"))
    }
}
