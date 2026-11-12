import SwiftUI

/// The hero: a full-bleed product shot with the set glowing in the dark and
/// one line of copy. It is not a card; it is the room.
struct HeroStage: View {
    var device: TVDevice?
    var isLive: Bool = false
    var height: CGFloat = 360
    var showsCopy: Bool = true
    var showsTurnHint: Bool = true

    @State private var ripples = RippleController()
    @State private var isFlashing = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            StageGlow(intensity: 0.26)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: -18)

            GeometryReader { proxy in
                TVStage3D(
                    isLive: isLive,
                    zoom: min(max(proxy.size.width / 420, 1), 1.6)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 10)
            }

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.34),
                    .init(color: Palette.ink.opacity(0.28), location: 0.58),
                    .init(color: Palette.ink.opacity(0.92), location: 0.84),
                    .init(color: Palette.ink, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            if showsCopy {
                copy
            }

            if showsTurnHint {
                turnHint
            }

            RippleLayer(ripples: ripples.ripples)

            Rectangle()
                .fill(Palette.gold)
                .opacity(isFlashing ? 0.10 : 0)
                .blendMode(.screen)
                .allowsHitTesting(false)
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            SpatialTapGesture()
                .onEnded { value in
                    ripples.emit(at: value.location)
                    isFlashing = true
                    withAnimation(.easeOut(duration: 0.55)) {
                        isFlashing = false
                    }
                }
        )
        .accessibilityElement(children: .contain)
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let device {
                HStack(spacing: Spacing.s) {
                    StatusDot(
                        color: device.isDemo ? Palette.gold : (isLive ? Palette.signal : Palette.dim),
                        isPulsing: isLive
                    )
                    Text(statusLine)
                        .font(Typography.caption)
                        .foregroundStyle(device.isDemo ? Palette.gold : (isLive ? Palette.signal : Palette.mist))
                }

                Text(device.name)
                    .font(Typography.display(.title))
                    .foregroundStyle(Palette.cream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Text(device.connectionSummary)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
            } else {
                Text("Every screen in the house.")
                    .font(Typography.display(.title))
                    .foregroundStyle(Palette.cream)
                    .fixedSize(horizontal: false, vertical: true)

                Text("One remote. No account. No cloud.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.bottom, Spacing.xl)
        .allowsHitTesting(false)
    }

    private var statusLine: String {
        if let device, device.isDemo {
            return isLive ? "Simulated connection" : "Demo"
        }
        return isLive ? "Connected" : "Ready when you are"
    }

    private var turnHint: some View {
        VStack {
            HStack {
                Spacer()
                Label("Drag to turn", systemImage: "hand.draw")
                    .font(Typography.caption2)
                    .foregroundStyle(Palette.mist.opacity(0.85))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        Capsule().fill(Palette.ink.opacity(0.45))
                    }
                    .overlay {
                        Capsule().strokeBorder(Palette.hairline, lineWidth: 1)
                    }
                    .padding(.trailing, Spacing.l)
                    .padding(.top, Spacing.s)
            }
            Spacer()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
