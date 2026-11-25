import SwiftUI
import WidgetKit

/// One static entry. The widget shows controls only, never TV state it cannot
/// know (there is no App Group, so the extension cannot read the app's data).
struct StaticRemoteEntry: TimelineEntry {
    let date: Date
}

struct StaticRemoteProvider: TimelineProvider {
    func placeholder(in context: Context) -> StaticRemoteEntry {
        StaticRemoteEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (StaticRemoteEntry) -> Void) {
        completion(StaticRemoteEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StaticRemoteEntry>) -> Void) {
        completion(Timeline(entries: [StaticRemoteEntry(date: .now)], policy: .never))
    }
}

// MARK: - Home Screen

struct QuickRemoteWidget: Widget {
    let kind = "dev.yoinklabs.clicker.quick-remote"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StaticRemoteProvider()) { _ in
            QuickRemoteView()
                .containerBackground(for: .widget) {
                    WidgetPalette.room
                }
        }
        .configurationDisplayName("Quick Remote")
        .description("Play, pause, mute and volume for the TV Clicker is connected to.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickRemoteView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .systemMedium:
            medium
        default:
            small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(subtitle: nil)
            Spacer(minLength: 0)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    WidgetKeyButton(key: .playPause, prominent: true)
                    WidgetKeyButton(key: .mute)
                }
                GridRow {
                    WidgetKeyButton(key: .volumeDown)
                    WidgetKeyButton(key: .volumeUp)
                }
            }
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader()
            Spacer(minLength: 0)
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    WidgetKeyButton(key: .back)
                    WidgetKeyButton(key: .playPause, prominent: true)
                    WidgetKeyButton(key: .home)
                }
                GridRow {
                    WidgetKeyButton(key: .volumeDown)
                    WidgetKeyButton(key: .mute)
                    WidgetKeyButton(key: .volumeUp)
                }
            }
        }
    }
}

// MARK: - Lock Screen

struct LockScreenRemoteWidget: Widget {
    let kind = "dev.yoinklabs.clicker.lock-remote"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StaticRemoteProvider()) { _ in
            LockScreenRemoteView()
                .containerBackground(for: .widget) {
                    Color.clear
                }
        }
        .configurationDisplayName("Remote Keys")
        .description("Play, pause and mute from the Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

struct LockScreenRemoteView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryRectangular:
            rectangular
        default:
            circular
        }
    }

    private var circular: some View {
        Button(intent: PlayPauseTVIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "playpause.fill")
                    .font(.title3.weight(.semibold))
                    .widgetAccentable()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Play/Pause")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Clicker", systemImage: "av.remote.fill")
                .font(.caption.weight(.semibold))
                .widgetAccentable()
            HStack(spacing: 6) {
                accessoryKey(.volumeDown)
                accessoryKey(.playPause)
                accessoryKey(.mute)
                accessoryKey(.volumeUp)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accessoryKey(_ key: RemoteButton) -> some View {
        Button(intent: SendRemoteKeyIntent(key: key)) {
            Image(systemName: key.symbolName)
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 26)
                .background(AccessoryWidgetBackground().clipShape(Capsule()))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(key.title)
    }
}

#Preview(as: .systemSmall) {
    QuickRemoteWidget()
} timeline: {
    StaticRemoteEntry(date: .now)
}

#Preview(as: .systemMedium) {
    QuickRemoteWidget()
} timeline: {
    StaticRemoteEntry(date: .now)
}
