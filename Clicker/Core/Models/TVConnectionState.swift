import Foundation

enum TVConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    /// Waiting for the person to allow Clicker on the TV itself.
    case pairing
    /// The TV shows a code; the person types it into Clicker.
    case awaitingCode
    case connected
    case failed(String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var isBusy: Bool {
        switch self {
        case .connecting, .pairing, .awaitingCode: true
        default: false
        }
    }

    var label: String {
        switch self {
        case .disconnected: "Not connected"
        case .connecting: "Connecting…"
        case .pairing: "Waiting for your TV"
        case .awaitingCode: "Enter the code on your TV"
        case .connected: "Connected"
        case .failed: "Couldn't connect"
        }
    }
}

enum TVControllerError: LocalizedError, Equatable, Sendable {
    case notConnected
    case unsupported(String)
    case timedOut
    case rejected(String)

    var errorDescription: String? {
        switch self {
        case .notConnected:
            "The TV isn't connected."
        case .unsupported(let reason):
            reason
        case .timedOut:
            "The TV didn't answer in time."
        case .rejected(let reason):
            reason
        }
    }
}
