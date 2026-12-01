import SwiftUI
import WidgetKit

@main
struct ClickerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        QuickRemoteWidget()
        LockScreenRemoteWidget()
        PlayPauseControl()
        MuteControl()
        OpenRemoteControl()
        RemoteLiveActivityWidget()
    }
}
