import SwiftUI

// The design language is "after hours": a dim home-cinema room, tungsten
// light, warm cream type and brass hairlines. The palette is deliberately
// dark because the app is used in a dark room with a bright screen in front
// of it. Every token here is semantic; screens never invent raw colors.
enum Palette {
    /// The room itself. Nearly black, with a cold plum cast so it never reads flat.
    static let ink = Color(hex: 0x07060C)
    /// The deepest edge of the room, used for vignettes and launch.
    static let inkDeep = Color(hex: 0x040308)
    /// A raised surface: cards, sheets, the stage.
    static let velvet = Color(hex: 0x12101B)
    /// A surface on top of a surface: keys, chips, rows.
    static let velvetHi = Color(hex: 0x1C1828)
    /// The primary text color: warm, paper-like, never pure white.
    static let cream = Color(hex: 0xF7F0E6)
    /// Secondary text and quiet icons.
    static let mist = Color(hex: 0xADA5BC)
    /// Tertiary text, dividers, disabled states.
    static let dim = Color(hex: 0x766C86)
    /// Tungsten. The one accent: the remote's LED, the active key, the signal.
    static let gold = Color(hex: 0xF0B75E)
    /// A darker brass for gradients and pressed states.
    static let goldDeep = Color(hex: 0xB27A2C)
    /// A live connection.
    static let signal = Color(hex: 0x7BE0C0)
    /// Something went wrong.
    static let alert = Color(hex: 0xFF9A86)

    /// A hairline that reads on every surface.
    static let hairline = Color.white.opacity(0.09)
    static let hairlineStrong = Color.white.opacity(0.16)
}

enum Typography {
    /// Editorial moments: onboarding headlines, the stage caption, section titles.
    static func display(_ style: Font.TextStyle = .largeTitle) -> Font {
        .system(style, design: .serif, weight: .semibold)
    }

    static func title(_ style: Font.TextStyle = .title2) -> Font {
        .system(style, design: .serif, weight: .medium)
    }

    static let body = Font.system(.body)
    static let bodyEmphasis = Font.system(.body, weight: .medium)
    static let label = Font.system(.subheadline, weight: .medium)
    static let caption = Font.system(.caption, weight: .medium)
    static let caption2 = Font.system(.caption2, weight: .medium)

    /// Numbers and key glyphs: rounded, tabular, a little mechanical.
    static func numeric(_ style: Font.TextStyle = .title3) -> Font {
        .system(style, design: .rounded, weight: .semibold).monospacedDigit()
    }

    static func key(_ style: Font.TextStyle = .title3) -> Font {
        .system(style, design: .rounded, weight: .semibold)
    }
}

enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 44
    static let huge: CGFloat = 64
}

enum Radius {
    static let s: CGFloat = 10
    static let m: CGFloat = 16
    static let l: CGFloat = 22
    static let xl: CGFloat = 28
    static let xxl: CGFloat = 36
    static let stage: CGFloat = 40
}

enum Motion {
    /// A key going down and coming back up.
    static let press = Animation.spring(response: 0.26, dampingFraction: 0.62)
    /// A panel or row arriving.
    static let settle = Animation.spring(response: 0.48, dampingFraction: 0.86)
    /// A larger reveal: onboarding steps, the stage.
    static let reveal = Animation.spring(response: 0.62, dampingFraction: 0.90)
    /// The ring that leaves a key when it is pressed.
    static let ripple = Animation.easeOut(duration: 0.62)
    /// Slow, breathing light behind the 3D stage.
    static let breathe = Animation.easeInOut(duration: 3.2).repeatForever(autoreverses: true)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension View {
    /// Applies an animation unless the person has asked for reduced motion.
    func motion(_ animation: Animation, value: some Equatable, reduceMotion: Bool) -> some View {
        self.animation(reduceMotion ? nil : animation, value: value)
    }
}
