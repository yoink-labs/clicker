import Foundation
import Network
import os
import Testing
@testable import Clicker

// MARK: - Helpers

private func json(_ text: String) -> [String: Any] {
    DriverJSON.object(text) ?? [:]
}

private func testKeychain() -> DriverKeychain {
    DriverKeychain(service: "dev.yoinklabs.clicker.pairing.tests.\(UUID().uuidString)")
}

private func localTV(_ brand: TVBrand) -> TVDevice {
    TVDevice(
        id: UUID(),
        name: "Test \(brand.displayName)",
        brand: brand,
        host: "127.0.0.1",
        port: nil,
        model: nil,
        discovery: .manual,
        lastSeen: .now
    )
}

/// Nothing listens here, so the secure attempt fails fast.
private let closedPort = 1

/// An in-process WebSocket server standing in for a TV. `greeting` is sent
/// when a client connects; `reply` answers each text message.
final class FakeWebSocketTV: @unchecked Sendable {
    private let queue = DispatchQueue(label: "clicker.tests.fake-tv")
    private let listener: NWListener
    private let greeting: [String]
    private let reply: @Sendable (String, Int) -> [String]
    private var connections: [NWConnection] = []
    private var received: [String] = []

    init(greeting: [String] = [], reply: @escaping @Sendable (String, Int) -> [String] = { _, _ in [] }) throws {
        let parameters = NWParameters.tcp
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        listener = try NWListener(using: parameters, on: .any)
        self.greeting = greeting
        self.reply = reply
    }

    func start() async throws -> Int {
        let pending = OSAllocatedUnfairLock<CheckedContinuation<Int, any Error>?>(initialState: nil)
        return try await withCheckedThrowingContinuation { continuation in
            pending.withLock { $0 = continuation }
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    let port = Int(listener.port?.rawValue ?? 0)
                    pending.withLock { state in defer { state = nil }; return state }?.resume(returning: port)
                case .failed(let error):
                    pending.withLock { state in defer { state = nil }; return state }?.resume(throwing: error)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        queue.sync {
            connections.forEach { $0.cancel() }
            connections.removeAll()
        }
        listener.cancel()
    }

    func messages() -> [String] {
        queue.sync { received }
    }

    /// Polls until a message matches, for sends that don't wait for a reply.
    func waitFor(_ predicate: @Sendable (String) -> Bool) async -> Bool {
        for _ in 0..<100 {
            if messages().contains(where: predicate) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    private func accept(_ connection: NWConnection) {
        connections.append(connection)
        let index = connections.count
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, case .ready = state else { return }
            self.greeting.forEach { self.send($0, on: connection) }
        }
        connection.start(queue: queue)
        receive(on: connection, index: index)
    }

    private func receive(on connection: NWConnection, index: Int) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                let text = String(decoding: data, as: UTF8.self)
                self.received.append(text)
                self.reply(text, index).forEach { self.send($0, on: connection) }
            }
            if error == nil {
                self.receive(on: connection, index: index)
            }
        }
    }

    private func send(_ text: String, on connection: NWConnection) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "text", metadata: [metadata])
        connection.send(
            content: Data(text.utf8),
            contentContext: context,
            isComplete: true,
            completion: .contentProcessed { _ in }
        )
    }
}

// MARK: - Shared helpers

struct DriverSupportTests {
    @Test func keychainRoundTrips() {
        let keychain = testKeychain()
        let account = DriverKeychain.account(brand: .samsung, host: "10.0.0.5")
        #expect(keychain.string(for: account) == nil)
        #expect(keychain.set("first", for: account))
        #expect(keychain.set("second", for: account))
        #expect(keychain.string(for: account) == "second")
        keychain.delete(account)
        #expect(keychain.string(for: account) == nil)
    }

    @Test func keychainAccountsAreStablePerBrandAndHost() {
        #expect(DriverKeychain.account(brand: .lg, host: "LivingRoom.local") == "lg|livingroom.local")
        #expect(DriverKeychain.account(brand: .lg, host: "a") != DriverKeychain.account(brand: .samsung, host: "a"))
        #expect(DriverKeychain.pairingService == "dev.yoinklabs.clicker.pairing")
    }

