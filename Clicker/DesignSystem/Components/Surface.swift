import SwiftUI

/// A raised surface. One radius per surface, a hairline, and a single soft
/// shadow. Cards are never nested inside cards.
struct Panel<Content: View>: View {
    var padding: CGFloat
    var cornerRadius: CGFloat
    var isHighlighted: Bool
    @ViewBuilder var content: Content

    init(
        padding: CGFloat = Spacing.l,
        cornerRadius: CGFloat = Radius.xl,
        isHighlighted: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.isHighlighted = isHighlighted
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Palette.velvet)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.07), .clear],
                                    startPoint: .top,
                                    endPoint: .center
                                )
                            )
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isHighlighted ? Palette.gold.opacity(0.55) : Palette.hairline,
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.42), radius: 22, x: 0, y: 16)
    }
}

struct SectionHeader: View {
    let title: String
    var detail: String?
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
            Text(title)
                .font(Typography.title(.title3))
                .foregroundStyle(Palette.cream)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: Spacing.s)

            if let detail {
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
            }

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(Typography.label)
                    .foregroundStyle(Palette.gold)
                    .buttonStyle(PressableStyle(scale: 0.94))
            }
        }
    }
}

struct Chip: View {
    let text: String
    var systemImage: String?
    var tint: Color = Palette.mist
    var filled: Bool = false

    var body: some View {
        HStack(spacing: Spacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .bold))
            }
            Text(text)
        }
        .font(Typography.caption2)
        .foregroundStyle(filled ? Palette.ink : tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(filled ? tint : Palette.velvetHi.opacity(0.92))
        }
        .overlay {
            Capsule()
                .strokeBorder(filled ? .clear : Palette.hairline, lineWidth: 1)
        }
    }
}

struct StatusDot: View {
    var color: Color
    var isPulsing: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay {
                if isPulsing && !reduceMotion {
                    Circle()
                        .stroke(color.opacity(0.5), lineWidth: 1)
                        .scaleEffect(isExpanded ? 2.6 : 1)
                        .opacity(isExpanded ? 0 : 1)
                        .animation(Motion.breathe, value: isExpanded)
                }
            }
            .onAppear {
                guard isPulsing, !reduceMotion else { return }
                isExpanded = true
            }
            .accessibilityHidden(true)
    }
}

struct SignalBars: View {
    var score: Int
    var tint: Color = Palette.signal

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(index < filledBars ? tint : Palette.dim.opacity(0.32))
                    .frame(width: 3.5, height: 5 + CGFloat(index) * 3.5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Signal")
        .accessibilityValue("\(score) percent")
    }

    private var filledBars: Int {
        switch score {
        case 75...: 4
        case 50..<75: 3
        case 25..<50: 2
        default: 1
        }
    }
}

/// A small label + value pair used in the connection strip and health sheet.
struct MetricTile: View {
    let label: String
    let value: String
    var tint: Color = Palette.cream
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 3) {
            Text(label)
                .font(Typography.caption2)
                .foregroundStyle(Palette.mist)
            Text(value)
                .font(Typography.numeric(.subheadline))
                .foregroundStyle(tint)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }
}
