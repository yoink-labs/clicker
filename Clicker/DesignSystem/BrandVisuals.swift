import SwiftUI

extension TVBrand {
    var monogram: String {
        switch self {
        case .fireTV: "F"
        case .roku: "R"
        case .samsung: "S"
        case .lg: "LG"
        case .androidTV: "G"
        case .vizio: "V"
        case .sony: "S"
        case .demo: "D"
        case .unknown: "TV"
        }
    }

    var symbolName: String {
        switch self {
        case .androidTV: "sparkles.tv"
        case .fireTV: "flame"
        case .demo: "sparkles"
        default: "tv"
        }
    }

    var tint: Color {
        switch self {
        case .fireTV: Color(hex: 0x6FD3E8)
        case .roku: Color(hex: 0xB48CFF)
        case .samsung: Color(hex: 0x7FA8FF)
        case .lg: Color(hex: 0xE07CC8)
        case .androidTV: Color(hex: 0x8FE0A8)
        case .vizio: Color(hex: 0xFFB067)
        case .sony: Color(hex: 0xD8D8E0)
        case .demo: Palette.gold
        case .unknown: Palette.mist
        }
    }

    /// Brands with a driver in this build. Every brand is free; this is a
    /// build-status signal, not a paywall. Fire TV lands in this branch; Roku
    /// flips when its own driver lands.
    var hasDriver: Bool {
        self == .fireTV || self == .roku
    }
}

extension TVAppTint {
    var color: Color {
        switch self {
        case .red: Color(hex: 0xE05B4E)
        case .teal: Color(hex: 0x2FA8A0)
        case .blue: Color(hex: 0x4E7FE0)
        case .green: Color(hex: 0x5FB868)
        case .gold: Color(hex: 0xE0A94E)
        case .plum: Color(hex: 0x9A6BC4)
        case .slate: Color(hex: 0x6B7A90)
        }
    }
}

extension TVCommandKind {
    var tint: Color {
        switch self {
        case .navigation: Palette.gold
        case .volume: Palette.signal
        case .channel: Color(hex: 0x7FA8FF)
        case .media: Color(hex: 0xB48CFF)
        case .apps: Color(hex: 0x6FD3E8)
        case .text: Palette.cream
        case .system: Palette.alert
        }
    }
}

extension TVCommand {
    var symbolName: String? {
        switch self {
        case .up: "chevron.up"
        case .down: "chevron.down"
        case .left: "chevron.left"
        case .right: "chevron.right"
        case .select: "checkmark"
        case .back: "arrow.uturn.backward"
        case .home: "house"
        case .menu: "line.3.horizontal"
        case .volumeUp: "speaker.plus"
        case .volumeDown: "speaker.minus"
        case .mute: "speaker.slash"
        case .channelUp: "chevron.up"
        case .channelDown: "chevron.down"
        case .power: "power"
        case .playPause: "playpause"
        case .rewind: "backward"
        case .fastForward: "forward"
        case .launchApp: "app"
        case .text: "keyboard"
        case .info: "info.circle"
        case .guide: "list.bullet.rectangle"
        case .settings: "gearshape"
        case .search: "magnifyingglass"
        case .input: "rectangle.on.rectangle"
        case .digit: nil
        case .color: "circle.fill"
        case .play: "play.fill"
        case .pause: "pause.fill"
        case .stop: "stop.fill"
        case .previous: "backward.end.fill"
        case .next: "forward.end.fill"
        case .powerOff: "power.circle"
        case .backspace: "delete.left"
        case .enter: "return"
        }
    }
}
