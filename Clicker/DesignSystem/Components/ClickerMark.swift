import SwiftUI

/// The mark: a remote's D-pad reduced to a ring and a key.
struct ClickerMark: View {
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x241830), Color(hex: 0x0C0810)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            Circle()
                .strokeBorder(Palette.gold, lineWidth: size * 0.072)
                .frame(width: size * 0.52, height: size * 0.52)

            Circle()
                .fill(Palette.gold)
                .frame(width: size * 0.16, height: size * 0.16)
        }
        .frame(width: size, height: size)
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}
