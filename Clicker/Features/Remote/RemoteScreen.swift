import SwiftUI

struct RemoteLayout {
    let size: CGSize

    var isShort: Bool { size.height < 520 }
    var isCompact: Bool { size.height < 760 }
    var dpadSize: CGFloat {
        if isShort {
            return min(size.height - 150, 200)
        }
        return min(size.width - 130, isCompact ? 210 : 246)
    }
    var spacing: CGFloat { isShort ? 8 : (isCompact ? 10 : 12) }
    var keySize: CGFloat { isShort ? 44 : (isCompact ? 44 : 48) }
    var rockerWidth: CGFloat { isShort ? 48 : (isCompact ? 54 : 58) }
    var rockerHeight: CGFloat { isShort ? 92 : (isCompact ? 96 : 108) }
}

struct RemoteScreen: View {
    @Bindable var model: RemoteViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isShowingHealth = false
    @State private var isShowingText = false
    @State private var fold = FoldInfo()

    var body: some View {
        ZStack {
            RoomBackground()

            GeometryReader { proxy in
                let layout = RemoteLayout(size: proxy.size)

                if fold.isActive && fold.isTabletop {
                    tabletop(layout: layout, fold: fold, viewport: proxy.size)
                } else {
                    ScrollView {
                        VStack(spacing: Spacing.l) {
                            connectionNotice

                            RemoteBody(
                                model: model,
                                layout: layout,
                                onHealth: { isShowingHealth = true },
                                onText: { isShowingText = true },
                                onCommand: { model.press($0) }
                            )

                            AppLauncher(model: model)
                        }
                        .frame(maxWidth: 430)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Spacing.l)
                        .padding(.top, Spacing.s)
                        .padding(.bottom, Spacing.xxl)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .navigationTitle(model.device.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    model.press(.power)
                } label: {
                    Label("Power", systemImage: "power")
                }
                .tint(Palette.alert)
            }
        }
        .sheet(isPresented: $isShowingHealth) {
            TVHealthSheet(model: model)
        }
        .sheet(isPresented: $isShowingText) {
            SendTextSheet(model: model)
        }
        .task {
            await model.connectIfNeeded()
        }
        .overlay(alignment: .top) {
            errorToast
        }
        .animation(Motion.settle, value: model.errorMessage)
        .foldAware($fold)
    }

    private func tabletop(layout: RemoteLayout, fold: FoldInfo, viewport: CGSize) -> some View {
        let topHeight = max(min(fold.frame.midY - Spacing.m, viewport.height - 260), 140)

        return VStack(spacing: Spacing.m) {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    connectionNotice

                    RemoteBody(
                        model: model,
                        layout: RemoteLayout(size: CGSize(width: viewport.width, height: 500)),
                        showsControls: false,
                        onHealth: { isShowingHealth = true },
                        onText: { isShowingText = true },
                        onCommand: { model.press($0) }
                    )

                    AppLauncher(model: model)
                }
                .frame(minHeight: topHeight - Spacing.m, alignment: .center)
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.m)
            }
            .frame(height: topHeight)

            VStack(spacing: Spacing.m) {
                DPad(diameter: min(layout.dpadSize, viewport.width * 0.48)) { command in
                    model.press(command)
                }

                HStack(spacing: Spacing.xl) {
                    navigationRow(layout: layout)
                    rockerRow(layout: layout)
                }

                transportRow(layout: layout)
            }
            .padding(.horizontal, Spacing.l)
            .padding(.bottom, Spacing.m)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    @ViewBuilder
    private var connectionNotice: some View {
        switch model.state {
        case .pairing:
            PairingCard(deviceName: model.device.name) {
                Task { await model.retry() }
            }
        case .failed(let message):
            ConnectionFailureCard(message: message) {
                Task { await model.retry() }
            }
        default:
            EmptyView()
        }
    }

    private func navigationRow(layout: RemoteLayout) -> some View {
        HStack(spacing: Spacing.l) {
            RemoteKey(systemName: "arrow.uturn.backward", label: "Back", size: layout.keySize) {
                model.press(.back)
            }
            RemoteKey(systemName: "house", label: "Home", size: layout.keySize) {
                model.press(.home)
            }
            RemoteKey(systemName: "line.3.horizontal", label: "Menu", size: layout.keySize) {
                model.press(.menu)
            }
        }
    }

    private func rockerRow(layout: RemoteLayout) -> some View {
        HStack(spacing: Spacing.l) {
            Rocker(
                topSystemName: "speaker.plus",
                bottomSystemName: "speaker.minus",
                topLabel: "Volume up",
                bottomLabel: "Volume down",
                width: layout.rockerWidth,
                height: layout.rockerHeight,
                onTop: { model.press(.volumeUp) },
                onBottom: { model.press(.volumeDown) }
            )

            RemoteKey(systemName: "speaker.slash", label: "Mute", size: layout.keySize) {
                model.press(.mute)
            }

            Rocker(
                topSystemName: "chevron.up",
                bottomSystemName: "chevron.down",
                topLabel: "Channel up",
                bottomLabel: "Channel down",
                width: layout.rockerWidth,
                height: layout.rockerHeight,
                onTop: { model.press(.channelUp) },
                onBottom: { model.press(.channelDown) }
            )
        }
    }

