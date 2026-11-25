import Foundation
import Synchronization
import Testing
@testable import Clicker

enum RokuSamples {
    static let streamingStick = """
    <?xml version="1.0" encoding="UTF-8" ?>
    <device-info>
        <udn>29380000-0800-1025-80a4-d83134c7b1a2</udn>
        <serial-number>X01900ABCDEF</serial-number>
        <device-id>S0A1234ABCDE</device-id>
        <vendor-name>Roku</vendor-name>
        <model-number>3820X</model-number>
        <model-name>Roku Streaming Stick+</model-name>
        <friendly-device-name>Roku Streaming Stick+ - X01900ABCDEF</friendly-device-name>
        <friendly-model-name>Roku Streaming Stick+</friendly-model-name>
        <default-device-name>Roku Streaming Stick+ - X01900ABCDEF</default-device-name>
        <user-device-name></user-device-name>
        <software-version>12.5.0</software-version>
        <is-tv>false</is-tv>
        <is-stick>true</is-stick>
        <supports-suspend>false</supports-suspend>
        <supports-find-remote>true</supports-find-remote>
        <power-mode>PowerOn</power-mode>
        <ecp-setting-mode>default</ecp-setting-mode>
    </device-info>
    """

    static let rokuTV = """
    <?xml version="1.0" encoding="UTF-8" ?>
    <device-info>
        <model-name>TCL 55S455</model-name>
        <friendly-device-name>Living Room TV</friendly-device-name>
        <user-device-name>Living Room TV</user-device-name>
        <is-tv>true</is-tv>
        <is-stick>false</is-stick>
        <supports-suspend>true</supports-suspend>
        <power-mode>DisplayOff</power-mode>
    </device-info>
    """

    static let apps = """
    <?xml version="1.0" encoding="UTF-8" ?>
    <apps>
        <app id="tvinput.hdmi1" type="tvin" version="1.0.0">HDMI 1</app>
        <app id="12" subtype="ndka" type="appl" version="5.1.0">Netflix</app>
        <app id="837" subtype="ndka" type="appl" version="2.21.0">YouTube</app>
        <app id="61322" subtype="rsga" type="appl" version="50.0.0">Max</app>
        <app id="999999" type="appl" version="1.0.0">Pluto TV &amp; Friends</app>
        <app id="tvinput.dtv" type="tvin" version="1.0.0">Live TV</app>
        <app id="562859" type="menu" version="1.0.0">Settings</app>
    </apps>
    """
}

struct RokuKeyMapperTests {
    @Test(arguments: [
        (TVCommand.up, "Up"), (.down, "Down"), (.left, "Left"), (.right, "Right"),
        (.select, "Select"), (.back, "Back"), (.home, "Home"),
        (.menu, "Info"), (.info, "Info"), (.search, "Search"),
        (.volumeUp, "VolumeUp"), (.volumeDown, "VolumeDown"), (.mute, "VolumeMute"),
        (.channelUp, "ChannelUp"), (.channelDown, "ChannelDown"),
        (.playPause, "Play"), (.play, "Play"), (.pause, "Play"),
        (.rewind, "Rev"), (.fastForward, "Fwd"),
        (.power, "Power"), (.powerOff, "PowerOff"),
        (.backspace, "Backspace"), (.enter, "Enter"),
        (.digit(0), "Lit_0"), (.digit(7), "Lit_7")
    ])
    func mapsKeys(command: TVCommand, key: String) {
        #expect(RokuKeyMapper.key(for: command) == key)
    }

    @Test(arguments: [
        TVCommand.guide, .settings, .input, .stop, .previous, .next,
        .color(.red), .color(.blue), .digit(10), .digit(-1)
    ])
    func leavesUnmappedKeysUnsupported(command: TVCommand) {
        #expect(RokuKeyMapper.key(for: command) == nil)
        #expect(RokuKeyMapper.supports(command, info: nil) == false)
    }

    @Test func everyNamedKeyIsMappedOrUnsupported() {
        for command in TVCommand.namedKeys {
            let mapped = RokuKeyMapper.key(for: command) != nil
            #expect(RokuKeyMapper.supports(command, info: nil) == mapped)
        }
    }

    @Test func encodesTextAsLiterals() {
        #expect(RokuKeyMapper.textKeys("Hi 5") == ["Lit_H", "Lit_i", "Lit_%20", "Lit_5"])
        #expect(RokuKeyMapper.literalKey(for: "&") == "Lit_%26")
        #expect(RokuKeyMapper.literalKey(for: "/") == "Lit_%2F")
        #expect(RokuKeyMapper.literalKey(for: "?") == "Lit_%3F")
        #expect(RokuKeyMapper.literalKey(for: "%") == "Lit_%25")
        #expect(RokuKeyMapper.literalKey(for: "-") == "Lit_-")
        #expect(RokuKeyMapper.literalKey(for: "€") == "Lit_%E2%82%AC")
        #expect(RokuKeyMapper.literalKey(for: "é") == "Lit_%C3%A9")
    }

