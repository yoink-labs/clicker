import Foundation

enum FireTVCommandMapper {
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
        case .volumeUp: 24
        case .volumeDown: 25
        case .mute: 164
        case .channelUp: 166
        case .channelDown: 167
        case .power: 26
        case .playPause: 85
        case .rewind: 89
        case .fastForward: 90
        case .info: 165
        case .guide: 172
        case .settings: 176
        case .search: 84
        case .input: 178
        case .digit(let value): (0...9).contains(value) ? 7 + value : nil
        case .color(let key):
            switch key {
            case .red: 183
            case .green: 184
            case .yellow: 185
            case .blue: 186
            }
        case .play: 126
        case .pause: 127
        case .stop: 86
        case .previous: 88
        case .next: 87
        case .powerOff: 223
        case .backspace: 67
        case .enter: 66
        case .launchApp, .text: nil
        }
    }

    /// Fire TV ignores the broadcast-only keys; the remote dims them.
    static func supports(_ command: TVCommand) -> Bool {
        switch command {
        case .channelUp, .channelDown, .digit, .color, .input, .guide:
            false
        default:
            true
        }
    }

    /// Android's `input text` uses `%s` for a space. Single quotes are closed,
    /// escaped and reopened so the shell passes the literal through.
    static func escapedText(_ text: String) -> String {
        var result = ""
        for character in text {
            switch character {
            case " ":
                result += "%s"
            case "'":
                result += "'\\''"
            case "\\":
                result += "\\\\"
            case "\"":
                result += "\\\""
            case "&", "|", ";", "<", ">", "(", ")", "$", "`", "!", "%":
                result += "\\\(character)"
            default:
                result.append(character)
            }
        }
        return "'\(result)'"
    }

    static func launchCommand(package: String) -> String {
        "monkey -p \(package) -c android.intent.category.LAUNCHER 1"
    }
}

enum FireTVAppCatalog {
    static let apps: [TVApp] = [
        TVApp(id: "com.amazon.avod", name: "Prime Video", tint: .teal, monogram: "P", iconName: "applogo-primevideo"),
        TVApp(id: "com.netflix.ninja", name: "Netflix", tint: .red, monogram: "N", iconName: "applogo-netflix"),
        TVApp(id: "com.amazon.firetv.youtube", name: "YouTube", tint: .red, monogram: "Y", iconName: "applogo-youtube"),
        TVApp(id: "com.disney.disneyplus", name: "Disney+", tint: .blue, monogram: "D+", iconName: "applogo-disneyplus"),
        TVApp(id: "com.plexapp.android", name: "Plex", tint: .gold, monogram: "P", iconName: "applogo-plex"),
        TVApp(id: "com.spotify.tv.android", name: "Spotify", tint: .green, monogram: "S", iconName: "applogo-spotify"),
        TVApp(id: "com.hulu.livingroomplus", name: "Hulu", tint: .green, monogram: "H", iconName: "applogo-hulu"),
        TVApp(id: "com.wbd.stream", name: "HBO Max", tint: .plum, monogram: "M", iconName: "applogo-hbomax"),
        TVApp(id: "tv.twitch.android.app", name: "Twitch", tint: .plum, monogram: "T", iconName: "applogo-twitch"),
        TVApp(id: "com.apple.atve.amazon.appletv", name: "Apple TV", tint: .slate, monogram: "TV", iconName: "applogo-appletv")
    ]
}

@MainActor
final class FireTVController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    private var client: ADBClient?
    private var key: ADBKey?
    private let transportFactory: @Sendable () -> any ADBTransport

    init(
        device: TVDevice,
        transportFactory: @escaping @Sendable () -> any ADBTransport = { TCPADBTransport() }
    ) {
        self.device = device
        self.transportFactory = transportFactory
    }

    func connect() async throws {
        await client?.close()
        client = nil
        transition(.connecting)

        do {
            let key: ADBKey
            if let existing = self.key {
                key = existing
            } else {
                key = try ADBKey.loadOrCreate()
                self.key = key
            }

            let client = ADBClient(transport: transportFactory(), key: key)
            self.client = client
            await client.setStateHandler { [weak self] state in
                self?.transition(state)
            }

            try await client.connect(host: device.host, port: device.port ?? 5555)

            if !state.isConnected {
                transition(.connected)
            }
        } catch {
            let message = Self.message(for: error, device: device)
            transition(.failed(message))
            throw error
        }
    }

    func disconnect() async {
        await client?.close()
        client = nil
        transition(.disconnected)
    }

    func send(_ command: TVCommand) async throws {
        guard let client, state.isConnected else {
            throw TVControllerError.notConnected
        }

        switch command {
        case .launchApp(let package):
            _ = try await client.shell(FireTVCommandMapper.launchCommand(package: package))
        case .text(let text):
            _ = try await client.shell("input text \(FireTVCommandMapper.escapedText(text))")
        default:
            guard let keyCode = FireTVCommandMapper.keyCode(for: command) else {
                throw TVControllerError.unsupported("That key isn't supported on Fire TV.")
            }
            _ = try await client.shell("input keyevent \(keyCode)")
        }
    }

    func supports(_ command: TVCommand) -> Bool {
        FireTVCommandMapper.supports(command)
    }

    func forgetPairing() {
        // The ADB key is shared by every Fire TV; the TV holds the trust, so
        // revoking it happens on the TV (Settings > Developer options).
    }

    func apps() async throws -> [TVApp] {
        guard let client else { return [] }
        let output = (try? await client.shell("pm list packages -3")) ?? ""
        let installed = Set(
            output.split(separator: "\n").compactMap { line -> String? in
                guard line.hasPrefix("package:") else { return nil }
                return String(line.dropFirst("package:".count))
                    .trimmingCharacters(in: .whitespaces)
            }
        )
        guard !installed.isEmpty else {
            return FireTVAppCatalog.apps
        }
        return FireTVAppCatalog.apps.filter { installed.contains($0.id) }
    }

    func ping() async -> Duration? {
        guard let client, state.isConnected else { return nil }
        let start = ContinuousClock.now
        do {
            _ = try await client.shell("echo ok")
            return ContinuousClock.now - start
        } catch {
            return nil
        }
    }

    private func transition(_ newState: TVConnectionState) {
        state = newState
        onStateChange?(newState)
    }

    private static func message(for error: Error, device: TVDevice) -> String {
        if let adb = error as? ADBError {
            switch adb {
            case .connectionFailed:
                return "Couldn't reach \(device.name) on port 5555. On the Fire TV, turn on ADB debugging in Settings › My Fire TV › Developer options."
            case .pairingTimedOut:
                return "The TV didn't allow Clicker. Check the prompt on your TV and try again."
            default:
                return adb.errorDescription ?? "Couldn't connect to the TV."
            }
        }
        return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