    @Test func trustIsScopedToOneHost() {
        let method = NSURLAuthenticationMethodServerTrust
        #expect(WebSocketSessionDelegate.shouldTrust(challengeHost: "192.168.1.20", method: method, trustedHost: "192.168.1.20"))
        #expect(WebSocketSessionDelegate.shouldTrust(challengeHost: "TV.local", method: method, trustedHost: "tv.local"))
        #expect(!WebSocketSessionDelegate.shouldTrust(challengeHost: "evil.example", method: method, trustedHost: "192.168.1.20"))
        #expect(!WebSocketSessionDelegate.shouldTrust(challengeHost: "192.168.1.20", method: method, trustedHost: nil))
        #expect(!WebSocketSessionDelegate.shouldTrust(
            challengeHost: "192.168.1.20",
            method: NSURLAuthenticationMethodHTTPBasic,
            trustedHost: "192.168.1.20"
        ))
    }

    @Test func styleKnownAppsWithTheirLogos() {
        #expect(StreamingAppStyle.app(id: "3201907018807", name: "Netflix").iconName == "applogo-netflix")
        #expect(StreamingAppStyle.app(id: "x", name: "Max").iconName == "applogo-hbomax")
        #expect(StreamingAppStyle.app(id: "x", name: "Disney+").iconName == "applogo-disneyplus")
        let unknown = StreamingAppStyle.app(id: "com.example", name: "Weather")
        #expect(unknown.iconName == nil)
        #expect(unknown.initial == "W")
    }

    @Test func channelFailsFastWhenNothingListens() async throws {
        let url = try #require(URL(string: "ws://127.0.0.1:\(closedPort)"))
        let start = ContinuousClock.now
        await #expect(throws: (any Error).self) {
            _ = try await WebSocketChannel.open(url: url, timeout: .seconds(3))
        }
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func channelMatchesRepliesAndKeepsEarlyMessages() async throws {
        let server = try FakeWebSocketTV(greeting: [#"{"event":"hello"}"#]) { text, _ in
            [#"{"echo":\#(text)}"#]
        }
        let port = try await server.start()
        defer { server.stop() }

        let url = try #require(URL(string: "ws://127.0.0.1:\(port)"))
        let channel = try await WebSocketChannel.open(url: url, timeout: .seconds(3))
        // The greeting may arrive before anyone waits; the backlog keeps it.
        try await Task.sleep(for: .milliseconds(100))
        let hello = try await channel.next(timeout: .seconds(2)) { $0.contains("hello") }
        #expect(json(hello)["event"] as? String == "hello")

        let reply = try await channel.request(#"{"id":"7"}"#, timeout: .seconds(2)) { $0.contains(#""7""#) }
        #expect((json(reply)["echo"] as? [String: Any])?["id"] as? String == "7")

        await #expect(throws: TVControllerError.timedOut) {
            _ = try await channel.next(timeout: .milliseconds(100)) { $0.contains("never") }
        }
        await channel.close()
        #expect(await !channel.isOpen)
    }
}

// MARK: - Samsung

struct SamsungKeyMapperTests {
    @Test func mapsTheRemoteKeys() {
        #expect(SamsungKeyMapper.key(for: .up) == "KEY_UP")
        #expect(SamsungKeyMapper.key(for: .select) == "KEY_ENTER")
        #expect(SamsungKeyMapper.key(for: .back) == "KEY_RETURN")
        #expect(SamsungKeyMapper.key(for: .settings) == "KEY_MENU")
        #expect(SamsungKeyMapper.key(for: .menu) == "KEY_TOOLS")
        #expect(SamsungKeyMapper.key(for: .input) == "KEY_SOURCE")
        #expect(SamsungKeyMapper.key(for: .volumeUp) == "KEY_VOLUP")
        #expect(SamsungKeyMapper.key(for: .volumeDown) == "KEY_VOLDOWN")
        #expect(SamsungKeyMapper.key(for: .channelUp) == "KEY_CHUP")
        #expect(SamsungKeyMapper.key(for: .channelDown) == "KEY_CHDOWN")
        #expect(SamsungKeyMapper.key(for: .fastForward) == "KEY_FF")
        #expect(SamsungKeyMapper.key(for: .power) == "KEY_POWER")
        #expect(SamsungKeyMapper.key(for: .powerOff) == "KEY_POWEROFF")
    }

    @Test func mapsDigitsAndColours() {
        #expect((0...9).map { SamsungKeyMapper.key(for: .digit($0)) } == (0...9).map { "KEY_\($0)" })
        #expect(SamsungKeyMapper.key(for: .digit(10)) == nil)
        #expect(SamsungKeyMapper.key(for: .color(.red)) == "KEY_RED")
        #expect(SamsungKeyMapper.key(for: .color(.blue)) == "KEY_CYAN")
    }

    @Test func playPauseAlternates() {
        #expect(SamsungKeyMapper.playPauseKey(wasPlaying: false) == "KEY_PLAY")
        #expect(SamsungKeyMapper.playPauseKey(wasPlaying: true) == "KEY_PAUSE")
    }

    @Test func reportsWhatTheTVHas() {
        for command in TVCommand.namedKeys where ![.search, .previous, .next].contains(command) {
            #expect(SamsungKeyMapper.supports(command), "\(command.label)")
        }
        #expect(!SamsungKeyMapper.supports(.search))
        #expect(!SamsungKeyMapper.supports(.previous))
        #expect(!SamsungKeyMapper.supports(.next))
        #expect(!SamsungKeyMapper.supports(.backspace))
        #expect(SamsungKeyMapper.supports(.text("hi")))
        #expect(SamsungKeyMapper.supports(.launchApp("111299001912")))
    }

    @MainActor @Test func controllerSupportsMatchesTheMapper() {
        let controller = SamsungController(device: localTV(.samsung), keychain: testKeychain())
        #expect(controller.supports(.up))
        #expect(!controller.supports(.search))
    }
}

struct SamsungMessageTests {
    @Test func buildsTheRemoteURLs() {
        let secure = SamsungMessages.remoteURL(host: "192.168.1.20", secure: true, token: "12345")
        #expect(secure?.absoluteString ==
            "wss://192.168.1.20:8002/api/v2/channels/samsung.remote.control?name=Q2xpY2tlcg==&token=12345")
        let plain = SamsungMessages.remoteURL(host: "192.168.1.20", secure: false, token: nil)
        #expect(plain?.absoluteString ==
            "ws://192.168.1.20:8001/api/v2/channels/samsung.remote.control?name=Q2xpY2tlcg==")
        #expect(SamsungMessages.infoURL(host: "192.168.1.20")?.absoluteString == "http://192.168.1.20:8001/api/v2/")
        #expect(SamsungMessages.infoURL(host: "fe80::1")?.absoluteString == "http://[fe80::1]:8001/api/v2/")
    }

    @Test func keyPressShape() {
        let message = json(SamsungMessages.keyPress("KEY_UP"))
        #expect(message["method"] as? String == "ms.remote.control")
        let params = message["params"] as? [String: Any]
        #expect(params?["Cmd"] as? String == "Click")
        #expect(params?["DataOfCmd"] as? String == "KEY_UP")
        #expect(params?["Option"] as? String == "false")
        #expect(params?["TypeOfRemote"] as? String == "SendRemoteKey")
    }

    @Test func textIsBase64() throws {
        let params = try #require(json(SamsungMessages.inputText("héllo tv"))["params"] as? [String: Any])
        let encoded = try #require(params["Cmd"] as? String)
        #expect(String(data: try #require(Data(base64Encoded: encoded)), encoding: .utf8) == "héllo tv")
        #expect(params["DataOfCmd"] as? String == "base64")
        #expect(params["TypeOfRemote"] as? String == "SendInputString")
        #expect((json(SamsungMessages.inputEnd)["params"] as? [String: Any])?["TypeOfRemote"] as? String == "SendInputEnd")
    }

    @Test func launchAndAppListShapes() {
        let launch = json(SamsungMessages.launchApp(id: "3201907018807", kind: .native))
        #expect(launch["method"] as? String == "ms.channel.emit")
        let params = launch["params"] as? [String: Any]
        #expect(params?["event"] as? String == "ed.apps.launch")
        #expect(params?["to"] as? String == "host")
        let data = params?["data"] as? [String: Any]
        #expect(data?["appId"] as? String == "3201907018807")
        #expect(data?["action_type"] as? String == "NATIVE_LAUNCH")
        #expect(SamsungAppKind.deepLink.actionType == "DEEP_LINK")

        let list = json(SamsungMessages.installedApps)
        #expect((list["params"] as? [String: Any])?["event"] as? String == "ed.installedApp.get")
    }

    @Test func parsesTheAllowAnswer() {
        let connect = #"{"event":"ms.channel.connect","data":{"clients":[],"id":"abc","token":"55443322"}}"#
        #expect(SamsungMessages.authorization(in: connect) == .connected(token: "55443322"))
        let numeric = #"{"event":"ms.channel.connect","data":{"token":42}}"#
        #expect(SamsungMessages.authorization(in: numeric) == .connected(token: "42"))
        let legacy = #"{"event":"ms.channel.connect","data":{"clients":[]}}"#
        #expect(SamsungMessages.authorization(in: legacy) == .connected(token: nil))
        #expect(SamsungMessages.authorization(in: #"{"event":"ms.channel.unauthorized"}"#) == .unauthorized)
        #expect(SamsungMessages.authorization(in: #"{"event":"ms.channel.timeOut"}"#) == .timedOut)
        #expect(SamsungMessages.authorization(in: #"{"event":"ms.channel.clientConnect"}"#) == nil)
        #expect(SamsungMessages.authorization(in: "not json") == nil)
    }

    @Test func parsesInstalledApps() {
        let reply = #"""
        {"data":{"data":[
          {"appId":"111299001912","app_type":2,"icon":"/opt/a.png","is_lock":0,"name":"YouTube"},
          {"appId":"3201907018807","app_type":4,"name":"Netflix"},
          {"appId":"","name":"Broken"}
        ]},"event":"ed.installedApp.get","from":"host"}
        """#
        let apps = SamsungMessages.installedApps(in: reply)
        #expect(apps == [
            SamsungInstalledApp(id: "111299001912", name: "YouTube", kind: .deepLink),
            SamsungInstalledApp(id: "3201907018807", name: "Netflix", kind: .native)
        ])
        #expect(SamsungMessages.installedApps(in: #"{"event":"ms.channel.connect"}"#) == nil)
    }

    @Test func parsesDeviceInfo() throws {
        let body = #"""
        {"device":{"FrameTVSupport":"false","OS":"Tizen","PowerState":"on","TokenAuthSupport":"true",
         "modelName":"QN55Q60TAFXZA","name":"[TV] Living Room","wifiMac":"AA:BB:CC:11:22:33"},
         "id":"uuid:1","name":"[TV] Living Room","type":"Samsung SmartTV","version":"2.0.25"}
        """#
        let info = try #require(SamsungDeviceInfo.parse(Data(body.utf8)))
        #expect(info.name == "[TV] Living Room")
        #expect(info.modelName == "QN55Q60TAFXZA")
        #expect(info.wifiMac == "aa:bb:cc:11:22:33")
        #expect(info.powerState == "on")
        #expect(info.os == "Tizen")
        #expect(info.tokenAuthSupport == true)
        #expect(SamsungDeviceInfo.parse(Data("{}".utf8)) == nil)

        let old = try #require(SamsungDeviceInfo.parse(Data(#"{"device":{"TokenAuthSupport":"false"}}"#.utf8)))
        #expect(old.tokenAuthSupport == false)
        #expect(old.modelName == nil)
    }
}

@MainActor
struct SamsungControllerTests {
    @Test func pairsStoresTheTokenAndSendsKeys() async throws {
        let server = try FakeWebSocketTV(
            greeting: [#"{"event":"ms.channel.connect","data":{"clients":[],"token":"98765"}}"#]
        ) { text, _ in
            guard text.contains("ed.installedApp.get") else { return [] }
            return [#"{"event":"ed.installedApp.get","data":{"data":[{"appId":"111299001912","app_type":2,"name":"YouTube"}]}}"#]
        }
        let port = try await server.start()
        defer { server.stop() }

        let keychain = testKeychain()
        let device = localTV(.samsung)
        let controller = SamsungController(
            device: device,
            keychain: keychain,
            pairingTimeout: .seconds(3),
            securePort: closedPort,
            plainPort: port
        )
        var states: [TVConnectionState] = []
        controller.onStateChange = { states.append($0) }

        try await controller.connect()
        #expect(controller.state == .connected)
        #expect(states.contains(.pairing))
        let account = DriverKeychain.account(brand: .samsung, host: device.host)
        #expect(keychain.string(for: account) == "98765")

        try await controller.send(.volumeUp)
        #expect(await server.waitFor { $0.contains("KEY_VOLUP") })
        try await controller.send(.color(.blue))
        #expect(await server.waitFor { $0.contains("KEY_CYAN") })
        await #expect(throws: TVControllerError.self) { try await controller.send(.search) }

        let apps = try await controller.apps()
        #expect(apps.map(\.name) == ["YouTube"])
        #expect(apps.first?.iconName == "applogo-youtube")

        try await controller.send(.launchApp("111299001912"))
        #expect(await server.waitFor { $0.contains("ed.apps.launch") && $0.contains("DEEP_LINK") })

        controller.forgetPairing()
        #expect(keychain.string(for: account) == nil)
        await controller.disconnect()
        #expect(controller.state == .disconnected)
    }

    @Test func aDeclinedPromptFails() async throws {
        let server = try FakeWebSocketTV(greeting: [#"{"event":"ms.channel.unauthorized"}"#])
        let port = try await server.start()
        defer { server.stop() }

        let controller = SamsungController(
            device: localTV(.samsung),
            keychain: testKeychain(),
            pairingTimeout: .seconds(3),
            securePort: closedPort,
            plainPort: port
        )
        await #expect(throws: TVControllerError.self) { try await controller.connect() }
        guard case .failed(let message) = controller.state else {
            Issue.record("Expected a failed state, got \(controller.state)")
            return
        }
        #expect(message.contains("declined"))
    }

    @Test func aSilentPromptTimesOut() async throws {
        let server = try FakeWebSocketTV()
        let port = try await server.start()
        defer { server.stop() }

        let controller = SamsungController(
            device: localTV(.samsung),
            keychain: testKeychain(),
            pairingTimeout: .milliseconds(300),
            securePort: closedPort,
            plainPort: port
        )
        await #expect(throws: TVControllerError.self) { try await controller.connect() }
        guard case .failed(let message) = controller.state else {
            Issue.record("Expected a failed state, got \(controller.state)")
            return
        }
        #expect(message.contains("Allow"))
    }

    @Test func unreachableTVFails() async {
        let controller = SamsungController(
            device: localTV(.samsung),
            keychain: testKeychain(),
            securePort: closedPort,
            plainPort: closedPort
        )
        await #expect(throws: (any Error).self) { try await controller.connect() }
        #expect(!controller.state.isConnected)
        await #expect(throws: TVControllerError.notConnected) { try await controller.send(.up) }
        #expect(await controller.ping() == nil)
    }
}

// MARK: - LG

struct LGKeyMapperTests {
    @Test func mapsNavigationToPointerButtons() {
        #expect(LGKeyMapper.action(for: .up) == .button("UP"))
        #expect(LGKeyMapper.action(for: .select) == .button("ENTER"))
        #expect(LGKeyMapper.action(for: .back) == .button("BACK"))
        #expect(LGKeyMapper.action(for: .home) == .button("HOME"))
        #expect(LGKeyMapper.action(for: .settings) == .button("MENU"))
        #expect(LGKeyMapper.action(for: .menu) == .button("QMENU"))
        #expect(LGKeyMapper.action(for: .input) == .button("INPUT_HUB"))
        #expect(LGKeyMapper.action(for: .mute) == .button("MUTE"))
        #expect(LGKeyMapper.action(for: .digit(7)) == .button("7"))
        #expect(LGKeyMapper.action(for: .digit(-1)) == nil)
        #expect(LGKeyMapper.action(for: .color(.blue)) == .button("BLUE"))
    }

    @Test func mapsTheRestToSSAP() {
        #expect(LGKeyMapper.action(for: .volumeUp) == .request("ssap://audio/volumeUp"))
        #expect(LGKeyMapper.action(for: .channelDown) == .request("ssap://tv/channelDown"))
        #expect(LGKeyMapper.action(for: .fastForward) == .request("ssap://media.controls/fastForward"))
        #expect(LGKeyMapper.action(for: .powerOff) == .request("ssap://system/turnOff"))
    }

    @Test func reportsWhatTheTVHas() {
        for command in TVCommand.namedKeys where ![.search, .previous, .next].contains(command) {
            #expect(LGKeyMapper.supports(command), "\(command.label)")
        }
        #expect(!LGKeyMapper.supports(.search))
        #expect(!LGKeyMapper.supports(.next))
        #expect(LGKeyMapper.supports(.backspace))
        #expect(LGKeyMapper.supports(.text("x")))
    }
}

struct LGMessageTests {
    @Test func registerCarriesTheSignedManifest() throws {
        let message = json(LGMessages.register(clientKey: nil))
        #expect(message["type"] as? String == "register")
        #expect(message["id"] as? String == "register_0")
        let payload = try #require(message["payload"] as? [String: Any])
        #expect(payload["pairingType"] as? String == "PROMPT")
        #expect(payload["client-key"] == nil)
        let manifest = try #require(payload["manifest"] as? [String: Any])
        #expect(manifest["manifestVersion"] as? Int == 1)
        let signed = try #require(manifest["signed"] as? [String: Any])
        #expect(signed["appId"] as? String == "com.lge.test")
        #expect(signed["serial"] as? String == "2f930e2d2cfe083771f68e4fe7bb07")
        let permissions = try #require(manifest["permissions"] as? [String])
        #expect(permissions.contains("CONTROL_INPUT_TEXT"))
        #expect(permissions.contains("READ_INSTALLED_APPS"))
        let signature = try #require((manifest["signatures"] as? [[String: Any]])?.first?["signature"] as? String)
        let header = try #require(signature.split(separator: ".").first)
        let decoded = Data(base64Encoded: String(header) + "==")
        #expect(decoded.map { String(decoding: $0, as: UTF8.self) }?.contains("RSA-SHA256") == true)

        let withKey = json(LGMessages.register(clientKey: "abc123"))
        #expect((withKey["payload"] as? [String: Any])?["client-key"] as? String == "abc123")
    }

    @Test func requestShapes() {
        let volume = json(LGMessages.request(id: "clicker_1", uri: LGMessages.URI.volumeUp))
        #expect(volume["type"] as? String == "request")
        #expect(volume["id"] as? String == "clicker_1")
        #expect(volume["uri"] as? String == "ssap://audio/volumeUp")
        #expect(volume["payload"] == nil)

        let text = json(LGMessages.insertText(id: "t", text: "hello"))
        #expect(text["uri"] as? String == "ssap://com.webos.service.ime/insertText")
        let textPayload = text["payload"] as? [String: Any]
        #expect(textPayload?["text"] as? String == "hello")
        #expect(textPayload?["replace"] as? Int == 0)

        let launch = json(LGMessages.launch(id: "l", appID: "netflix"))
        #expect(launch["uri"] as? String == "ssap://system.launcher/launch")
        #expect((launch["payload"] as? [String: Any])?["id"] as? String == "netflix")

        #expect((json(LGMessages.deleteCharacters(id: "d"))["payload"] as? [String: Any])?["count"] as? Int == 1)
        #expect(LGMessages.button("UP") == "type:button\nname:UP\n\n")
        #expect(LGMessages.socketURL(host: "10.0.0.9", secure: true)?.absoluteString == "wss://10.0.0.9:3001")
        #expect(LGMessages.socketURL(host: "10.0.0.9", secure: false)?.absoluteString == "ws://10.0.0.9:3000")
    }

    @Test func parsesRegistrationReplies() {
        let prompt = #"{"type":"response","id":"register_0","payload":{"pairingType":"PROMPT","returnValue":true}}"#
        #expect(LGMessages.registration(in: prompt) == .prompt)
        let registered = #"{"type":"registered","id":"register_0","payload":{"client-key":"f00d"}}"#
        #expect(LGMessages.registration(in: registered) == .registered(clientKey: "f00d"))
        let denied = #"{"type":"error","id":"register_0","error":"403 User denied access","payload":{}}"#
        #expect(LGMessages.registration(in: denied) == .error("403 User denied access"))
        let other = #"{"type":"registered","id":"clicker_4","payload":{}}"#
        #expect(LGMessages.registration(in: other) == nil)
    }

    @Test func parsesResponses() throws {
        let ok = try #require(LGMessages.response(in: #"{"type":"response","id":"a","payload":{"returnValue":true}}"#))
        #expect(ok.succeeded)
        let refused = try #require(LGMessages.response(in: #"{"type":"response","id":"a","payload":{"returnValue":false,"errorText":"no"}}"#))
        #expect(!refused.succeeded)
        let failed = try #require(LGMessages.response(in: #"{"type":"error","id":"a","error":"404 no such service"}"#))
        #expect(!failed.succeeded)
        #expect(failed.error == "404 no such service")

        let points = try #require(LGMessages.response(in: #"""
        {"type":"response","id":"b","payload":{"returnValue":true,"launchPoints":[
          {"id":"netflix","title":"Netflix","launchPointId":"netflix_default"},
          {"id":"youtube.leanback.v4","title":"YouTube"},
          {"title":"No id"}
        ]}}
        """#))
        #expect(LGMessages.launchPoints(in: points) == [
            LGLaunchPoint(id: "netflix", title: "Netflix"),
            LGLaunchPoint(id: "youtube.leanback.v4", title: "YouTube")
        ])

        let socket = try #require(LGMessages.response(in: #"{"type":"response","id":"c","payload":{"returnValue":true,"socketPath":"wss://10.0.0.9:3001/resources/abc/netinput.pointer.sock"}}"#))
        #expect(LGMessages.pointerSocketURL(in: socket)?.absoluteString == "wss://10.0.0.9:3001/resources/abc/netinput.pointer.sock")
    }
}

@MainActor
struct LGControllerTests {
    /// Answers like a webOS TV: prompt then registered, a pointer socket on
    /// the same server, and a plain success for every other request.
    private static func fakeLG(prompt: Bool, port: @escaping @Sendable () -> Int) throws -> FakeWebSocketTV {
        try FakeWebSocketTV { text, _ in
            guard let message = DriverJSON.object(text), let id = message["id"] as? String else { return [] }
            if message["type"] as? String == "register" {
                let registered = #"{"type":"registered","id":"register_0","payload":{"client-key":"lg-key-1"}}"#
                return prompt
                    ? [#"{"type":"response","id":"register_0","payload":{"pairingType":"PROMPT","returnValue":true}}"#, registered]
                    : [registered]
            }
            switch message["uri"] as? String {
            case LGMessages.URI.pointerInputSocket:
                return [#"{"type":"response","id":"\#(id)","payload":{"returnValue":true,"socketPath":"ws://127.0.0.1:\#(port())/pointer"}}"#]
            case LGMessages.URI.listLaunchPoints:
                return [#"{"type":"response","id":"\#(id)","payload":{"returnValue":true,"launchPoints":[{"id":"netflix","title":"Netflix"}]}}"#]
            case LGMessages.URI.channelUp:
                return [#"{"type":"error","id":"\#(id)","error":"500 no tuner"}"#]
            default:
                return [#"{"type":"response","id":"\#(id)","payload":{"returnValue":true}}"#]
            }
        }
    }

    @Test func pairsAndSendsKeysOverBothSockets() async throws {
        let portBox = OSAllocatedUnfairLock(initialState: 0)
        let server = try Self.fakeLG(prompt: true) { portBox.withLock { $0 } }
        let port = try await server.start()
        portBox.withLock { $0 = port }
        defer { server.stop() }

        let keychain = testKeychain()
        let device = localTV(.lg)
        let controller = LGController(
            device: device,
            keychain: keychain,
            pairingTimeout: .seconds(3),
            securePort: closedPort,
            plainPort: port
        )
        var states: [TVConnectionState] = []
        controller.onStateChange = { states.append($0) }

        try await controller.connect()
        #expect(controller.state == .connected)
        #expect(states.contains(.pairing))
        let account = DriverKeychain.account(brand: .lg, host: device.host)
        #expect(keychain.string(for: account) == "lg-key-1")

        try await controller.send(.volumeUp)
        #expect(server.messages().contains { $0.contains("ssap://audio/volumeUp") })

        try await controller.send(.up)
        try await controller.send(.digit(4))
        #expect(await server.waitFor { $0 == "type:button\nname:UP\n\n" })
        #expect(await server.waitFor { $0 == "type:button\nname:4\n\n" })

        try await controller.send(.text("hi"))
        #expect(server.messages().contains { $0.contains("insertText") && $0.contains(#""text":"hi""#) })

        await #expect(throws: TVControllerError.rejected("500 no tuner")) {
            try await controller.send(.channelUp)
        }
        await #expect(throws: TVControllerError.self) { try await controller.send(.search) }

        let apps = try await controller.apps()
        #expect(apps.map(\.id) == ["netflix"])
        #expect(await controller.ping() != nil)

        controller.forgetPairing()
        #expect(keychain.string(for: account) == nil)
        await controller.disconnect()
    }

    @Test func aKnownKeySkipsThePrompt() async throws {
        let server = try Self.fakeLG(prompt: false) { 0 }
        let port = try await server.start()
        defer { server.stop() }

        let keychain = testKeychain()
        let device = localTV(.lg)
        keychain.set("lg-key-1", for: DriverKeychain.account(brand: .lg, host: device.host))
        let controller = LGController(
            device: device,
            keychain: keychain,
            pairingTimeout: .seconds(3),
            securePort: closedPort,
            plainPort: port
        )
        var states: [TVConnectionState] = []
        controller.onStateChange = { states.append($0) }

        try await controller.connect()
        #expect(controller.state == .connected)
        #expect(!states.contains(.pairing))
        #expect(server.messages().first?.contains(#""client-key":"lg-key-1""#) == true)
        controller.forgetPairing()
    }

    @Test func aDeniedPromptFails() async throws {
        let server = try FakeWebSocketTV { text, _ in
            guard text.contains("register") else { return [] }
            return [#"{"type":"error","id":"register_0","error":"403 User denied access","payload":{}}"#]
        }
        let port = try await server.start()
        defer { server.stop() }

        let controller = LGController(
            device: localTV(.lg),
            keychain: testKeychain(),
            pairingTimeout: .seconds(3),
            securePort: closedPort,
            plainPort: port
        )
        await #expect(throws: TVControllerError.self) { try await controller.connect() }
        guard case .failed(let message) = controller.state else {
            Issue.record("Expected a failed state, got \(controller.state)")
            return
        }
        #expect(message.contains("declined"))
    }
}
