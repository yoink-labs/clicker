import AppIntents

/// Siri and Shortcuts phrases. App target only: an app has exactly one provider.
/// Every phrase names the app, which App Shortcuts requires.
struct ClickerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayPauseTVIntent(),
            phrases: [
                "Pause the TV with \(.applicationName)",
                "Play the TV with \(.applicationName)",
                "Resume the TV with \(.applicationName)"
            ],
            shortTitle: "Play/Pause",
            systemImageName: "playpause.fill"
        )
        AppShortcut(
            intent: MuteTVIntent(),
            phrases: [
                "Mute the TV with \(.applicationName)",
                "Unmute the TV with \(.applicationName)"
            ],
            shortTitle: "Mute",
            systemImageName: "speaker.slash.fill"
        )
        AppShortcut(
            intent: VolumeUpTVIntent(),
            phrases: [
                "Turn the TV up with \(.applicationName)",
                "Turn up the TV with \(.applicationName)"
            ],
            shortTitle: "Volume Up",
            systemImageName: "speaker.plus.fill"
        )
        AppShortcut(
            intent: VolumeDownTVIntent(),
            phrases: [
                "Turn the TV down with \(.applicationName)",
                "Turn down the TV with \(.applicationName)"
            ],
            shortTitle: "Volume Down",
            systemImageName: "speaker.minus.fill"
        )
        AppShortcut(
            intent: SendRemoteKeyIntent(),
            phrases: [
                "Press \(\.$key) on the TV with \(.applicationName)",
                "Send \(\.$key) with \(.applicationName)"
            ],
            shortTitle: "Press a Key",
            systemImageName: "av.remote.fill"
        )
        AppShortcut(
            intent: OpenRemoteIntent(),
            phrases: [
                "Open the remote in \(.applicationName)",
                "Open \(.applicationName) remote"
            ],
            shortTitle: "Open Remote",
            systemImageName: "av.remote"
        )
    }
}
