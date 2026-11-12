import Foundation

enum TVCommandKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case navigation
    case volume
    case channel
    case media
    case apps
    case text
    case system

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .navigation: "Navigation"
        case .volume: "Volume"
        case .channel: "Channels"
        case .media: "Playback"
        case .apps: "Apps"
        case .text: "Text"
        case .system: "Power"
        }
    }
}

enum TVCommand: Hashable, Codable, Sendable {
    case up
    case down
    case left
    case right
    case select
    case back
    case home
    case menu
    case volumeUp
    case volumeDown
    case mute
    case channelUp
    case channelDown
    case power
    case playPause
    case rewind
    case fastForward
    case launchApp(String)
    case text(String)

    var kind: TVCommandKind {
        switch self {
        case .up, .down, .left, .right, .select, .back, .home, .menu:
            .navigation
        case .volumeUp, .volumeDown, .mute:
            .volume
        case .channelUp, .channelDown:
            .channel
        case .playPause, .rewind, .fastForward:
            .media
        case .launchApp:
            .apps
        case .text:
            .text
        case .power:
            .system
        }
    }

    /// Spoken and written name. Used for VoiceOver and the last-command line.
    var label: String {
        switch self {
        case .up: "Up"
        case .down: "Down"
        case .left: "Left"
        case .right: "Right"
        case .select: "OK"
        case .back: "Back"
        case .home: "Home"
        case .menu: "Menu"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .channelUp: "Channel up"
        case .channelDown: "Channel down"
        case .power: "Power"
        case .playPause: "Play or pause"
        case .rewind: "Rewind"
        case .fastForward: "Fast forward"
        case .launchApp(let app): "Open \(app)"
        case .text: "Send text"
        }
    }
}
