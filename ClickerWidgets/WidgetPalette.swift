import SwiftUI

/// The few colours the extension needs, copied from the app's `Palette`
/// (Clicker/DesignSystem/Tokens/Theme.swift). Keep the values in sync.
enum WidgetPalette {
    static let ink = Color(widgetHex: 0x07060C)
    static let velvet = Color(widgetHex: 0x12101B)
    static let velvetHi = Color(widgetHex: 0x1C1828)
    static let cream = Color(widgetHex: 0xF7F0E6)
    static let mist = Color(widgetHex: 0xADA5BC)
    static let dim = Color(widgetHex: 0x766C86)
    static let gold = Color(widgetHex: 0xF0B75E)
    static let goldDeep = Color(widgetHex: 0xB27A2C)
    static let signal = Color(widgetHex: 0x7BE0C0)
    static let alert = Color(widgetHex: 0xFF9A86)
    static let hairline = Color.white.opacity(0.09)

    /// The room: a dim plum-black with a faint tungsten glow from the top.
    static var room: some View {
        ZStack {
            LinearGradient(colors: [velvet, ink], startPoint: .top, endPoint: .bottom)
            RadialGradient(
                colors: [gold.opacity(0.16), .clear],
                center: .top,
                startRadius: 0,
                endRadius: 180
            )
        }
    }
}

extension Color {
    init(widgetHex hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

/// A round remote key that runs a button intent in the app's process.
struct WidgetKeyButton: View {
    let key: RemoteButton
    var size: CGFloat = 44
    var prominent = false

    var body: some View {
        Button(intent: SendRemoteKeyIntent(key: key)) {
            Image(systemName: key.symbolName)
                .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                .foregroundStyle(prominent ? WidgetPalette.ink : WidgetPalette.cream)
                .frame(maxWidth: .infinity, minHeight: size, maxHeight: size)
                .background {
                    RoundedRectangle(cornerRadius: size * 0.36, style: .continuous)
                        .fill(prominent ? AnyShapeStyle(goldFill) : AnyShapeStyle(WidgetPalette.velvetHi))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.36, style: .continuous)
                        .strokeBorder(prominent ? WidgetPalette.gold.opacity(0.5) : WidgetPalette.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key.title)
    }

    private var goldFill: LinearGradient {
        LinearGradient(
            colors: [WidgetPalette.gold, WidgetPalette.goldDeep],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// The small "Clicker" wordmark row at the top of a widget.
struct WidgetHeader: View {
    var subtitle: String? = "Quick remote"

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "av.remote.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(WidgetPalette.gold)
            Text("Clicker")
                .font(.system(.subheadline, design: .serif, weight: .semibold))
                .foregroundStyle(WidgetPalette.cream)
            Spacer(minLength: 4)
            if let subtitle {
                Text(subtitle)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(WidgetPalette.mist)
                    .lineLimit(1)
            }
        }
    }
}
