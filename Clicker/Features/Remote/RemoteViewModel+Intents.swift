import Foundation

// The entry point for Siri, Shortcuts, widgets, controls and the Live Activity.
// Kept apart from RemoteViewModel.swift so the remote itself stays untouched.

extension RemoteViewModel {
    /// Sends a command and throws unless it actually reached the TV.
    func perform(_ command: TVCommand) async throws {
        try await connectForIntent()
        guard await send(command) else {
            throw RemoteIntentError.sendFailed(tvName: device.name)
        }
    }
}
