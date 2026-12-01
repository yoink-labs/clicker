import SwiftUI

@main
struct ClickerApp: App {
    @State private var app: AppModel

    init() {
        let model = AppModel.live()
        _app = State(initialValue: model)
        Self.installIntentBridge(for: model)
        RemoteLiveActivityController.shared.reconcileOnLaunch()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(Palette.gold)
                // Keep a running Live Activity honest about the remote.
                .onChange(of: app.remote?.isConnected) { _, isConnected in
                    RemoteLiveActivityController.shared.update(isConnected: isConnected ?? false)
                }
                .onChange(of: app.remote?.lastSent) { _, command in
                    guard let command else { return }
                    RemoteLiveActivityController.shared.update(lastCommandLabel: command.label)
                }
        }
    }

    /// Routes Siri, Shortcuts, widget, control and Live Activity keys to the
    /// remote the person picked. Runs in the app process only.
    private static func installIntentBridge(for model: AppModel) {
        RemoteIntentBridge.handler = { [weak model] command in
            guard let remote = model?.remoteForIntent() else {
                throw RemoteIntentError.noTV
            }
            try await remote.perform(command)
            RemoteLiveActivityController.shared.update(
                isConnected: true,
                lastCommandLabel: command.label
            )
            return remote.device.name
        }
    }
}
