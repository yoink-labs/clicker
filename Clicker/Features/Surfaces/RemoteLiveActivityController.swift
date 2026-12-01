import ActivityKit
import Foundation

/// Starts, updates and ends the "connected TV" Live Activity. App target only.
///
/// Suggested settings key for the toggle (not wired here):
/// `clicker.liveActivity.enabled`, default `false`.
@MainActor
final class RemoteLiveActivityController {
    static let shared = RemoteLiveActivityController()

    private var activity: Activity<RemoteActivityAttributes>?

    /// Whether the person allows Live Activities for Clicker at all.
    var isAvailable: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    var isRunning: Bool { current != nil }

    /// The activity this process started, or one left over from an earlier run.
    private var current: Activity<RemoteActivityAttributes>? {
        if let activity, activity.activityState == .active || activity.activityState == .stale {
            return activity
        }
        return Activity<RemoteActivityAttributes>.activities.first {
            $0.activityState == .active || $0.activityState == .stale
        }
    }

    /// Starts an activity for a connected TV, replacing any earlier one.
    /// Live Activities can only start while the app is in the foreground.
    func start(tvName: String, brand: String, isConnected: Bool = true) {
        guard isAvailable else { return }
        let attributes = RemoteActivityAttributes(tvName: tvName, brandName: brand)
        let state = RemoteActivityAttributes.ContentState(
            isConnected: isConnected,
            lastCommandLabel: nil,
            startedAt: .now
        )

        if let existing = current, existing.attributes.tvName == tvName {
            activity = existing
            update(isConnected: isConnected)
            return
        }

        endAll()
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: nil),
                pushType: nil
            )
        } catch {
            activity = nil
        }
    }

    /// Updates the running activity. Does nothing when none is running.
    /// - Parameters:
    ///   - isConnected: the new connection state, or nil to keep it.
    ///   - lastCommandLabel: the last key's label, or nil to keep it.
    func update(isConnected: Bool? = nil, lastCommandLabel: String? = nil) {
        guard let activity = current else { return }
        self.activity = activity
        var state = activity.content.state
        if let isConnected {
            state.isConnected = isConnected
        }
        if let lastCommandLabel {
            state.lastCommandLabel = lastCommandLabel
        }
        guard state != activity.content.state else { return }
        let content = ActivityContent(state: state, staleDate: nil)
        let id = activity.id
        Task {
            await Self.apply(content, toActivityWithID: id, ending: false)
        }
    }

    /// Ends every Clicker Live Activity right away.
    func end() {
        endAll()
    }

    /// A fresh launch has no live connection, so anything left on the Lock
    /// Screen from an earlier run must stop claiming it is connected.
    func reconcileOnLaunch() {
        update(isConnected: false)
    }

    private func endAll() {
        let running = Activity<RemoteActivityAttributes>.activities
        activity = nil
        for item in running {
            var state = item.content.state
            state.isConnected = false
            let content = ActivityContent(state: state, staleDate: nil)
            let id = item.id
            Task {
                await Self.apply(content, toActivityWithID: id, ending: true)
            }
        }
    }

    /// `Activity` is not Sendable, so the async ActivityKit calls look the
    /// activity up again off the main actor instead of carrying it across.
    nonisolated private static func apply(
        _ content: ActivityContent<RemoteActivityAttributes.ContentState>,
        toActivityWithID id: String,
        ending: Bool
    ) async {
        guard let activity = Activity<RemoteActivityAttributes>.activities.first(where: { $0.id == id }) else {
            return
        }
        if ending {
            await activity.end(content, dismissalPolicy: .immediate)
        } else {
            await activity.update(content)
        }
    }
}