    @Test func dimsTVOnlyKeysOnAStick() throws {
        let stick = try RokuXML.deviceInfo(from: Data(RokuSamples.streamingStick.utf8))
        for command in [TVCommand.volumeUp, .volumeDown, .mute, .channelUp, .channelDown, .digit(3), .power, .powerOff] {
            #expect(RokuKeyMapper.supports(command, info: stick) == false)
        }
        for command in [TVCommand.up, .select, .home, .playPause, .search, .text("a"), .launchApp("12")] {
            #expect(RokuKeyMapper.supports(command, info: stick))
        }
    }

    @Test func allowsTVKeysOnARokuTV() throws {
        let tv = try RokuXML.deviceInfo(from: Data(RokuSamples.rokuTV.utf8))
        for command in [TVCommand.volumeUp, .mute, .channelDown, .digit(9), .power, .powerOff] {
            #expect(RokuKeyMapper.supports(command, info: tv))
        }
        #expect(RokuKeyMapper.supports(.input, info: tv) == false)
        #expect(RokuKeyMapper.supports(.color(.green), info: tv) == false)
    }
}

struct RokuXMLTests {
    @Test func parsesAStickDeviceInfo() throws {
        let info = try RokuXML.deviceInfo(from: Data(RokuSamples.streamingStick.utf8))
        #expect(info.modelName == "Roku Streaming Stick+")
        #expect(info.friendlyDeviceName == "Roku Streaming Stick+ - X01900ABCDEF")
        #expect(info.userDeviceName == nil)
        #expect(info.displayName == "Roku Streaming Stick+ - X01900ABCDEF")
        #expect(info.powerMode == "PowerOn")
        #expect(info.isPoweredOn)
        #expect(info.isTV == false)
        #expect(info.isStick)
        #expect(info.supportsFindRemote)
        #expect(info.supportsSuspend == false)
        #expect(info.ecpSettingMode == "default")
        #expect(info.value("vendor-name") == "Roku")
    }

    @Test func parsesATVDeviceInfo() throws {
        let info = try RokuXML.deviceInfo(from: Data(RokuSamples.rokuTV.utf8))
        #expect(info.displayName == "Living Room TV")
        #expect(info.isTV)
        #expect(info.powerMode == "DisplayOff")
        #expect(info.isPoweredOn == false)
    }

    @Test func rejectsOtherXML() {
        #expect(throws: RokuXMLError.unexpectedRoot("root")) {
            try RokuXML.deviceInfo(from: Data("<root><a>1</a></root>".utf8))
        }
        #expect(throws: RokuXMLError.malformed) {
            try RokuXML.deviceInfo(from: Data("<html><body>".utf8))
        }
    }

    @Test func parsesApps() throws {
        let entries = try RokuXML.apps(from: Data(RokuSamples.apps.utf8))
        #expect(entries.count == 7)
        #expect(entries[1] == RokuAppEntry(id: "12", name: "Netflix", type: "appl", version: "5.1.0"))
        #expect(entries[4].name == "Pluto TV & Friends")
    }

    @Test func mapsAppsToTheCatalogue() throws {
        let entries = try RokuXML.apps(from: Data(RokuSamples.apps.utf8))
        let apps = RokuAppCatalog.apps(from: entries)
        #expect(apps.map(\.id) == ["12", "837", "61322", "999999", "tvinput.hdmi1", "tvinput.dtv"])
        #expect(apps[0].iconName == "applogo-netflix")
        #expect(apps[1].iconName == "applogo-youtube")
        #expect(apps[2].iconName == "applogo-hbomax")
        #expect(apps[3].iconName == nil)
        #expect(apps[3].initial == "P")
        #expect(apps[4].name == "HDMI 1")
    }

    @Test func matchesKnownAppsByName() {
        let app = RokuAppCatalog.app(for: RokuAppEntry(id: "000", name: "Twitch", type: "appl", version: nil))
        #expect(app.iconName == "applogo-twitch")
        #expect(app.id == "000")
    }

    @Test func fallbackTintIsStable() {
        let entry = RokuAppEntry(id: "123456", name: "Somewhere", type: "appl", version: nil)
        #expect(RokuAppCatalog.app(for: entry).tint == RokuAppCatalog.app(for: entry).tint)
    }
}

struct RokuEndpointTests {
    @Test func buildsECPURLs() {
        let endpoint = RokuEndpoint(host: "192.168.1.20", port: nil)
        #expect(endpoint.port == 8060)
        #expect(endpoint.deviceInfo?.absoluteString == "http://192.168.1.20:8060/query/device-info")
        #expect(endpoint.apps?.absoluteString == "http://192.168.1.20:8060/query/apps")
        #expect(endpoint.keypress("Lit_%20")?.absoluteString == "http://192.168.1.20:8060/keypress/Lit_%20")
        #expect(endpoint.launch("12")?.absoluteString == "http://192.168.1.20:8060/launch/12")
        #expect(endpoint.icon("tvinput.hdmi1")?.absoluteString == "http://192.168.1.20:8060/query/icon/tvinput.hdmi1")
    }

