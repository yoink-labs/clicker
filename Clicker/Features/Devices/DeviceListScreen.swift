import SwiftUI

struct DeviceListScreen: View {
    var showsStage: Bool = true
    var pushesOnSelect: Bool = false

    @Environment(AppModel.self) private var app
    @State private var isAddingTV = false
    @State private var renaming: TVDevice?
    @State private var renameText = ""
    @State private var forgetting: TVDevice?

    var body: some View {
        ZStack {
            RoomBackground()

            VStack(spacing: 0) {
                if showsStage {
                    HeroStage(
                        device: app.selectedDevice,
                        isLive: app.remote?.isConnected ?? false,
                        height: 360
                    )
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        if !showsStage {
                            wordmark
                        }

                        devicesSection
                        addRow
                        footer
                    }
                    .padding(.horizontal, Spacing.xl)
                    .padding(.top, showsStage ? Spacing.xl : Spacing.l)
                    .padding(.bottom, Spacing.xxxl)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    app.isShowingSettings = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .buttonStyle(.plain)
                .tint(Palette.cream)
            }
        }
        .sheet(isPresented: $isAddingTV) {
            AddTVByIPView()
        }
        .alert("Rename TV", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("Living room", text: $renameText)
                .textInputAutocapitalization(.words)
            Button("Save") {
                if let renaming {
                    app.rename(renaming, to: renameText.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Leave it empty to use the TV's own name.")
        }
        .confirmationDialog(
            "Forget \(forgetting?.name ?? "this TV")?",
            isPresented: Binding(
                get: { forgetting != nil },
                set: { if !$0 { forgetting = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Forget TV", role: .destructive) {
                if let forgetting { app.forget(forgetting) }
                forgetting = nil
            }
        } message: {
            Text("Clicker removes it from your TVs and deletes its pairing. You can add it again later.")
        }
    }

    @ViewBuilder
    private func menu(for device: TVDevice) -> some View {
        if !device.isDemo {
            Button {
                renameText = device.customName ?? ""
                renaming = device
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            Button {
                app.toggleFavorite(device)
            } label: {
                Label(device.isFavorite ? "Remove from favorites" : "Favorite", systemImage: device.isFavorite ? "star.slash" : "star")
            }
            Divider()
            Button(role: .destructive) {
                forgetting = device
            } label: {
                Label(app.isSaved(device) ? "Forget TV" : "Forget pairing", systemImage: "trash")
            }
        }
    }

    private var wordmark: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Clicker")
                .font(.system(size: 32, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.cream)
            Text("Every TV. No account.")
                .font(Typography.caption)
                .foregroundStyle(Palette.mist)
        }
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your TVs")
                    .font(Typography.title(.title3))
                    .foregroundStyle(Palette.cream)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                if app.isScanning {
                    HStack(spacing: Spacing.s) {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(Palette.gold)
                        Text("Scanning…")
                            .font(Typography.caption)
                            .foregroundStyle(Palette.mist)
                    }
                } else {
                    Button("Scan") {
                        app.scan()
                    }
                    .font(Typography.label)
                    .foregroundStyle(Palette.gold)
                }
            }

            Panel(padding: 0, cornerRadius: Radius.l) {
                VStack(spacing: 0) {
                    ForEach(Array(app.devices.enumerated()), id: \.element.id) { index, device in
                        DeviceRow(
                            device: device,
                            isSelected: device.id == app.selectedDeviceID,
                            isConnected: device.id == app.selectedDeviceID && (app.remote?.isConnected ?? false),
                            signalScore: device.id == app.selectedDeviceID ? app.remote?.health.signalScore : nil,
                            latency: device.id == app.selectedDeviceID ? app.remote?.health.averageLatency : nil
                        ) {
                            app.open(device, push: pushesOnSelect)
                        }
                        .contextMenu { menu(for: device) }
                        .accessibilityActions { menu(for: device) }

                        if index < app.devices.count - 1 {
                            Rectangle()
                                .fill(Palette.hairline)
                                .frame(height: 1)
                                .padding(.leading, 70)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
            }
            .frame(maxWidth: .infinity)

            if !app.otherDevices.isEmpty {
                Text("Touch and hold a TV to rename, favorite or forget it.")
                    .font(Typography.caption2)
                    .foregroundStyle(Palette.dim)
                    .padding(.horizontal, Spacing.xs)
            }

            if app.otherDevices.isEmpty && !app.isScanning {
                Text("Nothing else on this Wi-Fi yet. Turn the TV on, or add it by IP. For Apple TV, use the Apple TV Remote in Control Center.")
                    .font(Typography.caption2)
                    .foregroundStyle(Palette.dim)
                    .padding(.horizontal, Spacing.xs)
            }
        }
    }

    private var addRow: some View {
        Button {
            isAddingTV = true
        } label: {
            HStack(spacing: Spacing.m) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Palette.gold)
                    .frame(width: 26, height: 26)
                    .background {
                        Circle().fill(Palette.gold.opacity(0.10))
                    }

                Text("Add a TV by IP")
                    .font(Typography.bodyEmphasis)
                    .foregroundStyle(Palette.cream)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.dim)
            }
            .padding(.vertical, Spacing.s)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.99))
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.gold)
                .padding(.top, 1)
            Text("Every feature is free. No account, no cloud, no ads.")
                .font(Typography.caption2)
                .foregroundStyle(Palette.dim)
        }
    }
}