    private func transportRow(layout: RemoteLayout) -> some View {
        HStack(spacing: Spacing.xl) {
            RemoteKey(systemName: "backward.fill", label: "Rewind", size: layout.keySize) {
                model.press(.rewind)
            }
            RemoteKey(systemName: "playpause.fill", label: "Play or pause", size: layout.keySize) {
                model.press(.playPause)
            }
            RemoteKey(systemName: "forward.fill", label: "Fast forward", size: layout.keySize) {
                model.press(.fastForward)
            }
        }
    }

    @ViewBuilder
    private var errorToast: some View {
        if let message = model.errorMessage {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.cream)
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.s)
                .background {
                    Capsule().fill(Palette.velvetHi)
                }
                .overlay {
                    Capsule().strokeBorder(Palette.alert.opacity(0.55), lineWidth: 1)
                }
                .padding(.top, Spacing.s)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// The remote itself: one body, a small status display, the D-pad, and the
/// keys arranged where a thumb expects them.
struct RemoteBody: View {
    let model: RemoteViewModel
    let layout: RemoteLayout
    var showsControls: Bool = true
    let onHealth: () -> Void
    let onText: () -> Void
    let onCommand: (TVCommand) -> Void

    var body: some View {
        Group {
            if layout.isShort && showsControls {
                shortBody
            } else {
                tallBody
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, layout.isShort ? 10 : Spacing.m)
        .padding(.bottom, Spacing.m)
        .background {
            RoundedRectangle(cornerRadius: 40, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Palette.velvetHi, Palette.velvet],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 40, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.055), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 40, style: .continuous)
                .strokeBorder(Palette.hairlineStrong, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.45), radius: 26, x: 0, y: 20)
    }

    private var tallBody: some View {
        VStack(spacing: layout.spacing) {
            display

            if showsControls {
                DPad(diameter: layout.dpadSize, onCommand: onCommand)
                    .padding(.vertical, 2)

                navigationRow
                rockerRow
                transportRow
            }

            bottomPlate
        }
    }

    /// Landscape: the remote lies on its side, pad left, keys right.
    private var shortBody: some View {
        VStack(spacing: layout.spacing) {
            display

            HStack(alignment: .center, spacing: 14) {
                DPad(diameter: layout.dpadSize, onCommand: onCommand)

                VStack(spacing: 10) {
                    navigationRow
                    rockerRow
                    transportRow
                }
            }

            bottomPlate
        }
    }

    private var navigationRow: some View {
        HStack(spacing: layout.isShort ? 10 : Spacing.l) {
            RemoteKey(systemName: "arrow.uturn.backward", label: "Back", size: layout.keySize) {
                onCommand(.back)
            }
            RemoteKey(systemName: "house", label: "Home", size: layout.keySize) {
                onCommand(.home)
            }
            RemoteKey(systemName: "line.3.horizontal", label: "Menu", size: layout.keySize) {
                onCommand(.menu)
            }
        }
    }

    private var rockerRow: some View {
        HStack(spacing: layout.isShort ? 8 : Spacing.l) {
            Rocker(
                topSystemName: "speaker.plus",
                bottomSystemName: "speaker.minus",
                topLabel: "Volume up",
                bottomLabel: "Volume down",
                width: layout.rockerWidth,
                height: layout.rockerHeight,
                onTop: { onCommand(.volumeUp) },
                onBottom: { onCommand(.volumeDown) }
            )

            RemoteKey(systemName: "speaker.slash", label: "Mute", size: layout.keySize) {
                onCommand(.mute)
            }

            Rocker(
                topSystemName: "chevron.up",
                bottomSystemName: "chevron.down",
                topLabel: "Channel up",
                bottomLabel: "Channel down",
                width: layout.rockerWidth,
                height: layout.rockerHeight,
                onTop: { onCommand(.channelUp) },
                onBottom: { onCommand(.channelDown) }
            )
        }
    }

    private var transportRow: some View {
        HStack(spacing: layout.isShort ? 10 : Spacing.l) {
            RemoteKey(systemName: "backward.fill", label: "Rewind", size: layout.isShort ? layout.keySize : layout.keySize * 0.88) {
                onCommand(.rewind)
            }
            RemoteKey(systemName: "playpause.fill", label: "Play or pause", size: layout.keySize) {
                onCommand(.playPause)
            }
            RemoteKey(systemName: "forward.fill", label: "Fast forward", size: layout.isShort ? layout.keySize : layout.keySize * 0.88) {
                onCommand(.fastForward)
            }
        }
    }

