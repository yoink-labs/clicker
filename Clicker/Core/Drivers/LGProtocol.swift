import Foundation

// LG webOS SSAP ("Simple Service Access Protocol") over WebSocket. Built from
// public protocol notes; not yet tested against a real LG TV.

/// How one remote key reaches an LG TV.
enum LGKeyAction: Equatable, Sendable {
    /// A button name on the pointer-input socket.
    case button(String)
    /// An SSAP request with no payload.
    case request(String)
}

enum LGKeyMapper {
    static func action(for command: TVCommand) -> LGKeyAction? {
        switch command {
        case .up: .button("UP")
        case .down: .button("DOWN")
        case .left: .button("LEFT")
        case .right: .button("RIGHT")
        case .select: .button("ENTER")
        case .back: .button("BACK")
        case .home: .button("HOME")
        // QMENU is the quick menu; MENU opens TV settings.
        case .menu: .button("QMENU")
        case .settings: .button("MENU")
        case .info: .button("INFO")
        case .guide: .button("GUIDE")
        case .input: .button("INPUT_HUB")
        case .volumeUp: .request(LGMessages.URI.volumeUp)
        case .volumeDown: .request(LGMessages.URI.volumeDown)
        // The MUTE button toggles; setMute would need the current state first.
        case .mute: .button("MUTE")
        case .channelUp: .request(LGMessages.URI.channelUp)
        case .channelDown: .request(LGMessages.URI.channelDown)
        case .digit(let value): (0...9).contains(value) ? .button("\(value)") : nil
        case .color(let key): .button(key.rawValue.uppercased())
        case .play: .request(LGMessages.URI.play)
        case .pause: .request(LGMessages.URI.pause)
        case .stop: .request(LGMessages.URI.stop)
        case .rewind: .request(LGMessages.URI.rewind)
        case .fastForward: .request(LGMessages.URI.fastForward)
        // The TV can only be turned off over the network; on needs Wake-on-LAN.
        case .power, .powerOff: .request(LGMessages.URI.turnOff)
        case .search, .previous, .next, .playPause, .launchApp, .text, .backspace, .enter:
            nil
        }
    }

    static func supports(_ command: TVCommand) -> Bool {
        switch command {
        case .playPause, .launchApp, .text, .backspace, .enter: true
        default: action(for: command) != nil
        }
    }
}

enum LGRegistration: Equatable, Sendable {
    /// The TV is showing its accept prompt.
    case prompt
    case registered(clientKey: String?)
    case error(String)
}

struct LGResponse {
    let id: String?
    let type: String
    let payload: [String: Any]
    let error: String?

    var succeeded: Bool {
        type == "response" && (payload["returnValue"] as? Bool ?? true)
    }
}

struct LGLaunchPoint: Equatable, Sendable {
    let id: String
    let title: String
}

enum LGMessages {
    static let securePort = 3001
    static let plainPort = 3000
    static let registerID = "register_0"

    enum URI {
        static let volumeUp = "ssap://audio/volumeUp"
        static let volumeDown = "ssap://audio/volumeDown"
        static let setMute = "ssap://audio/setMute"
        static let getVolume = "ssap://audio/getVolume"
        static let channelUp = "ssap://tv/channelUp"
        static let channelDown = "ssap://tv/channelDown"
        static let turnOff = "ssap://system/turnOff"
        static let play = "ssap://media.controls/play"
        static let pause = "ssap://media.controls/pause"
        static let stop = "ssap://media.controls/stop"
        static let rewind = "ssap://media.controls/rewind"
        static let fastForward = "ssap://media.controls/fastForward"
        static let launch = "ssap://system.launcher/launch"
        static let listLaunchPoints = "ssap://com.webos.applicationManager/listLaunchPoints"
        static let insertText = "ssap://com.webos.service.ime/insertText"
        static let deleteCharacters = "ssap://com.webos.service.ime/deleteCharacters"
        static let sendEnterKey = "ssap://com.webos.service.ime/sendEnterKey"
        static let pointerInputSocket = "ssap://com.webos.service.networkinput/getPointerInputSocket"
    }

    /// wss on 3001 is required on newer webOS (self-signed cert); older TVs
    /// only listen on plain ws 3000.
    static func socketURL(host: String, secure: Bool, port: Int? = nil) -> URL? {
        let host = SamsungMessages.hostForURL(host)
        let port = port ?? (secure ? securePort : plainPort)
        return URL(string: "\(secure ? "wss" : "ws")://\(host):\(port)")
    }

    static func register(clientKey: String?) -> String {
        var payload: [String: Any] = [
            "forcePairing": false,
            "pairingType": "PROMPT",
            "manifest": manifest
        ]
        if let clientKey, !clientKey.isEmpty {
            payload["client-key"] = clientKey
        }
        return DriverJSON.string(["type": "register", "id": registerID, "payload": payload])
    }

    static func request(id: String, uri: String, payload: [String: Any]? = nil) -> String {
        var message: [String: Any] = ["type": "request", "id": id, "uri": uri]
        if let payload {
            message["payload"] = payload
        }
        return DriverJSON.string(message)
    }

    static func insertText(id: String, text: String) -> String {
        request(id: id, uri: URI.insertText, payload: ["text": text, "replace": 0])
    }