    @Test func honoursACustomPortAndIPv6() {
        #expect(RokuEndpoint(host: "127.0.0.1", port: 9000).deviceInfo?.absoluteString
            == "http://127.0.0.1:9000/query/device-info")
        #expect(RokuEndpoint(host: "fe80::1", port: nil).baseURL?.absoluteString == "http://[fe80::1]:8060/")
    }
}

// MARK: - Controller against a stubbed network

/// Answers requests by host, so parallel tests don't share state.
final class RokuStubProtocol: URLProtocol, @unchecked Sendable {
    struct Reply: Sendable {
        var status: Int
        var body: String = ""
        var error: URLError.Code?
    }

    typealias Handler = @Sendable (URLRequest) -> Reply

    private static let handlers = Mutex<[String: Handler]>([:])
    private static let log = Mutex<[String: [String]]>([:])

    static func register(host: String, handler: @escaping Handler) {
        handlers.withLock { $0[host] = handler }
        log.withLock { $0[host] = [] }
    }

    static func requests(for host: String) -> [String] {
        log.withLock { $0[host] ?? [] }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RokuStubProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host() else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let line = "\(request.httpMethod ?? "GET") \(url.path(percentEncoded: true))"
        Self.log.withLock { $0[host, default: []].append(line) }

        guard let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let reply = handler(request)
        if let code = reply.error {
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
struct RokuControllerTests {
    private func makeController(host: String, handler: @escaping RokuStubProtocol.Handler) -> RokuController {
        RokuStubProtocol.register(host: host, handler: handler)
        let device = TVDevice(
            id: UUID(), name: "Den Roku", brand: .roku, host: host, port: nil,
            model: nil, discovery: .manual, lastSeen: .now
        )
        return RokuController(device: device, session: RokuStubProtocol.session())
    }

    nonisolated private static func healthy(_ request: URLRequest) -> RokuStubProtocol.Reply {
        switch request.url?.path() {
        case "/query/device-info": .init(status: 200, body: RokuSamples.streamingStick)
        case "/query/apps": .init(status: 200, body: RokuSamples.apps)
        default: .init(status: 200)
        }
    }

    @Test func connectsAndReadsDeviceInfo() async throws {
        let host = "roku-connect.test"
        let controller = makeController(host: host, handler: Self.healthy)
        var states: [TVConnectionState] = []
        controller.onStateChange = { states.append($0) }

        try await controller.connect()

        #expect(states == [.connecting, .connected])
        #expect(controller.info?.modelName == "Roku Streaming Stick+")
        #expect(controller.supports(.volumeUp) == false)
        #expect(controller.supports(.select))
        #expect(RokuStubProtocol.requests(for: host) == ["GET /query/device-info"])
    }

    @Test func sendsKeysTextAndLaunches() async throws {
        let host = "roku-send.test"
        let controller = makeController(host: host, handler: Self.healthy)
        try await controller.connect()

        try await controller.send(.select)
        try await controller.send(.pause)
        try await controller.send(.text("a b"))
        try await controller.send(.launchApp("12"))

        #expect(RokuStubProtocol.requests(for: host) == [
            "GET /query/device-info",
            "POST /keypress/Select",
            "POST /keypress/Play",
            "POST /keypress/Lit_a",
            "POST /keypress/Lit_%20",
            "POST /keypress/Lit_b",
            "POST /launch/12"
        ])

        await #expect(throws: TVControllerError.self) {
            try await controller.send(.color(.red))
        }
    }

    @Test func loadsAppsAndPings() async throws {
        let controller = makeController(host: "roku-apps.test", handler: Self.healthy)
        try await controller.connect()
        let apps = try await controller.apps()
        #expect(apps.first?.iconName == "applogo-netflix")
        #expect(await controller.ping() != nil)
    }

    @Test func explainsControlByMobileAppsOn403() async {
        let controller = makeController(host: "roku-403.test") { _ in .init(status: 403) }
        await #expect(throws: TVControllerError.rejected(RokuMessages.controlByMobileApps)) {
            try await controller.connect()
        }
        #expect(controller.state == .failed(RokuMessages.controlByMobileApps))
        #expect(RokuMessages.controlByMobileApps.contains("Control by mobile apps"))
    }

    @Test func failsClearlyWhenUnreachable() async {
        let controller = makeController(host: "roku-down.test") { _ in .init(status: 0, error: .cannotConnectToHost) }
        await #expect(throws: TVControllerError.self) {
            try await controller.connect()
        }
        guard case .failed(let message) = controller.state else {
            Issue.record("Expected a failed state")
            return
        }
        #expect(message.contains("port 8060"))
        #expect(await controller.ping() == nil)
    }

    @Test func rejectsANonRokuReply() async {
        let controller = makeController(host: "roku-html.test") { _ in .init(status: 200, body: "<html></html>") }
        await #expect(throws: TVControllerError.rejected(RokuMessages.notARoku)) {
            try await controller.connect()
        }
    }

    @Test func refusesToSendBeforeConnecting() async {
        let controller = makeController(host: "roku-idle.test", handler: Self.healthy)
        await #expect(throws: TVControllerError.notConnected) {
            try await controller.send(.home)
        }
        #expect(RokuStubProtocol.requests(for: "roku-idle.test").isEmpty)
    }
}
