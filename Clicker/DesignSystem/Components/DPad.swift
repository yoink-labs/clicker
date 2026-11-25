import SwiftUI

/// The D-pad: a machined disc with four quiet directions, a gold OK key, and
/// a swipe surface. It is the one control a person will use without looking.
struct DPad: View {
    var diameter: CGFloat
    var onCommand: (TVCommand) -> Void

    @State private var ripples = RippleController()
    @State private var lastDrag: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var directionSize: CGFloat { max(diameter * 0.24, 48) }
    private var okSize: CGFloat { diameter * 0.28 }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Palette.velvetHi, Palette.velvet],
                        center: .init(x: 0.35, y: 0.25),
                        startRadius: 4,
                        endRadius: diameter * 0.62
                    )
                )
                .overlay {
                    Circle()
                        .strokeBorder(Palette.hairlineStrong, lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.55), radius: 18, x: 0, y: 12)
                .contentShape(Circle())
                .gesture(swipeGesture)

            Circle()
                .strokeBorder(Palette.gold.opacity(0.22), lineWidth: 1)
                .padding(diameter * 0.075)
                .allowsHitTesting(false)

            directionButton(
                .up,
                systemName: "chevron.up",
                offset: CGSize(width: 0, height: -diameter * 0.30)
            )
            directionButton(
                .down,
                systemName: "chevron.down",
                offset: CGSize(width: 0, height: diameter * 0.30)
            )
            directionButton(
                .left,
                systemName: "chevron.left",
                offset: CGSize(width: -diameter * 0.30, height: 0)
            )
            directionButton(
                .right,
                systemName: "chevron.right",
                offset: CGSize(width: diameter * 0.30, height: 0)
            )

            Button {
                emit(.select, at: CGPoint(x: diameter / 2, y: diameter / 2))
            } label: {
                Text("OK")
                    .font(Typography.key(.title3))
                    .foregroundStyle(Palette.ink)
                    .frame(width: okSize, height: okSize)
                    .background {
                        Circle().fill(
                            LinearGradient(
                                colors: [Palette.gold, Palette.goldDeep],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                    .overlay {
                        Circle().strokeBorder(.white.opacity(0.30), lineWidth: 1)
                    }
                    .shadow(color: Palette.gold.opacity(0.16), radius: 8, x: 0, y: 4)
            }
            .buttonStyle(DepthButtonStyle())
            .accessibilityLabel("OK")

            RippleLayer(ripples: ripples.ripples)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .contain)
    }

    private func directionButton(
        _ command: TVCommand,
        systemName: String,
        offset: CGSize
    ) -> some View {
        Button {
            let center = CGPoint(
                x: diameter / 2 + offset.width,
                y: diameter / 2 + offset.height
            )
            emit(command, at: center)
        } label: {
            Image(systemName: systemName)
                .font(.system(size: directionSize * 0.44, weight: .semibold))
                .foregroundStyle(Palette.cream)
                .frame(width: directionSize, height: directionSize)
                .contentShape(Circle())
        }
        .buttonStyle(DepthButtonStyle(scale: 0.90, holdCommand: command))
        .offset(offset)
        .accessibilityLabel(command.label)
    }

    private func emit(_ command: TVCommand, at point: CGPoint) {
        onCommand(command)
        ripples.emit(at: point)
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                lastDrag = value.translation
            }
            .onEnded { value in
                let translation = value.translation
                lastDrag = .zero
                guard max(abs(translation.width), abs(translation.height)) >= 18 else { return }

                let command: TVCommand
                if abs(translation.width) > abs(translation.height) {
                    command = translation.width > 0 ? .right : .left
                } else {
                    command = translation.height > 0 ? .down : .up
                }
                emit(command, at: value.startLocation)
            }
    }
}

/// Volume and channel: two physical rockers with a hairline between them.
struct Rocker: View {
    let topSystemName: String
    let bottomSystemName: String
    let topLabel: String
    let bottomLabel: String
    var width: CGFloat = 64
    var height: CGFloat = 132
    var topCommand: TVCommand?
    var bottomCommand: TVCommand?
    var onTop: () -> Void = {}
    var onBottom: () -> Void = {}

    @Environment(\.remoteInput) private var input

    /// A rocker driven by two commands: sends through the environment,
    /// repeats while held, dims when the TV has neither key.
    init(
        top: TVCommand,
        bottom: TVCommand,
        topSystemName: String,
        bottomSystemName: String,
        width: CGFloat = 64,
        height: CGFloat = 132
    ) {
        self.topSystemName = topSystemName
        self.bottomSystemName = bottomSystemName
        self.topLabel = top.label
        self.bottomLabel = bottom.label
        self.width = width
        self.height = height
        self.topCommand = top
        self.bottomCommand = bottom
    }

    init(
        topSystemName: String,
        bottomSystemName: String,
        topLabel: String,
        bottomLabel: String,
        width: CGFloat = 64,
        height: CGFloat = 132,
        onTop: @escaping () -> Void,
        onBottom: @escaping () -> Void
    ) {
        self.topSystemName = topSystemName
        self.bottomSystemName = bottomSystemName
        self.topLabel = topLabel
        self.bottomLabel = bottomLabel
        self.width = width
        self.height = height
        self.onTop = onTop
        self.onBottom = onBottom
    }

    private var isAvailable: Bool {
        guard let topCommand, let bottomCommand else { return true }
        return input.supports(topCommand) || input.supports(bottomCommand)
    }

    var body: some View {
        VStack(spacing: 1) {
            half(
                systemName: topSystemName,
                label: topLabel,
                command: topCommand,
                action: onTop
            )
            Rectangle()
                .fill(Palette.hairline)
                .frame(height: 1)
            half(
                systemName: bottomSystemName,
                label: bottomLabel,
                command: bottomCommand,
                action: onBottom
            )
        }
        .frame(width: width, height: height)
        .background {
            Capsule().fill(
                LinearGradient(
                    colors: [Palette.velvetHi, Palette.velvet],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .clipShape(Capsule())
        .overlay {
            Capsule().strokeBorder(Palette.hairlineStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.4), radius: 8, x: 0, y: 5)
        .opacity(isAvailable ? 1 : 0.32)
        .disabled(!isAvailable)
    }

    private func half(
        systemName: String,
        label: String,
        command: TVCommand?,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            if let command {
                input.press(command)
            } else {
                action()
            }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: width * 0.34, weight: .semibold))
                .foregroundStyle(Palette.cream)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(DepthButtonStyle(scale: 0.96, holdCommand: command))
        .accessibilityLabel(label)
    }
}
