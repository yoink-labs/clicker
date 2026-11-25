import Foundation

// The remote-control messages on port 6466. Field numbers follow
// `remotemessage.proto` as published in androidtvremote2 (Apache-2.0), which
// took it from louis49/androidtv-remote. Every message is a `RemoteMessage`
// with the payload in one field.
//
// Untested against real hardware: the bytes are checked against hand-computed
// encodings in the unit tests only.

/// Capability bits exchanged in `RemoteConfigure.code1` and
/// `RemoteSetActive.active`.
struct AndroidTVFeatures: OptionSet, Sendable, Hashable {
    let rawValue: Int32

    static let ping = AndroidTVFeatures(rawValue: 1 << 0)
    static let key = AndroidTVFeatures(rawValue: 1 << 1)
    static let ime = AndroidTVFeatures(rawValue: 1 << 2)
    static let voice = AndroidTVFeatures(rawValue: 1 << 3)
    static let power = AndroidTVFeatures(rawValue: 1 << 5)
    static let volume = AndroidTVFeatures(rawValue: 1 << 6)
    static let appLink = AndroidTVFeatures(rawValue: 1 << 9)

    /// What Clicker asks for. Voice is left out: there is no microphone path.
    static let clicker: AndroidTVFeatures = [.ping, .key, .ime, .power, .volume, .appLink]
}

enum AndroidTVKeyDirection: UInt64, Sendable {
    case startLong = 1
    case endLong = 2
    case short = 3
}

enum RemoteMessages {
    private enum Field {
        static let configure = 1
        static let setActive = 2
        static let error = 3
        static let pingRequest = 8
        static let pingResponse = 9
        static let keyInject = 10
        static let imeKeyInject = 20
        static let imeBatchEdit = 21
        static let imeShowRequest = 22
        static let start = 40
        static let setVolumeLevel = 50
        static let appLinkLaunchRequest = 90
    }

    private static func remote(_ field: Int, _ build: (inout ProtoWriter) -> Void) -> Data {
        var writer = ProtoWriter()
        writer.message(field, build)
        return writer.data
    }

    static func configure(
        features: AndroidTVFeatures,
        model: String,
        vendor: String,
        packageName: String,
        appVersion: String
    ) -> Data {
        remote(Field.configure) { configure in
            configure.proto3Int(1, Int64(features.rawValue))
            configure.message(2) { info in
                info.proto3String(1, model)
                info.proto3String(2, vendor)
                info.proto3Int(3, 1)  // unknown1, always 1 in known clients
                info.proto3String(4, "1")  // unknown2, always "1"
                info.proto3String(5, packageName)
                info.proto3String(6, appVersion)
            }
        }
    }

    static func setActive(features: AndroidTVFeatures) -> Data {
        remote(Field.setActive) { active in
            active.proto3Int(1, Int64(features.rawValue))
        }
    }

    static func pingResponse(_ value: Int32) -> Data {
        remote(Field.pingResponse) { response in
            response.proto3Int(1, Int64(value))
        }
    }

    static func keyInject(_ keyCode: Int, direction: AndroidTVKeyDirection = .short) -> Data {
        remote(Field.keyInject) { inject in
            inject.proto3Int(1, Int64(keyCode))
            inject.uint(2, direction.rawValue)
        }
    }

    static func appLink(_ link: String) -> Data {
        remote(Field.appLinkLaunchRequest) { request in
            request.proto3String(1, link)
        }
    }

    /// Replaces the focused field's text with `text`, cursor at the end. The
    /// counters must echo the ones the TV last sent for the field.
    static func imeBatchEdit(imeCounter: Int32, fieldCounter: Int32, text: String) -> Data {
        // Android strings index in UTF-16 code units.
        let cursor = Int64(text.utf16.count)
        return remote(Field.imeBatchEdit) { edit in
            edit.proto3Int(1, Int64(imeCounter))
            edit.proto3Int(2, Int64(fieldCounter))
            edit.message(3) { info in  // RemoteEditInfo
                info.proto3Int(1, 1)  // insert
                info.message(2) { object in  // RemoteImeObject
                    object.proto3Int(1, cursor)
                    object.proto3Int(2, cursor)
                    object.proto3String(3, text)
                }
            }
        }
    }

    enum Inbound: Equatable, Sendable {
        case configure(features: AndroidTVFeatures, model: String, vendor: String, version: String)
        case setActive
        case pingRequest(value: Int32)
        case start(isOn: Bool)
        /// The focused app and text field. `fieldCounter` is 0 when none.
        case imeKeyInject(appPackage: String, imeCounter: Int32, fieldCounter: Int32)
        case imeShowRequest(fieldCounter: Int32?)
        case imeBatchEdit(imeCounter: Int32, fieldCounter: Int32)
        case volume(level: Int, maximum: Int, muted: Bool)
        case error
        case other
    }

