import Foundation

// Samsung Tizen (2016+) remote-control WebSocket protocol. Built from public
// protocol notes; not yet tested against a real Samsung TV.

enum SamsungKeyMapper {
    /// The Samsung key code for a command, or nil when the TV has no such key
    /// (or the driver sends it some other way: text, apps, play/pause).
    static func key(for command: TVCommand) -> String? {
        switch command {
        case .up: "KEY_UP"
        case .down: "KEY_DOWN"
        case .left: "KEY_LEFT"
        case .right: "KEY_RIGHT"
        case .select: "KEY_ENTER"
        case .back: "KEY_RETURN"
        case .home: "KEY_HOME"
        // KEY_TOOLS is the options menu; KEY_MENU opens TV settings.
        case .menu: "KEY_TOOLS"
        case .settings: "KEY_MENU"
        case .info: "KEY_INFO"
        case .guide: "KEY_GUIDE"
        case .input: "KEY_SOURCE"
        case .volumeUp: "KEY_VOLUP"
        case .volumeDown: "KEY_VOLDOWN"
        case .mute: "KEY_MUTE"
        case .channelUp: "KEY_CHUP"
        case .channelDown: "KEY_CHDOWN"
        case .digit(let value): (0...9).contains(value) ? "KEY_\(value)" : nil
        case .color(let key):
            switch key {
            case .red: "KEY_RED"
            case .green: "KEY_GREEN"
            case .yellow: "KEY_YELLOW"
            // Samsung calls the blue key cyan.
            case .blue: "KEY_CYAN"
            }
        case .play: "KEY_PLAY"
        case .pause: "KEY_PAUSE"
        case .stop: "KEY_STOP"
        case .rewind: "KEY_REWIND"
        case .fastForward: "KEY_FF"
        case .power: "KEY_POWER"
        case .powerOff: "KEY_POWEROFF"
        case .enter: "KEY_ENTER"
        case .search, .previous, .next, .backspace, .playPause, .launchApp, .text:
            nil
        }
    }

    /// There is no single play/pause key, so the driver alternates.
    static func playPauseKey(wasPlaying: Bool) -> String {
        wasPlaying ? "KEY_PAUSE" : "KEY_PLAY"
    }

    static func supports(_ command: TVCommand) -> Bool {
        switch command {
        case .playPause, .launchApp, .text: true
        default: key(for: command) != nil
        }
    }
}

enum SamsungAppKind: Int, Sendable {
    case deepLink = 2
    case native = 4

    var actionType: String {
        switch self {
        case .deepLink: "DEEP_LINK"
        case .native: "NATIVE_LAUNCH"
        }
    }
}

struct SamsungInstalledApp: Equatable, Sendable {
    let id: String
    let name: String
    let kind: SamsungAppKind
}

enum SamsungAuthorization: Equatable, Sendable {
    /// The TV accepted us. Older TVs (port 8001) send no token.
    case connected(token: String?)
    case unauthorized
    case timedOut
}

enum SamsungMessages {
    static let clientName = "Clicker"
    static let securePort = 8002
    static let plainPort = 8001
    static let installedAppsEvent = "ed.installedApp.get"

    static var encodedName: String { Data(clientName.utf8).base64EncodedString() }

