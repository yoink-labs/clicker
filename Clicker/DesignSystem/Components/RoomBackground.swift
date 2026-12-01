import SwiftUI

/// The room the app lives in: a plum-black falloff with one warm light from
/// the top-left, a cooler bounce from the bottom-right, and a film grain.
struct RoomBackground: View {
    var body: some View {
        ZStack {
            Palette.ink

            RadialGradient(
                colors: [Color(hex: 0x2A1A3E).opacity(0.62), Color(hex: 0x160F22).opacity(0.25), .clear],
                center: UnitPoint(x: 0.5, y: -0.08),
                startRadius: 10,
                endRadius: 720
            )

            RadialGradient(
                colors: [Color(hex: 0x0B2A28).opacity(0.50), .clear],
                center: UnitPoint(x: 1.08, y: 1.05),
                startRadius: 20,
                endRadius: 620
            )

            LinearGradient(
                colors: [.clear, Palette.inkDeep.opacity(0.85)],
                startPoint: .center,
                endPoint: .bottom
            )

            Image("Grain")
                .resizable(resizingMode: .tile)
                .interpolation(.none)
                .opacity(0.05)
                .blendMode(.overlay)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// A soft light behind the 3D stage, as if a lamp were just off-frame.
struct StageGlow: View {
    var tint: Color = Palette.gold
    var intensity: Double = 0.26

    var body: some View {
        RadialGradient(
            colors: [tint.opacity(intensity), tint.opacity(intensity * 0.28), .clear],
            center: .center,
            startRadius: 10,
            endRadius: 260
        )
        .blur(radius: 14)
        .allowsHitTesting(false)
    }
}
