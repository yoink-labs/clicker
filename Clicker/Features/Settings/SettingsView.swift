import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                RoomBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: Spacing.xl) {
                        about
                        feel
                        howItWorks
                        footer
                    }
                    .padding(Spacing.xl)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Palette.cream)
                }
            }
        }
        .presentationBackground(Palette.ink)
    }

    private var about: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l) {
            HStack(spacing: Spacing.m) {
                ClickerMark(size: 56)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Clicker")
                        .font(Typography.title(.title3))
                        .foregroundStyle(Palette.cream)
                    Text("Version \(version)")
                        .font(Typography.caption2)
                        .foregroundStyle(Palette.mist)
                }

                Spacer()
            }
        }
    }

    private var feel: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l) {
            VStack(alignment: .leading, spacing: Spacing.l) {
                Text("Feel")
                    .font(Typography.title(.title3))
                    .foregroundStyle(Palette.cream)
                    .accessibilityAddTraits(.isHeader)

                Toggle(isOn: Binding(
                    get: { app.settings.hapticsEnabled },
                    set: { app.setHaptics($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Haptics")
                            .font(Typography.bodyEmphasis)
                            .foregroundStyle(Palette.cream)
                        Text("A tap on every key.")
                            .font(Typography.caption2)
                            .foregroundStyle(Palette.mist)
                    }
                }
                .tint(Palette.gold)
                .accessibilityIdentifier("haptics-toggle")
            }
        }
    }

    private var howItWorks: some View {
        Panel(padding: Spacing.l, cornerRadius: Radius.l) {
            VStack(alignment: .leading, spacing: Spacing.m) {
                Text("How it works")
                    .font(Typography.title(.title3))
                    .foregroundStyle(Palette.cream)
                    .accessibilityAddTraits(.isHeader)

                Text("Clicker finds TVs on your Wi-Fi and talks to them directly. There is no account, no server and no analytics. Nothing you press leaves the room.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: Spacing.s) {
                    infoRow(systemName: "wifi", text: "Uses the Local Network permission to discover TVs.")
                    infoRow(systemName: "lock.shield", text: "Pairing keys stay in the iOS Keychain on this iPhone.")
                    infoRow(systemName: "hand.raised", text: "Free, with every feature unlocked.")
                }

                SecondaryActionButton(title: "Replay the intro", systemImage: "arrow.counterclockwise") {
                    dismiss()
                    app.replayOnboarding()
                }
            }
        }
    }

    private func infoRow(systemName: String, text: String) -> some View {
        HStack(alignment: .top, spacing: Spacing.s) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.gold)
                .frame(width: 20)
            Text(text)
                .font(Typography.caption2)
                .foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(spacing: Spacing.xs) {
            Text("Made by Yoink Labs")
                .font(Typography.caption)
                .foregroundStyle(Palette.mist)
            Link("yoinklabs.dev", destination: URL(string: "https://yoinklabs.dev")!)
                .font(Typography.caption2)
                .foregroundStyle(Palette.gold)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Spacing.s)
    }

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}