    /// wss on 8002 for token-based TVs (2018+), ws on 8001 for older ones.
    static func remoteURL(host: String, secure: Bool, token: String?, port: Int? = nil) -> URL? {
        let scheme = secure ? "wss" : "ws"
        let port = port ?? (secure ? securePort : plainPort)
        var string = "\(scheme)://\(hostForURL(host)):\(port)/api/v2/channels/samsung.remote.control?name=\(encodedName)"
        if let token, !token.isEmpty,
           let escaped = token.addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
            string += "&token=\(escaped)"
        }
        return URL(string: string)
    }

    static func infoURL(host: String, port: Int = plainPort) -> URL? {
        URL(string: "http://\(hostForURL(host)):\(port)/api/v2/")
    }

    static func keyPress(_ key: String) -> String {
        DriverJSON.string([
            "method": "ms.remote.control",
            "params": [
                "Cmd": "Click",
                "DataOfCmd": key,
                "Option": "false",
                "TypeOfRemote": "SendRemoteKey"
            ]
        ])
    }

    /// Types into the TV's on-screen keyboard. Only works while it is up.
    static func inputText(_ text: String) -> String {
        DriverJSON.string([
            "method": "ms.remote.control",
            "params": [
                "Cmd": Data(text.utf8).base64EncodedString(),
                "DataOfCmd": "base64",
                "TypeOfRemote": "SendInputString"
            ]
        ])
    }

    static let inputEnd = DriverJSON.string([
        "method": "ms.remote.control",
        "params": ["TypeOfRemote": "SendInputEnd"]
    ])

    static func launchApp(id: String, kind: SamsungAppKind) -> String {
        DriverJSON.string([
            "method": "ms.channel.emit",
            "params": [
                "event": "ed.apps.launch",
                "to": "host",
                "data": ["appId": id, "action_type": kind.actionType]
            ]
        ])
    }

    static let installedApps = DriverJSON.string([
        "method": "ms.channel.emit",
        "params": ["event": installedAppsEvent, "to": "host"]
    ])

    static func event(in text: String) -> String? {
        DriverJSON.object(text)?["event"] as? String
    }

    /// The answer to the Allow prompt, or nil for any other message.
    static func authorization(in text: String) -> SamsungAuthorization? {
        guard let object = DriverJSON.object(text), let event = object["event"] as? String else {
            return nil
        }
        switch event {
        case "ms.channel.connect":
            let data = object["data"] as? [String: Any]
            let token = (data?["token"] as? String) ?? (data?["token"] as? Int).map(String.init)
            return .connected(token: token)
        case "ms.channel.unauthorized":
            return .unauthorized
        case "ms.channel.timeOut":
            return .timedOut
        default:
            return nil
        }
    }

    static func installedApps(in text: String) -> [SamsungInstalledApp]? {
        guard let object = DriverJSON.object(text),
              object["event"] as? String == installedAppsEvent,
              let outer = object["data"] as? [String: Any],
              let list = outer["data"] as? [[String: Any]]
        else {
            return nil
        }
        return list.compactMap { entry in
            guard let id = entry["appId"] as? String, !id.isEmpty else { return nil }
            let name = (entry["name"] as? String) ?? id
            let kind = (entry["app_type"] as? Int).flatMap(SamsungAppKind.init(rawValue:)) ?? .deepLink
            return SamsungInstalledApp(id: id, name: name, kind: kind)
        }
    }

    /// IPv6 literals need brackets inside a URL.
    static func hostForURL(_ host: String) -> String {
        host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
    }
}

/// What `GET http://<tv>:8001/api/v2/` reports about the TV.
struct SamsungDeviceInfo: Equatable, Sendable {
    var name: String?
    var modelName: String?
    var wifiMac: String?
    var powerState: String?
    var os: String?
    /// "true" on TVs that hand out a token and want wss on 8002.
    var tokenAuthSupport: Bool?

    static func parse(_ data: Data) -> SamsungDeviceInfo? {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let device = object["device"] as? [String: Any]
        else {
            return nil
        }
        func text(_ key: String) -> String? {
            guard let value = device[key] as? String, !value.isEmpty else { return nil }
            return value
        }
        return SamsungDeviceInfo(
            name: text("name") ?? (object["name"] as? String),
            modelName: text("modelName"),
            wifiMac: text("wifiMac")?.lowercased(),
            powerState: text("PowerState"),
            os: text("OS"),
            tokenAuthSupport: text("TokenAuthSupport").map { $0.lowercased() == "true" }
        )
    }
}

/// Gives TV apps the bundled logo and tint when the name is a known service.
/// Shared by the Samsung and LG drivers.
enum StreamingAppStyle {
    private static let known: [(match: String, tint: TVAppTint, monogram: String, icon: String)] = [
        ("netflix", .red, "N", "applogo-netflix"),
        ("youtube", .red, "Y", "applogo-youtube"),
        ("prime video", .teal, "P", "applogo-primevideo"),
        ("disney", .blue, "D+", "applogo-disneyplus"),
        ("plex", .gold, "P", "applogo-plex"),
        ("spotify", .green, "S", "applogo-spotify"),
        ("hulu", .green, "H", "applogo-hulu"),
        ("hbo", .plum, "M", "applogo-hbomax"),
        ("twitch", .plum, "T", "applogo-twitch"),
        ("apple tv", .slate, "TV", "applogo-appletv")
    ]

    static func app(id: String, name: String) -> TVApp {
        let lowered = name.lowercased()
        let match = lowered == "max" ? "hbo" : lowered
        if let hit = known.first(where: { match.contains($0.match) }) {
            return TVApp(id: id, name: name, tint: hit.tint, monogram: hit.monogram, iconName: hit.icon)
        }
        let tints = TVAppTint.allCases
        let sum = name.unicodeScalars.reduce(UInt32(0)) { $0 &+ $1.value }
        return TVApp(id: id, name: name, tint: tints[Int(sum % UInt32(tints.count))], monogram: nil)
    }
}
