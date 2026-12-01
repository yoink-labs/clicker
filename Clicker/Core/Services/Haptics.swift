import UIKit

@MainActor
protocol HapticsService: AnyObject {
    var isEnabled: Bool { get set }
    func keyPress()
    func success()
    func error()
    func selection()
}

@MainActor
final class SystemHaptics: HapticsService {
    var isEnabled = true

    private let soft = UIImpactFeedbackGenerator(style: .soft)
    private let notification = UINotificationFeedbackGenerator()
    private let selectionGenerator = UISelectionFeedbackGenerator()

    init() {
        soft.prepare()
        notification.prepare()
        selectionGenerator.prepare()
    }

    func keyPress() {
        guard isEnabled else { return }
        soft.impactOccurred(intensity: 0.72)
    }

    func success() {
        guard isEnabled else { return }
        notification.notificationOccurred(.success)
    }

    func error() {
        guard isEnabled else { return }
        notification.notificationOccurred(.error)
    }

    func selection() {
        guard isEnabled else { return }
        selectionGenerator.selectionChanged()
    }
}

@MainActor
final class NoHaptics: HapticsService {
    var isEnabled = false
    func keyPress() {}
    func success() {}
    func error() {}
    func selection() {}
}
