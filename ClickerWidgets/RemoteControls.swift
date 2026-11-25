import AppIntents
import SwiftUI
import WidgetKit

// iOS 18 Control Center, Lock Screen and Action button controls.

struct PlayPauseControl: ControlWidget {
    static let kind = "dev.yoinklabs.clicker.control.play-pause"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: PlayPauseTVIntent()) {
                Label("Play/Pause", systemImage: "playpause.fill")
            }
        }
        .displayName("TV Play/Pause")
        .description("Plays or pauses the TV Clicker is connected to.")
    }
}

struct MuteControl: ControlWidget {
    static let kind = "dev.yoinklabs.clicker.control.mute"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: MuteTVIntent()) {
                Label("Mute TV", systemImage: "speaker.slash.fill")
            }
        }
        .displayName("Mute TV")
        .description("Mutes or unmutes the TV Clicker is connected to.")
    }
}

struct OpenRemoteControl: ControlWidget {
    static let kind = "dev.yoinklabs.clicker.control.open-remote"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenRemoteIntent()) {
                Label("TV Remote", systemImage: "av.remote.fill")
            }
        }
        .displayName("Open TV Remote")
        .description("Opens Clicker on the remote.")
    }
}
