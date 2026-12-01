import SwiftUI

/// A glass touch surface, like the pad on a streaming-stick remote: drag to
/// move focus one step per stretch of travel, flick for a single step, tap
/// for OK. VoiceOver gets named actions instead of gestures.
struct Touchpad: View {
    var height: CGFloat

    @Environment(\.remoteInput) private var input
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var ripples = RippleController()
    @State private var anchor: CGPoint?
    /// Resets on its own when a system gesture cancels the drag.
    @GestureState private var touch: CGPoint?
    @State private var didMove = false
    @State private var hasBeenUsed = false
    @State private var lastDirection: TVCommand?
    @State private var directionPulse = 0

    /// Points of travel per step. Short enough to feel quick, long enough
    /// that a wobble doesn't skip a row.
    private let step: CGFloat = 42

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                surface

                if !hasBeenUsed {
                    hint
                        .transition(.opacity)
                }

                if let touch {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Palette.gold.opacity(0.34), Palette.gold.opacity(0)],
                                center: .center,
                                startRadius: 2,
                                endRadius: 70
                            )
                        )
                        .frame(width: 140, height: 140)
                        .position(touch)
                        .allowsHitTesting(false)
                }

                edgeGlow(in: proxy.size)

                RippleLayer(ripples: ripples.ripples)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.xxl, style: .continuous))
            .gesture(dragGesture)
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel("Touchpad")
        .accessibilityHint("Use the actions rotor to move up, down, left or right. Double-tap for OK.")
        .accessibilityAction { send(.select, at: nil) }
        .accessibilityAction(named: "Up") { send(.up, at: nil) }
        .accessibilityAction(named: "Down") { send(.down, at: nil) }
        .accessibilityAction(named: "Left") { send(.left, at: nil) }
        .accessibilityAction(named: "Right") { send(.right, at: nil) }
        .accessibilityIdentifier("touchpad")
    }

    private var surface: some View {
        RoundedRectangle(cornerRadius: Radius.xxl, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Palette.velvetHi, Palette.ink.opacity(0.9)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                Canvas { context, size in
                    // A fine dot grid so the surface reads as touchable glass.
                    let spacing: CGFloat = 22
                    var y = spacing / 2
                    while y < size.height {
                        var x = spacing / 2
                        while x < size.width {
                            let rect = CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)
                            context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(0.07)))
                            x += spacing
                        }
                        y += spacing
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.xxl, style: .continuous))
                .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Radius.xxl, style: .continuous)
                    .strokeBorder(
                        touch == nil ? Palette.hairlineStrong : Palette.gold.opacity(0.45),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.5), radius: 18, x: 0, y: 12)
    }

    private var hint: some View {
        VStack(spacing: Spacing.s) {
            Image(systemName: "hand.draw")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(Palette.gold.opacity(0.8))
            Text("Swipe to move · Tap for OK")
                .font(Typography.caption)
                .foregroundStyle(Palette.mist)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func edgeGlow(in size: CGSize) -> some View {
        if let lastDirection {
            let alignment: Alignment = switch lastDirection {
            case .up: .top
            case .down: .bottom
            case .left: .leading
            default: .trailing
            }
            let isVertical = lastDirection == .up || lastDirection == .down
            Capsule()
                .fill(Palette.gold.opacity(0.7))
                .frame(
                    width: isVertical ? min(size.width * 0.3, 90) : 3,
                    height: isVertical ? 3 : min(size.height * 0.3, 70)
                )
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                .id(directionPulse)
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($touch) { value, state, _ in
                state = value.location
            }
            .onChanged { value in
                if !hasBeenUsed {
                    withAnimation(Motion.settle) { hasBeenUsed = true }
                }
                // A new touch always starts fresh, even if the last one was
                // cancelled by a system gesture and never ended.
                guard value.translation != .zero, var anchor else {
                    self.anchor = value.location
                    didMove = false
                    return
                }

                let dx = value.location.x - anchor.x
                let dy = value.location.y - anchor.y
                if abs(dx) >= step, abs(dx) > abs(dy) {
                    send(dx > 0 ? .right : .left, at: value.location)
                    anchor.x += dx > 0 ? step : -step
                    anchor.y = value.location.y
                    didMove = true
                } else if abs(dy) >= step, abs(dy) > abs(dx) {
                    send(dy > 0 ? .down : .up, at: value.location)
                    anchor.y += dy > 0 ? step : -step
                    anchor.x = value.location.x
                    didMove = true
                }
                self.anchor = anchor
            }
            .onEnded { value in
                defer { anchor = nil }
                guard !didMove else { return }

                let travel = value.translation
                let predicted = value.predictedEndTranslation
                if hypot(travel.width, travel.height) < 12 {
                    send(.select, at: value.location)
                } else if max(abs(predicted.width), abs(predicted.height)) >= step {
                    // A quick flick that never covered a full step.
                    if abs(predicted.width) > abs(predicted.height) {
                        send(predicted.width > 0 ? .right : .left, at: value.location)
                    } else {
                        send(predicted.height > 0 ? .down : .up, at: value.location)
                    }
                }
            }
    }

    private func send(_ command: TVCommand, at point: CGPoint?) {
        input.press(command)
        if let point {
            ripples.emit(at: point)
        }
        guard command != .select else { return }
        directionPulse += 1
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            lastDirection = command
        }
        let pulse = directionPulse
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            guard pulse == directionPulse else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
                lastDirection = nil
            }
        }
    }
}
