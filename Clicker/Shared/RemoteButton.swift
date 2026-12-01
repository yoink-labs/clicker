import AppIntents
import Foundation

/// The keys Siri, Shortcuts, widgets and controls can press. Raw values are
/// `TVCommand.token`s, so saved shortcuts stay valid as long as tokens do.
enum RemoteButton: String, AppEnum, CaseIterable, Sendable {
    case playPause = "play-or-pause"
    case mute = "mute"
    case volumeUp = "volume-up"
    case volumeDown = "volume-down"
    case home = "home"
    case back = "back"
    case ok = "ok"
    case up = "up"
    case down = "down"
    case left = "left"
    case right = "right"
    case power = "power"
    case channelUp = "channel-up"
    case channelDown = "channel-down"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "TV Key"

    static let caseDisplayRepresentations: [RemoteButton: DisplayRepresentation] = [
        .playPause: DisplayRepresentation(title: "Play/Pause", image: .init(systemName: "playpause.fill")),
        .mute: DisplayRepresentation(title: "Mute", image: .init(systemName: "speaker.slash.fill")),
        .volumeUp: DisplayRepresentation(title: "Volume Up", image: .init(systemName: "speaker.plus.fill")),
        .volumeDown: DisplayRepresentation(title: "Volume Down", image: .init(systemName: "speaker.minus.fill")),
        .home: DisplayRepresentation(title: "Home", image: .init(systemName: "house.fill")),
        .back: DisplayRepresentation(title: "Back", image: .init(systemName: "arrow.uturn.backward")),
        .ok: DisplayRepresentation(title: "OK", image: .init(systemName: "checkmark.circle.fill")),
        .up: DisplayRepresentation(title: "Up", image: .init(systemName: "chevron.up")),
        .down: DisplayRepresentation(title: "Down", image: .init(systemName: "chevron.down")),
        .left: DisplayRepresentation(title: "Left", image: .init(systemName: "chevron.left")),
        .right: DisplayRepresentation(title: "Right", image: .init(systemName: "chevron.right")),
        .power: DisplayRepresentation(title: "Power", image: .init(systemName: "power")),
        .channelUp: DisplayRepresentation(title: "Channel Up", image: .init(systemName: "chevron.up.square")),
        .channelDown: DisplayRepresentation(title: "Channel Down", image: .init(systemName: "chevron.down.square"))
    ]

    var command: TVCommand {
        switch self {
        case .playPause: .playPause
        case .mute: .mute
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .home: .home
        case .back: .back
        case .ok: .select
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .power: .power
        case .channelUp: .channelUp
        case .channelDown: .channelDown
        }
    }

    init?(command: TVCommand) {
        self.init(rawValue: command.token)
    }

    /// The name used in dialogs and accessibility labels.
    var title: String {
        switch self {
        case .playPause: "Play/Pause"
        case .mute: "Mute"
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .home: "Home"
        case .back: "Back"
        case .ok: "OK"
        case .up: "Up"
        case .down: "Down"
        case .left: "Left"
        case .right: "Right"
        case .power: "Power"
        case .channelUp: "Channel Up"
        case .channelDown: "Channel Down"
        }
    }

    var symbolName: String {
        switch self {
        case .playPause: "playpause.fill"
        case .mute: "speaker.slash.fill"
        case .volumeUp: "speaker.plus.fill"
        case .volumeDown: "speaker.minus.fill"
        case .home: "house.fill"
        case .back: "arrow.uturn.backward"
        case .ok: "checkmark.circle.fill"
        case .up: "chevron.up"
        case .down: "chevron.down"
        case .left: "chevron.left"
        case .right: "chevron.right"
        case .power: "power"
        case .channelUp: "chevron.up.square"
        case .channelDown: "chevron.down.square"
        }
    }
}
