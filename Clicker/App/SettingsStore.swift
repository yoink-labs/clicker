import Foundation
import Observation

@MainActor
@Observable
final class SettingsStore {
    private enum Key {
        static let haptics = "clicker.haptics.enabled"
        static let onboarding = "clicker.onboarding.complete"
    }

    private let defaults: UserDefaults

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Key.haptics) }
    }

    var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.onboarding) }
    }

    init(defaults: UserDefaults = .standard, forceOnboardingComplete: Bool = false) {
        self.defaults = defaults
        hapticsEnabled = defaults.object(forKey: Key.haptics) as? Bool ?? true
        hasCompletedOnboarding = forceOnboardingComplete
            || (defaults.object(forKey: Key.onboarding) as? Bool ?? false)
    }
}
