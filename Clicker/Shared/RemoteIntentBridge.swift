import Foundation

// Compiled into both the app and the ClickerWidgets extension.
//
// Every button intent conforms to `LiveActivityIntent`, so the system runs
// `perform()` in the app's process (launching it in the background if needed),
// even when the tap came from a widget, a control or a Live Activity. The app
// installs `handler` at launch. Inside the extension nobody installs it, so a
// stray run there fails with a clear message instead of pretending to work.

/// The one seam between system surfaces and the live remote.
@MainActor
enum RemoteIntentBridge {
    /// Sends a command to the connected TV and returns that TV's name.
    typealias Handler = @MainActor (TVCommand) async throws -> String

    static var handler: Handler?

    /// Returns the name of the TV the command reached.
    static func send(_ command: TVCommand) async throws -> String {
        guard let handler else { throw RemoteIntentError.appUnavailable }
        return try await handler(command)
    }
}

/// Honest failures. Siri and Shortcuts show the message as-is.
enum RemoteIntentError: Error, Equatable, Sendable, LocalizedError, CustomLocalizedStringResourceConvertible {
    /// The intent ran somewhere the remote does not live (the widget extension).
    case appUnavailable
    /// No TV is picked in the app right now.
    case noTV
    /// A TV is picked but the app could not connect to it.
    case notConnected(tvName: String)
    /// The TV is connected but the key did not land.
    case sendFailed(tvName: String)
    /// The TV is waiting for the person to allow Clicker or type a code.
    case needsPairing(tvName: String)

    var message: String {
        switch self {
        case .appUnavailable:
            "Clicker couldn't reach its remote. Open Clicker and try again."
        case .noTV:
            "No TV connected — open Clicker to pick one."
        case .notConnected(let tvName):
            "\(tvName) isn't connected — open Clicker to reconnect."
        case .sendFailed(let tvName):
            "That key didn't reach \(tvName)."
        case .needsPairing(let tvName):
            "\(tvName) needs to be paired — open Clicker to finish."
        }
    }

    var errorDescription: String? { message }

    var localizedStringResource: LocalizedStringResource {
        "\(message)"
    }
}