struct DeviceRow: View {
    let device: TVDevice
    let isSelected: Bool
    let isConnected: Bool
    let signalScore: Int?
    let latency: Double?
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isLargeType: Bool { typeSize.isAccessibilitySize }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                brandMark

                VStack(alignment: .leading, spacing: 3) {
                    // Large text stacks the chip under the name instead of
                    // squeezing the name down to a few letters.
                    let nameLayout = isLargeType
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: Spacing.s))
                    nameLayout {
                        Text(device.name)
                            .font(Typography.bodyEmphasis)
                            .foregroundStyle(Palette.cream)
                            .lineLimit(isLargeType ? 3 : 1)

                        if device.isDemo {
                            Chip(text: "Demo", tint: Palette.gold)
                        }
                        if device.isFavorite {
                            Image(systemName: "star.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Palette.gold)
                                .accessibilityLabel("Favorite")
                        }
                    }

                    Text(subtitle)
                        .font(Typography.caption2)
                        .foregroundStyle(isConnected ? Palette.signal : Palette.mist)
                        .lineLimit(isLargeType ? 3 : 1)
                }

                Spacer(minLength: Spacing.s)

                if isConnected, let signalScore {
                    SignalBars(
                        score: signalScore,
                        tint: device.isDemo ? Palette.gold : Palette.signal
                    )
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.dim)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.m)
            .background {
                if isSelected {
                    Rectangle()
                        .fill(Palette.gold.opacity(0.055))
                        .overlay(alignment: .leading) {
                            Rectangle()
                                .fill(Palette.gold)
                                .frame(width: 2)
                        }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.995))
        .accessibilityLabel("\(device.name), \(device.brand.displayName)\(device.isDemo ? ", demo" : "")")
        .accessibilityValue(isConnected ? (device.isDemo ? "Simulated connection" : "Connected") : subtitle)
        .accessibilityHint("Opens the remote")
    }

    private var subtitle: String {
        if isConnected {
            let latencyText = Formatters.milliseconds(latency)
            return device.isDemo
                ? "Simulated · \(latencyText)"
                : "Connected · \(latencyText)"
        }
        if device.isDemo {
            return "Try every key without a TV"
        }
        return device.connectionSummary
    }

    private var brandMark: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [device.brand.tint.opacity(0.24), device.brand.tint.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .strokeBorder(device.brand.tint.opacity(0.28), lineWidth: 1)
            Text(device.brand.monogram)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(device.brand.tint)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 42, height: 42)
        .accessibilityHidden(true)
    }
}
