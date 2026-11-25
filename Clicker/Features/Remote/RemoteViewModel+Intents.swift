import Foundation

// The entry point for Siri, Shortcuts, widgets, controls and the Live Activity.
// Kept apart from RemoteViewModel.swift so the remote itself stays untouched.

extension RemoteViewModel {
    /// Sends a command and throws unless it actually reached the TV.
    func perform(_ command: TVCommand) async throws {
        switch state {
        case .disconnected, .failed:
            // A key from the Lock Screen is a good reason to try again.
            await retry()
        case .connecting, .pairing, .awaitingCode, .connected:
            break
        }

        guard isConnected else {
            throw RemoteIntentError.notConnected(tvName: device.name)
        }

        // `transmit` sets `errorMessage` on failure and clears it on success.
        await send(command)
        if errorMessage != nil {
            throw RemoteIntentError.sendFailed(tvName: device.name)
        }
    }
}
