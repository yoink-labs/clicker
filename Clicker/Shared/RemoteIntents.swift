import AppIntents
import Foundation

// Button intents conform to `LiveActivityIntent`: when a widget, control or
// Live Activity button runs one, the system performs it in the app's process,
// where the remote and its network connection live.

/// Presses a key, then reports exactly what happened.
@MainActor
enum RemoteIntentRunner {
    static func press(_ key: RemoteButton) async throws -> String {
        let tvName = try await RemoteIntentBridge.send(key.command)
        return "Sent \(key.title) to \(tvName)."
    }
}

struct SendRemoteKeyIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Press TV Remote Key"
    static let description = IntentDescription("Presses one key on the TV Clicker is connected to.")

    @Parameter(title: "Key", default: .playPause)
    var key: RemoteButton

    static var parameterSummary: some ParameterSummary {
        Summary("Press \(\.$key) on the TV")
    }

    init() {}

    init(key: RemoteButton) {
        self.key = key
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await RemoteIntentRunner.press(key)
        return .result(dialog: "\(message)")
    }
}

struct PlayPauseTVIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Play or Pause the TV"
    static let description = IntentDescription("Toggles play and pause on the TV Clicker is connected to.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await RemoteIntentRunner.press(.playPause)
        return .result(dialog: "\(message)")
    }
}

struct MuteTVIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mute the TV"
    static let description = IntentDescription("Toggles mute on the TV Clicker is connected to.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await RemoteIntentRunner.press(.mute)
        return .result(dialog: "\(message)")
    }
}

struct VolumeUpTVIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Turn the TV Up"
    static let description = IntentDescription("Raises the volume one step on the TV Clicker is connected to.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await RemoteIntentRunner.press(.volumeUp)
        return .result(dialog: "\(message)")
    }
}

struct VolumeDownTVIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Turn the TV Down"
    static let description = IntentDescription("Lowers the volume one step on the TV Clicker is connected to.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try await RemoteIntentRunner.press(.volumeDown)
        return .result(dialog: "\(message)")
    }
}

/// Brings Clicker to the front on the remote. Compiled into both targets so a
/// Control Center control can open the app.
struct OpenRemoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open TV Remote"
    static let description = IntentDescription("Opens Clicker on the remote.")
    static let openAppWhenRun = true

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        .result()
    }
}