    static func parse(_ data: Data) throws -> Inbound {
        let message = try ProtoMessage(data)
        if let configure = try message.message(Field.configure) {
            let info = try configure.message(2)
            return .configure(
                features: AndroidTVFeatures(rawValue: configure.int32(1) ?? 0),
                model: info?.string(1) ?? "",
                vendor: info?.string(2) ?? "",
                version: info?.string(6) ?? ""
            )
        }
        if message.has(Field.setActive) {
            return .setActive
        }
        if let ping = try message.message(Field.pingRequest) {
            return .pingRequest(value: ping.int32(1) ?? 0)
        }
        if let start = try message.message(Field.start) {
            return .start(isOn: start.bool(1) ?? false)
        }
        if let inject = try message.message(Field.imeKeyInject) {
            let appInfo = try inject.message(1)
            let status = try inject.message(2)
            return .imeKeyInject(
                appPackage: appInfo?.string(12) ?? "",
                imeCounter: appInfo?.int32(1) ?? 0,
                fieldCounter: status?.int32(1) ?? 0
            )
        }
        if let show = try message.message(Field.imeShowRequest) {
            let status = try show.message(2)
            return .imeShowRequest(fieldCounter: status.map { $0.int32(1) ?? 0 })
        }
        if let edit = try message.message(Field.imeBatchEdit) {
            return .imeBatchEdit(imeCounter: edit.int32(1) ?? 0, fieldCounter: edit.int32(2) ?? 0)
        }
        if let volume = try message.message(Field.setVolumeLevel) {
            return .volume(
                level: Int(volume.uint(7) ?? 0),
                maximum: Int(volume.uint(6) ?? 0),
                muted: volume.bool(8) ?? false
            )
        }
        if message.has(Field.error) {
            return .error
        }
        return .other
    }
}

/// Android `KEYCODE_*` values for Clicker's keys.
enum AndroidTVKeyMap {
    static func keyCode(for command: TVCommand) -> Int? {
        switch command {
        case .up: 19
        case .down: 20
        case .left: 21
        case .right: 22
        case .select: 23
        case .back: 4
        case .home: 3
        case .menu: 82
        case .info: 165
        case .guide: 172
        case .settings: 176
        case .search: 84
        case .input: 178
        case .volumeUp: 24
        case .volumeDown: 25
        case .mute: 164
        case .channelUp: 166
        case .channelDown: 167
        case .digit(let value): (0...9).contains(value) ? 7 + value : nil
        case .color(let key):
            switch key {
            case .red: 183
            case .green: 184
            case .yellow: 185
            case .blue: 186
            }
        case .playPause: 85
        case .play: 126
        case .pause: 127
        case .stop: 86
        case .rewind: 89
        case .fastForward: 90
        case .previous: 88
        case .next: 87
        case .power: 26
        case .powerOff: 223  // KEYCODE_SLEEP: sleeps without toggling back on
        case .backspace: 67
        case .enter: 66
        case .launchApp, .text: nil
        }
    }

    /// A package name becomes a Play Store launch link; anything with a
    /// scheme (https://…, a deep link) is sent as is.
    static func appLink(for app: String) -> String {
        if app.contains("://") { return app }
        return "market://launch?id=\(app)"
    }
}

enum AndroidTVAppCatalog {
    /// The protocol can't list installed apps, so this is a fixed set of
    /// common Google TV packages.
    static let apps: [TVApp] = [
        TVApp(id: "com.google.android.youtube.tv", name: "YouTube", tint: .red, monogram: "Y", iconName: "applogo-youtube"),
        TVApp(id: "com.netflix.ninja", name: "Netflix", tint: .red, monogram: "N", iconName: "applogo-netflix"),
        TVApp(id: "com.amazon.amazonvideo.livingroom", name: "Prime Video", tint: .teal, monogram: "P", iconName: "applogo-primevideo"),
        TVApp(id: "com.disney.disneyplus", name: "Disney+", tint: .blue, monogram: "D+", iconName: "applogo-disneyplus"),
        TVApp(id: "com.wbd.stream", name: "HBO Max", tint: .plum, monogram: "M", iconName: "applogo-hbomax"),
        TVApp(id: "com.hulu.livingroomplus", name: "Hulu", tint: .green, monogram: "H", iconName: "applogo-hulu"),
        TVApp(id: "com.apple.atve.androidtv.appletv", name: "Apple TV", tint: .slate, monogram: "TV", iconName: "applogo-appletv"),
        TVApp(id: "com.plexapp.android", name: "Plex", tint: .gold, monogram: "P", iconName: "applogo-plex"),
        TVApp(id: "com.spotify.tv.android", name: "Spotify", tint: .green, monogram: "S", iconName: "applogo-spotify"),
        TVApp(id: "tv.twitch.android.app", name: "Twitch", tint: .plum, monogram: "T", iconName: "applogo-twitch")
    ]
}
