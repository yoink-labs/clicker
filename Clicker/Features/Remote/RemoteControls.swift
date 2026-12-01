import SwiftUI

// The faces of the remote. Each reads `remoteInput` from the environment, so
// they work in the phone layout, landscape, and the iPhone Duo tabletop pose.

/// Buttons, Touchpad, Numbers: a three-way switch that sits under the display.
struct RemoteModePicker: View {
    @Binding var mode: RemoteMode
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(RemoteMode.allCases) { item in
                Button {
                    withAnimation(reduceMotion ? nil : Motion.settle) { mode = item }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 11, weight: .semibold))
                        Text(item.title)
                            .font(Typography.caption)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(mode == item ? Palette.ink : Palette.mist)
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .background {
                        if mode == item {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [Palette.gold, Palette.goldDeep],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .matchedGeometryEffect(id: "mode", in: selection)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle(scale: 0.97))
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(mode == item ? .isSelected : [])
                .accessibilityIdentifier("mode-\(item.rawValue)")
            }
        }
        .padding(3)
        .background {
            Capsule().fill(Palette.ink.opacity(0.6))
        }
        .overlay {
            Capsule().strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }
}

/// The classic face: D-pad, navigation, rockers, transport.
struct ButtonsFace: View {
    let layout: RemoteLayout
    var isSideBySide = false

    @Environment(\.remoteInput) private var input

    var body: some View {
        if isSideBySide {
            HStack(alignment: .center, spacing: 14) {
                DPad(diameter: layout.dpadSize) { input.press($0) }
                VStack(spacing: 10) {
                    NavigationRow(layout: layout)
                    RockerRow(layout: layout)
                    TransportRow(layout: layout)
                }
            }
        } else {
            VStack(spacing: layout.spacing) {
                DPad(diameter: layout.dpadSize) { input.press($0) }
                    .padding(.vertical, 2)
                NavigationRow(layout: layout)
                RockerRow(layout: layout)
                TransportRow(layout: layout)
            }
        }
    }
}

/// Touchpad face: the glass pad with the keys a thumb needs next to it.
struct TouchpadFace: View {
    let layout: RemoteLayout
    var isSideBySide = false

    var body: some View {
        if isSideBySide {
            HStack(alignment: .center, spacing: 14) {
                Touchpad(height: layout.dpadSize)
                    .frame(maxWidth: layout.dpadSize * 1.35)
                VStack(spacing: 10) {
                    padKeys
                    RockerRow(layout: layout)
                }
            }
        } else {
            VStack(spacing: layout.spacing) {
                Touchpad(height: layout.touchpadHeight)
                padKeys
                RockerRow(layout: layout)
            }
        }
    }

    private var padKeys: some View {
        HStack(spacing: layout.isShort ? 10 : Spacing.l) {
            RemoteKey(.back, size: layout.keySize)
            RemoteKey(.home, size: layout.keySize)
            RemoteKey(.playPause, systemName: "playpause.fill", size: layout.keySize)
            RemoteKey(.menu, size: layout.keySize)
        }
    }
}

/// Numbers face: a dial pad, guide and input, and the four colour keys.
struct NumbersFace: View {
    let layout: RemoteLayout
    var isSideBySide = false

    @Environment(\.remoteInput) private var input

    private var keyWidth: CGFloat { layout.keySize * 1.5 }
    private var keyHeight: CGFloat { layout.isShort ? 38 : layout.keySize * 0.92 }

    var body: some View {
        if isSideBySide {
            HStack(alignment: .center, spacing: 14) {
                pad
                VStack(spacing: 10) {
                    ColorKeyRow(height: 30)
                    RockerRow(layout: layout)
                }
            }
        } else {
            VStack(spacing: layout.spacing) {
                pad
                ColorKeyRow(height: layout.isCompact ? 30 : 34)
                RockerRow(layout: layout)
            }
        }
    }

    private var pad: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: layout.isShort ? 6 : 10) {
            ForEach(0..<3) { row in
                GridRow {
                    ForEach(1...3, id: \.self) { column in
                        let digit = row * 3 + column
                        TextKey(command: .digit(digit), title: "\(digit)", width: keyWidth, height: keyHeight)
                    }
                }
            }
            GridRow {
                TextKey(command: .guide, title: "Guide", width: keyWidth, height: keyHeight, isSmall: true)
                TextKey(command: .digit(0), title: "0", width: keyWidth, height: keyHeight)
                TextKey(command: .enter, title: "Enter", width: keyWidth, height: keyHeight, isSmall: true)
            }
        }
    }
}

struct NavigationRow: View {
    let layout: RemoteLayout

    var body: some View {
        HStack(spacing: layout.isShort ? 10 : Spacing.l) {
            RemoteKey(.back, size: layout.keySize)
            RemoteKey(.home, size: layout.keySize)
            RemoteKey(.menu, size: layout.keySize)
        }
    }
}

struct RockerRow: View {
    let layout: RemoteLayout

