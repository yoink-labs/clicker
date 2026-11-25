import SwiftUI

struct RemoteLayout {
    let size: CGSize

    /// Landscape on a phone: the remote lies on its side.
    var isShort: Bool { size.height < 520 }
    var isCompact: Bool { size.height < 760 }
    /// iPhone SE and other short portrait screens.
    var isTiny: Bool { !isShort && size.height < 640 }
    var dpadSize: CGFloat {
        if isShort {
            return max(min(size.height - 170, 200), 150)
        }
        let cap: CGFloat = isTiny ? 186 : (isCompact ? 210 : 246)
        return max(min(size.width - 130, cap), 150)
    }
    var touchpadHeight: CGFloat { dpadSize + (isTiny ? 20 : 44) }
    var spacing: CGFloat { isShort ? 8 : (isTiny ? 8 : (isCompact ? 10 : 12)) }
    var keySize: CGFloat { isShort ? 44 : (isCompact ? 44 : 48) }
    var rockerWidth: CGFloat { isShort ? 48 : (isCompact ? 54 : 58) }
    var rockerHeight: CGFloat { isShort ? 92 : (isTiny ? 90 : (isCompact ? 96 : 108)) }
}

struct RemoteScreen: View {
    @Bindable var model: RemoteViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("remote.mode") private var mode: RemoteMode = .buttons
    @State private var isShowingHealth = false
    @State private var isShowingText = false
    @State private var isShowingVoice = false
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
                                mode: $mode,
                                onHealth: { isShowingHealth = true },
                                onText: { isShowingText = true },
                                onVoice: { isShowingVoice = true }
                            )

                            AppLauncher(model: model)
                        }
                        .frame(maxWidth: layout.isShort ? 760 : 430)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, Spacing.l)
                        .padding(.top, Spacing.s)
                        .padding(.bottom, Spacing.xxl)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
            }
        }
        .environment(\.remoteInput, RemoteInput(model: model))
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
                .disabled(!model.supports(.power))
                .accessibilityIdentifier("power-button")
            }
        }
        .sheet(isPresented: $isShowingHealth) {
            TVHealthSheet(model: model)
        }
        .sheet(isPresented: $isShowingText) {
            SendTextSheet(model: model)
        }
        .sheet(isPresented: $isShowingVoice) {
            VoiceSearchSheet(model: model)
        }
        .task {
            await model.connectIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.refreshConnection() }
            } else if phase == .background {
                model.endHold()
            }
        }
        .overlay(alignment: .top) {
            errorToast
        }
        .animation(Motion.settle, value: model.errorMessage)
        .foldAware($fold)
    }

    /// iPhone Duo half-folded on a table: the status and apps stand up on the
    /// top half, the controls lie flat on the bottom half under the thumbs.
    private func tabletop(layout: RemoteLayout, fold: FoldInfo, viewport: CGSize) -> some View {
        let topHeight = max(min(fold.frame.minY - Spacing.s, viewport.height - 300), 140)
        let bottomHeight = max(viewport.height - fold.frame.maxY, 260)
        let bottomLayout = RemoteLayout(size: CGSize(width: viewport.width, height: min(bottomHeight, 480)))

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    connectionNotice

                    RemoteBody(
                        model: model,
                        layout: RemoteLayout(size: CGSize(width: viewport.width, height: 500)),
                        mode: $mode,
                        showsControls: false,
                        onHealth: { isShowingHealth = true },
                        onText: { isShowingText = true },
                        onVoice: { isShowingVoice = true }
                    )

                    AppLauncher(model: model)
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Spacing.l)
                .padding(.top, Spacing.m)
            }
            .frame(height: topHeight)

            Spacer(minLength: fold.frame.height + Spacing.s)

            VStack(spacing: Spacing.m) {
                RemoteFace(mode: mode, layout: bottomLayout, isSideBySide: true)
                UtilityRow(
                    layout: bottomLayout,
                    onKeyboard: { isShowingText = true },
                    onVoice: { isShowingVoice = true }
                )
            }
            .padding(.horizontal, Spacing.l)
            .padding(.bottom, Spacing.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var connectionNotice: some View {
        switch model.state {
        case .pairing:
            PairingCard(device: model.device) {
                Task { await model.retry() }
            }
        case .awaitingCode:
            PairingCodeCard(model: model)
        case .failed(let message):
            ConnectionFailureCard(message: message) {
                Task { await model.retry() }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var errorToast: some View {
        if let message = model.errorMessage {
            Text(message)
                .font(Typography.caption)
                .foregroundStyle(Palette.cream)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.s)
                .background {
                    Capsule().fill(Palette.velvetHi)
                }
                .overlay {
                    Capsule().strokeBorder(Palette.alert.opacity(0.55), lineWidth: 1)
                }
                .padding(.horizontal, Spacing.xl)
                .padding(.top, Spacing.s)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
                .onAppear {
                    UIAccessibility.post(notification: .announcement, argument: message)
                }
        }
    }
}

/// Picks the face for the current mode.
struct RemoteFace: View {
    let mode: RemoteMode
    let layout: RemoteLayout
    var isSideBySide = false

    var body: some View {
        switch mode {
        case .buttons: ButtonsFace(layout: layout, isSideBySide: isSideBySide)
        case .touchpad: TouchpadFace(layout: layout, isSideBySide: isSideBySide)
        case .numbers: NumbersFace(layout: layout, isSideBySide: isSideBySide)
        }
    }
}

/// The remote itself: one body, a small status display, the face for the
/// chosen mode, and the shared utility keys.
struct RemoteBody: View {
    let model: RemoteViewModel
    let layout: RemoteLayout
    @Binding var mode: RemoteMode
    var showsControls: Bool = true
    let onHealth: () -> Void
    let onText: () -> Void
    let onVoice: () -> Void

    var body: some View {
        VStack(spacing: layout.spacing) {
            display

            if showsControls {
                RemoteModePicker(mode: $mode)
                    .frame(maxWidth: 360)

                RemoteFace(mode: mode, layout: layout, isSideBySide: layout.isShort)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                    .id(mode)

                UtilityRow(layout: layout, onKeyboard: onText, onVoice: onVoice)
                    .padding(.top, 2)
            } else {
                RemoteModePicker(mode: $mode)
                    .frame(maxWidth: 360)
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.top, layout.isShort ? 10 : Spacing.m)
        .padding(.bottom, Spacing.l)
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