    static func deleteCharacters(id: String, count: Int = 1) -> String {
        request(id: id, uri: URI.deleteCharacters, payload: ["count": count])
    }

    static func launch(id: String, appID: String) -> String {
        request(id: id, uri: URI.launch, payload: ["id": appID])
    }

    /// A key press on the pointer-input socket (not JSON).
    static func button(_ name: String) -> String {
        "type:button\nname:\(name)\n\n"
    }

    static func messageID(in text: String) -> String? {
        DriverJSON.object(text)?["id"] as? String
    }

    static func response(in text: String) -> LGResponse? {
        guard let object = DriverJSON.object(text), let type = object["type"] as? String else {
            return nil
        }
        return LGResponse(
            id: object["id"] as? String,
            type: type,
            payload: (object["payload"] as? [String: Any]) ?? [:],
            error: object["error"] as? String
        )
    }

    static func registration(in text: String) -> LGRegistration? {
        guard let response = response(in: text), response.id == registerID else { return nil }
        switch response.type {
        case "registered":
            return .registered(clientKey: response.payload["client-key"] as? String)
        case "response":
            return response.payload["pairingType"] as? String == "PROMPT" ? .prompt : nil
        case "error":
            return .error(response.error ?? "The TV refused the connection.")
        default:
            return nil
        }
    }

    static func launchPoints(in response: LGResponse) -> [LGLaunchPoint] {
        guard let list = response.payload["launchPoints"] as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
            return LGLaunchPoint(id: id, title: (entry["title"] as? String) ?? id)
        }
    }

    static func pointerSocketURL(in response: LGResponse) -> URL? {
        (response.payload["socketPath"] as? String).flatMap(URL.init(string:))
    }

    /// The pairing manifest every open-source SSAP client sends. The signed
    /// block and its signature are LG's published test manifest; the TV
    /// checks them, so their values must not change.
    static let manifestJSON = #"""
    {
      "manifestVersion": 1,
      "appVersion": "1.1",
      "signed": {
        "created": "20140509",
        "appId": "com.lge.test",
        "vendorId": "com.lge",
        "localizedAppNames": {
          "": "LG Remote App",
          "ko-KR": "리모컨 앱",
          "zxx-XX": "ЛГ Rэмotэ AПП"
        },
        "localizedVendorNames": { "": "LG Electronics" },
        "permissions": [
          "TEST_SECURE", "CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD",
          "READ_INSTALLED_APPS", "READ_LGE_SDX", "READ_NOTIFICATIONS", "SEARCH",
          "WRITE_SETTINGS", "WRITE_NOTIFICATION_ALERT", "CONTROL_POWER",
          "READ_CURRENT_CHANNEL", "READ_RUNNING_APPS", "READ_UPDATE_INFO",
          "UPDATE_FROM_REMOTE_APP", "READ_LGE_TV_INPUT_EVENTS", "READ_TV_CURRENT_TIME"
        ],
        "serial": "2f930e2d2cfe083771f68e4fe7bb07"
      },
      "permissions": [
        "LAUNCH", "LAUNCH_WEBAPP", "APP_TO_APP", "CLOSE", "TEST_OPEN", "TEST_PROTECTED",
        "CONTROL_AUDIO", "CONTROL_DISPLAY", "CONTROL_INPUT_JOYSTICK",
        "CONTROL_INPUT_MEDIA_RECORDING", "CONTROL_INPUT_MEDIA_PLAYBACK", "CONTROL_INPUT_TV",
        "CONTROL_POWER", "CONTROL_TV_SCREEN", "READ_APP_STATUS", "READ_CURRENT_CHANNEL",
        "READ_INPUT_DEVICE_LIST", "READ_NETWORK_STATE", "READ_RUNNING_APPS",
        "READ_TV_CHANNEL_LIST", "WRITE_NOTIFICATION_TOAST", "READ_POWER_STATE",
        "READ_COUNTRY_INFO", "CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD",
        "READ_INSTALLED_APPS", "READ_SETTINGS"
      ],
      "signatures": [
        {
          "signatureVersion": 1,
          "signature": "eyJhbGdvcml0aG0iOiJSU0EtU0hBMjU2Iiwia2V5SWQiOiJ0ZXN0LXNpZ25pbmctY2VydCIsInNpZ25hdHVyZVZlcnNpb24iOjF9.hrVRgjCwXVvE2OOSpDZ58hR+59aFNwYDyjQgKk3auukd7pcegmE2CzPCa0bJ0ZsRAcKkCTJrWo5iDzNhMBWRyaMOv5zWSrthlf7G128qvIlpMT0YNY+n/FaOHE73uLrS/g7swl3/qH/BGFG2Hu4RlL48eb3lLKqTt2xKHdCs6Cd4RMfJPYnzgvI4BNrFUKsjkcu+WD4OO2A27Pq1n50cMchmcaXadJhGrOqH5YmHdOCj5NSHzJYrsW0HPlpuAx/ECMeIZYDh6RMqaFM2DXzdKX9NmmyqzJ3o/0lkk/N97gfVRLW5hA29yeAwaCViZNCP8iC9aO0q9fQojoa7NQnAtw=="
        }
      ]
    }
    """#

    static var manifest: [String: Any] {
        DriverJSON.object(manifestJSON) ?? [:]
    }
}
