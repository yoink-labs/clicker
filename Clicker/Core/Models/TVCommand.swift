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
        case .system: "System"
        }
    }
}

/// The four colour keys on a broadcast remote. They drive teletext, guides and
/// some app menus.
enum TVColorKey: String, CaseIterable, Codable, Sendable {
    case red
    case green
    case yellow
    case blue
}

/// Every key the app can send. Drivers map what they support and throw
/// `TVControllerError.unsupported` for the rest; the UI asks
/// `TVController.supports(_:)` to dim keys a TV does not have.
enum TVCommand: Hashable, Codable, Sendable {
    // Navigation
    case up
    case down
    case left
    case right
    case select
    case back
    case home
    case menu
    case info
    case guide
    case settings
    case search
    case input

    // Volume and channels
    case volumeUp
    case volumeDown
    case mute
    case channelUp
    case channelDown
    case digit(Int)
    case color(TVColorKey)

    // Playback
    case playPause
    case play
    case pause
    case stop
    case rewind
    case fastForward
    case previous
    case next

    // System
    case power
    case powerOff

    // Apps and text
    case launchApp(String)
    case text(String)
    case backspace
    case enter

    var kind: TVCommandKind {
        switch self {
        case .up, .down, .left, .right, .select, .back, .home, .menu,
             .info, .guide, .settings, .search, .input:
            .navigation
        case .volumeUp, .volumeDown, .mute:
            .volume
        case .channelUp, .channelDown, .digit, .color:
            .channel
        case .playPause, .play, .pause, .stop, .rewind, .fastForward, .previous, .next:
            .media
        case .launchApp:
            .apps
        case .text, .backspace, .enter:
            .text
        case .power, .powerOff:
            .system
        }
    }

    /// Keys that make sense to repeat while a finger is held down.
    var repeatsWhenHeld: Bool {
        switch self {
        case .up, .down, .left, .right, .volumeUp, .volumeDown,
             .channelUp, .channelDown, .backspace, .rewind, .fastForward:
            true
        default:
            false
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
        case .info: "Info"
        case .guide: "Guide"
        case .settings: "TV settings"
        case .search: "Search"
        case .input: "Input"
        case .volumeUp: "Volume up"
        case .volumeDown: "Volume down"
        case .mute: "Mute"
        case .channelUp: "Channel up"
        case .channelDown: "Channel down"
        case .digit(let value): "\(value)"
        case .color(let key): key.rawValue.capitalized
        case .playPause: "Play or pause"
        case .play: "Play"
        case .pause: "Pause"
        case .stop: "Stop"
        case .rewind: "Rewind"
        case .fastForward: "Fast forward"
        case .previous: "Previous"
        case .next: "Next"
        case .power: "Power"
        case .powerOff: "Turn off"
        case .launchApp(let app): "Open \(app)"
        case .text: "Send text"
        case .backspace: "Delete"
        case .enter: "Enter"
        }
    }

    /// A short, stable id for App Intents, widgets and persistence.
    var token: String {
        switch self {
        case .digit(let value): "digit-\(value)"
        case .color(let key): "color-\(key.rawValue)"
        case .launchApp(let id): "app-\(id)"
        case .text: "text"
        default: label.lowercased().replacingOccurrences(of: " ", with: "-")
        }
    }

    /// Simple keys that can be named by a token, for intents and widgets.
    static let namedKeys: [TVCommand] = [
        .up, .down, .left, .right, .select, .back, .home, .menu, .info, .guide,
        .settings, .search, .input, .volumeUp, .volumeDown, .mute, .channelUp,
        .channelDown, .playPause, .play, .pause, .stop, .rewind, .fastForward,
        .previous, .next, .power, .powerOff
    ]

    init?(token: String) {
        if token.hasPrefix("digit-"), let value = Int(token.dropFirst(6)), (0...9).contains(value) {
            self = .digit(value)
            return
        }
        if token.hasPrefix("color-"), let key = TVColorKey(rawValue: String(token.dropFirst(6))) {
            self = .color(key)
            return
        }
        if token.hasPrefix("app-") {
            self = .launchApp(String(token.dropFirst(4)))
            return
        }
        guard let match = Self.namedKeys.first(where: { $0.token == token }) else { return nil }
        self = match
    }
}