    private var display: some View {
        Button(action: onHealth) {
            HStack(spacing: Spacing.m) {
                Circle()
                    .fill(statusTint)
                    .frame(width: 7, height: 7)
                    .overlay {
                        if model.isConnected {
                            Circle()
                                .stroke(statusTint.opacity(0.4), lineWidth: 1)
                                .scaleEffect(2.2)
                        }
                    }

                VStack(alignment: .leading, spacing: 1) {
                    Text(model.device.brand.displayName)
                        .font(Typography.label)
                        .foregroundStyle(Palette.cream)
                        .lineLimit(1)
                    Text(displaySubtitle)
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.mist)
                        .lineLimit(1)
                }

                Spacer(minLength: Spacing.s)

                if model.isConnected {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(Formatters.milliseconds(model.health.averageLatency))
                            .font(Typography.numeric(.subheadline))
                            .foregroundStyle(Palette.cream)
                            .contentTransition(.numericText())
                        Text(model.device.isDemo ? "simulated" : "round trip")
                            .font(Typography.caption2)
                            .foregroundStyle(Palette.dim)
                    }
                    SignalBars(
                        score: model.health.signalScore,
                        tint: model.device.isDemo ? Palette.gold : Palette.signal
                    )
                } else if model.state.isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Palette.gold)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.dim)
                }
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Palette.ink.opacity(0.72))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.99))
        .accessibilityIdentifier("connection-status")
        .accessibilityLabel("\(model.device.name) TV health")
        .accessibilityValue("\(model.state.label), \(keyCountText)\(model.device.isDemo ? ", simulated" : "")")
    }

    private var displaySubtitle: String {
        if model.device.isDemo {
            switch model.state {
            case .connected: return "Simulated connection"
            case .connecting: return "Starting the demo…"
            case .pairing, .awaitingCode: return "Simulated connection"
            case .failed: return "Demo unavailable"
            case .disconnected: return "Simulated connection"
            }
        }
        switch model.state {
        case .connected:
            return "Connected"
        case .connecting:
            return "Reaching the TV…"
        case .pairing:
            return "Check your TV to allow"
        case .awaitingCode:
            return "Type the code shown on your TV"
        case .failed:
            return "Not connected · tap for details"
        case .disconnected:
            return "Not connected"
        }
    }

    private var keyCountText: String {
        let count = model.health.totalCommands
        return count == 1 ? "1 key sent" : "\(count) keys sent"
    }

    private var statusTint: Color {
        if model.device.isDemo {
            return model.state.isConnected ? Palette.gold : Palette.dim
        }
        switch model.state {
        case .connected: return Palette.signal
        case .connecting: return Palette.gold
        case .pairing, .awaitingCode: return Palette.gold
        case .failed: return Palette.alert
        case .disconnected: return Palette.dim
        }
    }

    private var bottomPlate: some View {
        HStack(spacing: Spacing.s) {
            Text("Clicker")
                .font(.system(size: 11, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.dim)

            Spacer()

            Button(action: onText) {
                Label("Send text", systemImage: "keyboard")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.cream)
                    .padding(.horizontal, Spacing.m)
                    .padding(.vertical, 7)
                    .background {
                        Capsule().fill(Palette.ink.opacity(0.55))
                    }
                    .overlay {
                        Capsule().strokeBorder(Palette.hairline, lineWidth: 1)
                    }
            }
            .buttonStyle(PressableStyle(scale: 0.96))
            .accessibilityIdentifier("send-text-button")
        }
        .padding(.top, 2)
    }
}


struct PairingCard: View {
    let deviceName: String
    let retry: () -> Void

    var body: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l, isHighlighted: true) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                HStack(spacing: Spacing.m) {
                    ZStack {
                        Circle()
                            .fill(Palette.gold.opacity(0.14))
                            .frame(width: 46, height: 46)
                        Image(systemName: "tv")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(Palette.gold)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Check your TV")
                            .font(Typography.title(.title3))
                            .foregroundStyle(Palette.cream)
                        Text("Click Allow on \(deviceName) to let Clicker connect.")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text("The prompt stays on screen until you choose. If you don't see it, open Settings › My Fire TV › Developer options and turn on ADB debugging.")
                    .font(Typography.caption2)
                    .foregroundStyle(Palette.dim)
                    .fixedSize(horizontal: false, vertical: true)

                SecondaryActionButton(title: "Try again", systemImage: "arrow.clockwise", action: retry)
            }
        }
    }
}

struct ConnectionFailureCard: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l) {
            HStack(alignment: .top, spacing: Spacing.m) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Palette.alert)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Couldn't connect")
                        .font(Typography.label)
                        .foregroundStyle(Palette.cream)
                    Text(message)
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: Spacing.s)

                Button("Retry", action: retry)
                    .font(Typography.label)
                    .foregroundStyle(Palette.gold)
            }
        }
    }
}
