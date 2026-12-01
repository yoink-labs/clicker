import SwiftUI

/// A 270° gauge, in the language of a good hardware dial: a quiet track,
/// tick marks, and one warm arc that carries the number.
struct ArcGauge: View {
    /// 0...1
    var value: Double
    var title: String
    var caption: String?
    var tint: Color = Palette.gold

    private var clamped: Double { min(max(value, 0), 1) }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let lineWidth = max(size * 0.07, 10)
            let radius = size / 2 - lineWidth

            ZStack {
                ticks(size: size)

                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(
                        Palette.velvetHi,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(135))

                Circle()
                    .trim(from: 0, to: 0.75 * clamped)
                    .stroke(
                        AngularGradient(
                            colors: [Palette.goldDeep, tint, Palette.signal],
                            center: .center,
                            startAngle: .degrees(135),
                            endAngle: .degrees(405)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(135))
                    .shadow(color: tint.opacity(0.35), radius: 12)

                VStack(spacing: Spacing.xxs) {
                    Text("\(Int((clamped * 100).rounded()))")
                        .font(Typography.numeric(.largeTitle))
                        .foregroundStyle(Palette.cream)
                        .contentTransition(.numericText())

                    Text(title)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.mist)

                    if let caption {
                        Text(caption)
                            .font(Typography.caption2)
                            .foregroundStyle(Palette.dim)
                    }
                }
                .offset(y: radius * 0.06)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int((clamped * 100).rounded())) percent")
    }

    private func ticks(size: CGFloat) -> some View {
        ZStack {
            ForEach(0..<25, id: \.self) { index in
                Capsule()
                    .fill(
                        Double(index) / 24 <= clamped
                            ? tint.opacity(0.85)
                            : Palette.dim.opacity(0.22)
                    )
                    .frame(width: 2, height: index % 6 == 0 ? 9 : 5)
                    .offset(y: -(size / 2 - 6))
                    .rotationEffect(.degrees(135 + Double(index) * (270 / 24)))
            }
        }
        .frame(width: size, height: size)
    }
}

struct Sparkline: View {
    var values: [Double]
    var tint: Color = Palette.gold

    var body: some View {
        GeometryReader { proxy in
            let points = points(in: proxy.size)
            if points.count > 1 {
                ZStack {
                    Path { path in
                        path.addLines(points)
                        path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height))
                        path.addLine(to: CGPoint(x: 0, y: proxy.size.height))
                        path.closeSubpath()
                    }
                    .fill(
                        LinearGradient(
                            colors: [tint.opacity(0.20), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    Path { path in
                        path.addLines(points)
                    }
                    .stroke(
                        LinearGradient(
                            colors: [tint.opacity(0.6), tint],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                    )
                }
            } else {
                Capsule()
                    .fill(Palette.dim.opacity(0.28))
                    .frame(height: 2)
                    .frame(maxHeight: .infinity, alignment: .center)
            }
        }
        .accessibilityHidden(true)
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count > 1, size.width > 0, size.height > 0 else { return [] }
        let lowest = values.min() ?? 0
        let highest = values.max() ?? 1
        let span = max(highest - lowest, 0.001)
        let step = size.width / CGFloat(values.count - 1)
        return values.enumerated().map { index, value in
            let normalized = (value - lowest) / span
            return CGPoint(
                x: CGFloat(index) * step,
                y: size.height - CGFloat(normalized) * (size.height - 4) - 2
            )
        }
    }
}

/// A horizontal segmented bar. Used for the session breakdown, where the
/// segments are real command counts rather than decoration.
struct SegmentedBar: View {
    struct Segment: Identifiable {
        let id: String
        let label: String
        let value: Int
        let tint: Color
    }

    var segments: [Segment]

    private var total: Int {
        max(segments.reduce(0) { $0 + $1.value }, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            GeometryReader { proxy in
                HStack(spacing: 3) {
                    ForEach(segments) { segment in
                        let fraction = CGFloat(segment.value) / CGFloat(total)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(segment.tint)
                            .frame(width: max(proxy.size.width * fraction - 3, segment.value > 0 ? 6 : 0))
                    }
                }
            }
            .frame(height: 12)

            FlowRow(spacing: Spacing.m) {
                ForEach(segments) { segment in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(segment.tint)
                            .frame(width: 6, height: 6)
                        Text("\(segment.label) \(segment.value)")
                            .font(Typography.caption2)
                            .foregroundStyle(Palette.mist)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Session breakdown")
        .accessibilityValue(
            segments.map { "\($0.label) \($0.value)" }.joined(separator: ", ")
        )
    }
}

/// A tiny wrapping HStack. SwiftUI's `Layout` keeps the legend honest at
/// large Dynamic Type sizes without a hand-measured width.
struct FlowRow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0, rowWidth + spacing + size.width > width {
                totalHeight += rowHeight + spacing
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += (rowWidth > 0 ? spacing : 0) + size.width
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        return CGSize(width: width == .infinity ? rowWidth : width, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var point = CGPoint(x: bounds.minX, y: bounds.minY)
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if point.x > bounds.minX, point.x + size.width > bounds.maxX {
                point.x = bounds.minX
                point.y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: point.x, y: point.y),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            point.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
