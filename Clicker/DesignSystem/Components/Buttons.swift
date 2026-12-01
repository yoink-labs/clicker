import SwiftUI

struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// A physical key: it sinks when held. Used for every remote control. Give
/// it a command and holding the key repeats it (arrows, volume, channel).
struct DepthButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.94
    var depth: CGFloat = 2
    var holdCommand: TVCommand?

    func makeBody(configuration: Configuration) -> some View {
        DepthKeyBody(
            label: configuration.label,
            isPressed: configuration.isPressed,
            scale: scale,
            depth: depth,
            holdCommand: holdCommand
        )
    }
}

private struct DepthKeyBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    let scale: CGFloat
    let depth: CGFloat
    let holdCommand: TVCommand?
    @Environment(\.remoteInput) private var input

    var body: some View {
        label
            .scaleEffect(isPressed ? scale : 1)
            .offset(y: isPressed ? depth : 0)
            .brightness(isPressed ? -0.08 : 0)
            .animation(Motion.press, value: isPressed)
            .onChange(of: isPressed) { _, pressed in
                guard let holdCommand, holdCommand.repeatsWhenHeld else { return }
                input.hold(holdCommand, pressed)
            }
    }
}

struct PrimaryActionButton: View {
    let title: String
    var systemImage: String?
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(title)
            }
            .font(Typography.bodyEmphasis)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Palette.gold, Palette.goldDeep],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            .overlay {
                Capsule()
                    .strokeBorder(.white.opacity(0.24), lineWidth: 1)
            }
            .shadow(color: Palette.gold.opacity(0.25), radius: 18, x: 0, y: 10)
        }
        .buttonStyle(PressableStyle())
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.45)
    }
}

struct SecondaryActionButton: View {
    let title: String
    var systemImage: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.s) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 15, weight: .semibold))
                }
                Text(title)
            }
            .font(Typography.bodyEmphasis)
            .foregroundStyle(Palette.cream)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                Capsule().fill(Palette.velvetHi)
            }
            .overlay {
                Capsule().strokeBorder(Palette.hairlineStrong, lineWidth: 1)
            }
        }
        .buttonStyle(PressableStyle())
    }
}

struct IconButton: View {
    let systemName: String
    let label: String
    var tint: Color = Palette.cream
    var size: CGFloat = 44
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background {
                    Circle().fill(Palette.velvetHi)
                }
                .overlay {
                    Circle().strokeBorder(Palette.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(DepthButtonStyle())
        .accessibilityLabel(label)
    }
}

/// A remote key. Rounded-square for commands, circular for the transport row,
/// gold for the one key that means "yes". Built from a command, it sends
/// through the environment, repeats when held and dims when the TV lacks it.
struct RemoteKey: View {
    let systemName: String
    let label: String
    var size: CGFloat = 54
    var isAccent: Bool = false
    var isCircular: Bool = true
    var command: TVCommand?
    let action: () -> Void

    @Environment(\.remoteInput) private var input

    init(
        systemName: String,
        label: String,
        size: CGFloat = 54,
        isAccent: Bool = false,
        isCircular: Bool = true,
        action: @escaping () -> Void
    ) {
        self.systemName = systemName
        self.label = label
        self.size = size
        self.isAccent = isAccent
        self.isCircular = isCircular
        self.command = nil
        self.action = action
    }

    init(
        _ command: TVCommand,
        systemName: String? = nil,
        size: CGFloat = 54,
        isAccent: Bool = false,
        isCircular: Bool = true
    ) {
        self.systemName = systemName ?? command.symbolName ?? "circle"
        self.label = command.label
        self.size = size
        self.isAccent = isAccent
        self.isCircular = isCircular
        self.command = command
        self.action = {}
    }

    private var isAvailable: Bool {
        guard let command else { return true }
        return input.supports(command)
    }

    var body: some View {
        Button {
            if let command {
                input.press(command)
            } else {
                action()
            }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(isAccent ? Palette.ink : Palette.cream)
                .frame(width: size, height: size)
                .background {
                    if isCircular {
                        Circle().fill(fill)
                    } else {
                        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(fill)
                    }
                }
                .overlay {
                    if isCircular {
                        Circle().strokeBorder(
                            isAccent ? .white.opacity(0.28) : Palette.hairline,
                            lineWidth: 1
                        )
                    } else {
                        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    }
                }
                .shadow(color: .black.opacity(0.45), radius: 5, x: 0, y: 3)
        }
        .buttonStyle(DepthButtonStyle(holdCommand: command))
        .opacity(isAvailable ? 1 : 0.32)
        .disabled(!isAvailable)
        .accessibilityLabel(label)
        .accessibilityHint(isAvailable ? "" : "Not available on this TV")
    }

    private var fill: AnyShapeStyle {
        if isAccent {
            AnyShapeStyle(
                LinearGradient(
                    colors: [Palette.gold, Palette.goldDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        } else {
            AnyShapeStyle(
                LinearGradient(
                    colors: [Palette.velvetHi, Palette.velvet],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }
}
