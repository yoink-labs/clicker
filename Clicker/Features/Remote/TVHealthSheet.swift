import SwiftUI

struct TVHealthSheet: View {
    let model: RemoteViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isPinging = false

    private var score: Int { model.health.signalScore }

    var body: some View {
        NavigationStack {
            ZStack {
                RoomBackground()

                ScrollView {
                    VStack(spacing: Spacing.xl) {
                        header

                        ArcGauge(
                            value: Double(score) / 100,
                            title: "Signal",
                            caption: scoreCaption
                        )
                        .frame(maxWidth: 300)
                        .padding(.vertical, Spacing.s)

                        metrics
                        latencyCard
                        breakdown
                        footnote
                    }
                    .padding(Spacing.xl)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("TV health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        ping()
                    } label: {
                        if isPinging {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Ping", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                    .tint(Palette.gold)
                    .disabled(!model.isConnected || isPinging)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Palette.cream)
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground(Palette.ink)
    }

    private var header: some View {
        HStack(spacing: Spacing.m) {
            ZStack {
                RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                    .fill(Palette.velvetHi)
                Text(model.device.brand.monogram)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(model.device.brand.tint)
            }
            .frame(width: 52, height: 52)
            .overlay {
                RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: Spacing.s) {
                    Text(model.device.name)
                        .font(Typography.title(.title3))
                        .foregroundStyle(Palette.cream)
                    if model.device.isDemo {
                        Chip(text: "Simulated", tint: Palette.gold)
                    }
                }
                Text(headerDetail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
            }

            Spacer()
        }
    }

    private var headerDetail: String {
        switch model.state {
        case .connected:
            "Connected for \(Formatters.duration(model.health.sessionDuration)) · \(model.device.brand.displayName)"
        case .connecting:
            "Connecting to \(model.device.address)"
        case .pairing:
            "Waiting for you to allow the connection on the TV"
        case .awaitingCode:
            "Type the code your TV is showing"
        case .failed:
            "Not connected"
        case .disconnected:
            model.device.connectionSummary
        }
    }

    private var metrics: some View {
        Panel(padding: Spacing.m, cornerRadius: Radius.l) {
            HStack(spacing: 0) {
                MetricTile(
                    label: "Round trip",
                    value: Formatters.milliseconds(model.health.averageLatency),
                    tint: Palette.cream
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                divider

                MetricTile(
                    label: "Fastest",
                    value: Formatters.milliseconds(model.health.fastestLatency),
                    tint: Palette.signal
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                divider

                MetricTile(
                    label: "Keys sent",
                    value: "\(model.health.totalCommands)",
                    tint: Palette.gold
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Palette.hairline)
            .frame(width: 1, height: 34)
            .padding(.horizontal, Spacing.m)
    }

    private var latencyCard: some View {
        Panel(padding: Spacing.m, cornerRadius: Radius.l) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Round trip")
                        .font(Typography.label)
                        .foregroundStyle(Palette.cream)
                    Spacer()
                    Text(model.health.samples.isEmpty ? "Waiting for a key" : "Last \(model.health.samples.count) keys")
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.dim)
                }

                Sparkline(values: model.health.samples.map(\.milliseconds))
                    .frame(height: 72)

                HStack {
                    Text("Fastest \(Formatters.milliseconds(model.health.fastestLatency))")
                    Spacer()
                    Text("Slowest \(Formatters.milliseconds(model.health.slowestLatency))")
                }
                .font(Typography.caption2)
                .foregroundStyle(Palette.dim)
            }
        }
    }

    private var breakdown: some View {
        Panel(padding: Spacing.m, cornerRadius: Radius.l) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("This session")
                    .font(Typography.label)
                    .foregroundStyle(Palette.cream)

                if segments.isEmpty {
                    Text("Send a few keys and this fills in. Navigation, volume, apps and text are counted separately.")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.dim)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    SegmentedBar(segments: segments)
                }
            }
        }
    }

    private var footnote: some View {
        Text(footnoteText)
            .font(Typography.caption2)
            .foregroundStyle(Palette.dim)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.l)
    }

    private var footnoteText: String {
        if model.device.isDemo {
            return "Demo data is simulated on this iPhone. Connect a real TV to measure your network."
        }
        return "Measured on this iPhone. Latency runs from a key press until \(model.device.name) answers, or until the key leaves this iPhone for TVs that send no reply. Nothing is sent anywhere else."
    }

    private var segments: [SegmentedBar.Segment] {
        TVCommandKind.allCases.compactMap { kind in
            let count = model.health.count(for: kind)
            guard count > 0 else { return nil }
            return SegmentedBar.Segment(
                id: kind.rawValue,
                label: kind.displayName,
                value: count,
                tint: kind.tint
            )
        }
    }

    private var scoreCaption: String {
        switch score {
        case 90...: "Instant"
        case 70..<90: "Snappy"
        case 45..<70: "Steady"
        default: "Slow"
        }
    }

    private func ping() {
        guard !isPinging else { return }
        isPinging = true
        Task {
            await model.ping()
            isPinging = false
        }
    }
}
