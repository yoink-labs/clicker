import Foundation

enum ADBError: LocalizedError, Equatable, Sendable {
    case connectionFailed(String)
    case protocolError(String)
    case timedOut
    case pairingTimedOut
    case notConnected
    case authFailed
    case keychain(String)
    case shellFailed(String)

    var errorDescription: String? {
        switch self {
        case .connectionFailed(let reason):
            reason
        case .protocolError(let reason):
            "The TV sent something Clicker didn't understand. \(reason)"
        case .timedOut:
            "The TV didn't answer in time."
        case .pairingTimedOut:
            "The TV didn't allow Clicker. Check the prompt on your TV and try again."
        case .notConnected:
            "The TV isn't connected."
        case .authFailed:
            "Clicker couldn't prove it is allowed to control this TV. Try again and allow the prompt on the TV."
        case .keychain(let reason):
            "Clicker couldn't store its pairing key. \(reason)"
        case .shellFailed(let reason):
            "The TV rejected the command. \(reason)"
        }
    }
}
