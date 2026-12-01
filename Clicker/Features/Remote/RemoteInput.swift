import SwiftUI

/// How a control reaches the TV. The remote screen fills this in once and
/// every key below reads it from the environment, so a key only has to know
/// its command.
struct RemoteInput: Sendable {
    var press: @MainActor @Sendable (TVCommand) -> Void = { _ in }
    /// `true` when a finger lands on a repeating key, `false` when it lifts.
    var hold: @MainActor @Sendable (TVCommand, Bool) -> Void = { _, _ in }
    var supports: @MainActor @Sendable (TVCommand) -> Bool = { _ in true }
}

extension RemoteInput {
    @MainActor
    init(model: RemoteViewModel) {
        self.init(
            press: { [weak model] in model?.press($0) },
            hold: { [weak model] command, isDown in
                if isDown {
                    model?.beginHold(command)
                } else {
                    model?.endHold()
                }
            },
            supports: { [weak model] in model?.supports($0) ?? true }
        )
    }
}

extension EnvironmentValues {
    @Entry var remoteInput = RemoteInput()
}

/// The three faces of the remote.
enum RemoteMode: String, CaseIterable, Identifiable {
    case buttons
    case touchpad
    case numbers

    var id: String { rawValue }

    var title: String {
        switch self {
        case .buttons: "Buttons"
        case .touchpad: "Touchpad"
        case .numbers: "Numbers"
        }
    }

    var systemImage: String {
        switch self {
        case .buttons: "circle.grid.cross"
        case .touchpad: "hand.draw"
        case .numbers: "circle.grid.3x3"
        }
    }
}