    var body: some View {
        HStack(spacing: layout.isShort ? 8 : Spacing.l) {
            Rocker(
                top: .volumeUp,
                bottom: .volumeDown,
                topSystemName: "speaker.plus",
                bottomSystemName: "speaker.minus",
                width: layout.rockerWidth,
                height: layout.rockerHeight
            )

            RemoteKey(.mute, size: layout.keySize)

            Rocker(
                top: .channelUp,
                bottom: .channelDown,
                topSystemName: "chevron.up",
                bottomSystemName: "chevron.down",
                width: layout.rockerWidth,
                height: layout.rockerHeight
            )
        }
    }
}

struct TransportRow: View {
    let layout: RemoteLayout

    private var sideSize: CGFloat {
        layout.isShort ? layout.keySize : layout.keySize * 0.88
    }

    var body: some View {
        HStack(spacing: layout.isShort ? 10 : Spacing.l) {
            RemoteKey(.rewind, systemName: "backward.fill", size: sideSize)
            RemoteKey(.playPause, systemName: "playpause.fill", size: layout.keySize)
            RemoteKey(.fastForward, systemName: "forward.fill", size: sideSize)
        }
    }
}

/// A key with a word or a digit on it instead of a symbol.
struct TextKey: View {
    let command: TVCommand
    let title: String
    var width: CGFloat = 64
    var height: CGFloat = 48
    var isSmall = false

    @Environment(\.remoteInput) private var input

    var body: some View {
        let isAvailable = input.supports(command)
        Button {
            input.press(command)
        } label: {
            Text(title)
                .font(isSmall ? Typography.caption : Typography.key(.title2))
                .foregroundStyle(Palette.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: width, height: height)
                .background {
                    RoundedRectangle(cornerRadius: height * 0.34, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Palette.velvetHi, Palette.velvet],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .overlay {
                    RoundedRectangle(cornerRadius: height * 0.34, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.4), radius: 4, x: 0, y: 3)
        }
        .buttonStyle(DepthButtonStyle(holdCommand: command))
        .opacity(isAvailable ? 1 : 0.32)
        .disabled(!isAvailable)
        .accessibilityLabel(command.label)
        .accessibilityHint(isAvailable ? "" : "Not available on this TV")
    }
}

/// Red, green, yellow, blue: the broadcast keys that drive guides and teletext.
struct ColorKeyRow: View {
    var height: CGFloat = 32

    @Environment(\.remoteInput) private var input

    var body: some View {
        HStack(spacing: 10) {
            ForEach(TVColorKey.allCases, id: \.self) { key in
                let command = TVCommand.color(key)
                let isAvailable = input.supports(command)
                Button {
                    input.press(command)
                } label: {
                    Capsule()
                        .fill(Palette.velvetHi)
                        .overlay {
                            Capsule()
                                .fill(key.color.opacity(0.85))
                                .frame(width: 22, height: 6)
                        }
                        .overlay {
                            Capsule().strokeBorder(Palette.hairline, lineWidth: 1)
                        }
                        .frame(height: height)
                        .frame(maxWidth: 70)
                }
                .buttonStyle(DepthButtonStyle(scale: 0.95))
                .opacity(isAvailable ? 1 : 0.32)
                .disabled(!isAvailable)
                .accessibilityLabel("\(command.label) key")
            }
        }
    }
}

extension TVColorKey {
    var color: Color {
        switch self {
        case .red: Color(hex: 0xE5534B)
        case .green: Color(hex: 0x4CC27A)
        case .yellow: Color(hex: 0xF2CC4A)
        case .blue: Color(hex: 0x4F86E8)
        }
    }
}

/// The small keys every face shares: keyboard, voice, search, input and a
/// menu of the rarer keys.
struct UtilityRow: View {
    let layout: RemoteLayout
    let onKeyboard: () -> Void
    let onVoice: () -> Void

    @Environment(\.remoteInput) private var input

    private var size: CGFloat { layout.isShort ? 36 : 40 }

    var body: some View {
        HStack(spacing: layout.isShort ? 8 : 12) {
            utility("keyboard", label: "Keyboard", identifier: "send-text-button", action: onKeyboard)
            utility("mic", label: "Voice", identifier: "voice-button", action: onVoice)
            RemoteKey(.search, size: size)
            RemoteKey(.input, size: size)

            Menu {
                menuButton(.info)
                menuButton(.guide)
                menuButton(.settings)
                Divider()
                menuButton(.previous)
                menuButton(.stop)
                menuButton(.next)
                Divider()
                menuButton(.powerOff)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(Palette.cream)
                    .frame(width: size, height: size)
                    .background { Circle().fill(Palette.velvetHi) }
                    .overlay { Circle().strokeBorder(Palette.hairline, lineWidth: 1) }
            }
            .accessibilityLabel("More keys")
            .accessibilityIdentifier("more-keys")
        }
    }

    private func utility(
        _ systemName: String,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(Palette.gold)
                .frame(width: size, height: size)
                .background { Circle().fill(Palette.gold.opacity(0.12)) }
                .overlay { Circle().strokeBorder(Palette.gold.opacity(0.3), lineWidth: 1) }
        }
        .buttonStyle(DepthButtonStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder
    private func menuButton(_ command: TVCommand) -> some View {
        Button {
            input.press(command)
        } label: {
            Label(command.label, systemImage: command.symbolName ?? "circle")
        }
        .disabled(!input.supports(command))
    }
}
