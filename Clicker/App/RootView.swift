import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if app.settings.hasCompletedOnboarding {
                MainShell()
                    .transition(.opacity)
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : Motion.settle, value: app.settings.hasCompletedOnboarding)
    }
}

struct MainShell: View {
    @Environment(AppModel.self) private var app
    @State private var shellFold = FoldInfo()

    private var sidebarWidth: CGFloat {
        if shellFold.isActive && !shellFold.isTabletop {
            return max(min(shellFold.frame.minX, 540), 280)
        }
        return 370
    }

    var body: some View {
        GeometryReader { proxy in
            Group {
                if proxy.size.width >= 740 {
                    wideShell
                } else {
                    compactShell
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { app.isShowingSettings },
            set: { app.isShowingSettings = $0 }
        )) {
            SettingsView()
        }
    }

    private var compactShell: some View {
        @Bindable var app = app

        return NavigationStack(path: $app.navigationPath) {
            DeviceListScreen(showsStage: true, pushesOnSelect: true)
                .navigationDestination(for: TVDevice.self) { device in
                    if let remote = app.remote, remote.device.id == device.id {
                        RemoteScreen(model: remote)
                    } else {
                        EmptyRemoteView()
                    }
                }
        }
    }

    private var wideShell: some View {
        HStack(spacing: 0) {
            NavigationStack {
                DeviceListScreen(showsStage: false)
            }
            .frame(width: sidebarWidth)

            Rectangle()
                .fill(Palette.hairline)
                .frame(width: 1)
                .ignoresSafeArea()

            NavigationStack {
                if let remote = app.remote {
                    RemoteScreen(model: remote)
                } else {
                    EmptyRemoteView()
                }
            }
        }
        .foldAware($shellFold)
    }
}

/// The right pane before anything is chosen. On a phone this is rarely seen;
/// on iPhone Duo open, it is half the app.
struct EmptyRemoteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var fold = FoldInfo()

    var body: some View {
        ZStack {
            RoomBackground()

            GeometryReader { proxy in
                if fold.isActive && fold.isTabletop {
                    VStack(spacing: 0) {
                        stage(zoom: 1.6)
                            .frame(height: max(fold.frame.minY, 200))

                        copy
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            .padding(.horizontal, Spacing.l)
                    }
                } else if verticalSizeClass == .compact || proxy.size.height < 520 {
                    HStack(spacing: Spacing.l) {
                        stage()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        copy
                            .frame(maxWidth: 230, alignment: .leading)
                            .padding(.trailing, Spacing.l)
                    }
                    .padding(.horizontal, Spacing.l)
                } else {
                    VStack(spacing: Spacing.l) {
                        Spacer(minLength: Spacing.l)
                        stage(zoom: 1.1)
                            .frame(height: min(proxy.size.height * 0.52, 400))
                        copy
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 420)
                            .frame(maxWidth: .infinity, alignment: .center)
                        Spacer(minLength: Spacing.l)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Spacing.xl)
                    .padding(.vertical, Spacing.l)
                }
            }
        }
        .navigationTitle("Remote")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .foldAware($fold)
    }

    private func stage(zoom: CGFloat = 1) -> some View {
        ZStack {
            StageGlow(intensity: 0.22)
            TVStage3D(zoom: zoom)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text("Your living room, in your hand.")
                .font(Typography.display(.title2))
                .foregroundStyle(Palette.cream)
                .fixedSize(horizontal: false, vertical: true)

            Text("Pick a TV from the list to open its remote. Everything is free, and nothing leaves your Wi-Fi.")
                .font(Typography.caption)
                .foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
