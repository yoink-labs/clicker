import Foundation
import Observation

@MainActor
@Observable
final class SettingsStore {
    private enum Key {
        static let haptics = "clicker.haptics.enabled"
        static let onboarding = "clicker.onboarding.complete"
        static let autoConnect = "clicker.devices.auto-connect-last"
        static let liveActivity = "clicker.liveActivity.enabled"
    }

    private let defaults: UserDefaults

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) }
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.onboarding) }
    }

    /// Reopen the last TV that connected when the app launches.
    var autoConnectLastTV: Bool {
        didSet { defaults.set(autoConnectLastTV, forKey: Key.autoConnect) }
    }

    /// Show the remote on the Lock Screen and Dynamic Island while connected.
    var liveActivityEnabled: Bool {
        didSet { defaults.set(liveActivityEnabled, forKey: Key.liveActivity) }
    }

    init(defaults: UserDefaults = .standard, forceOnboardingComplete: Bool = false) {
        self.defaults = defaults
        hapticsEnabled = defaults.object(forKey: Key.haptics) as? Bool ?? true
        autoConnectLastTV = defaults.object(forKey: Key.autoConnect) as? Bool ?? true
        liveActivityEnabled = defaults.object(forKey: Key.liveActivity) as? Bool ?? true
        hasCompletedOnboarding = forceOnboardingComplete
            || (defaults.object(forKey: Key.onboarding) as? Bool ?? false)
    }
}
