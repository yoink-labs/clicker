import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct RemoteLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RemoteActivityAttributes.self) { context in
            RemoteActivityLockScreenView(context: context)
                .activityBackgroundTint(WidgetPalette.ink.opacity(0.92))
                .activitySystemActionForegroundColor(WidgetPalette.gold)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(context.attributes.tvName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(WidgetPalette.cream)
                            .lineLimit(1)
                    } icon: {
                        Image(systemName: "av.remote.fill")
                            .foregroundStyle(WidgetPalette.gold)
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ConnectionBadge(isConnected: context.state.isConnected)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    LastCommandLine(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ActivityKeyRow(compact: true)
                        .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "av.remote.fill")
                    .foregroundStyle(WidgetPalette.gold)
            } compactTrailing: {
                Circle()
                    .fill(context.state.isConnected ? WidgetPalette.signal : WidgetPalette.dim)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(context.state.isConnected ? "Connected" : "Not connected")
            } minimal: {
                Image(systemName: "av.remote.fill")
                    .foregroundStyle(context.state.isConnected ? WidgetPalette.gold : WidgetPalette.dim)
            }
            .keylineTint(WidgetPalette.gold)
        }
    }
}

struct RemoteActivityLockScreenView: View {
    let context: ActivityViewContext<RemoteActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "av.remote.fill")
                    .foregroundStyle(WidgetPalette.gold)
                VStack(alignment: .leading, spacing: 1) {
                    Text(context.attributes.tvName)
                        .font(.system(.headline, design: .serif, weight: .semibold))
                        .foregroundStyle(WidgetPalette.cream)
                        .lineLimit(1)
                    Text(context.attributes.brandName)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(WidgetPalette.mist)
                }
                Spacer(minLength: 8)
                ConnectionBadge(isConnected: context.state.isConnected)
            }
            LastCommandLine(state: context.state)
            ActivityKeyRow(compact: false)
        }
        .padding(16)
    }
}

private struct ConnectionBadge: View {
    let isConnected: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isConnected ? WidgetPalette.signal : WidgetPalette.dim)
                .frame(width: 7, height: 7)
            Text(isConnected ? "Connected" : "Not connected")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isConnected ? WidgetPalette.signal : WidgetPalette.mist)
        }
    }
}

private struct LastCommandLine: View {
    let state: RemoteActivityAttributes.ContentState

    var body: some View {
        Group {
            if !state.isConnected {
                Text("Open Clicker to reconnect")
            } else if let label = state.lastCommandLabel {
                Text("Last key: \(label)")
            } else {
                Text("Connected \(state.startedAt, style: .relative) ago")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(WidgetPalette.mist)
        .lineLimit(1)
    }
}

private struct ActivityKeyRow: View {
    let compact: Bool

    var body: some View {
        HStack(spacing: 8) {
            WidgetKeyButton(key: .playPause, size: compact ? 38 : 42, prominent: true)
            WidgetKeyButton(key: .volumeDown, size: compact ? 38 : 42)
            WidgetKeyButton(key: .volumeUp, size: compact ? 38 : 42)
            WidgetKeyButton(key: .mute, size: compact ? 38 : 42)
        }
    }
}
