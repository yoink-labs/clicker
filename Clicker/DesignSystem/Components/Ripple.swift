import SwiftUI

/// One ring left behind by a key press. The view removes itself after it
/// finishes expanding; the parent owns the lifetime.
struct Ripple: Identifiable, Equatable {
    let id = UUID()
    let location: CGPoint
    var tint: Color = Palette.gold
    var size: CGFloat = 46
}

struct RippleLayer: View {
    var ripples: [Ripple]

    var body: some View {
        ZStack {
            ForEach(ripples) { ripple in
                RippleRing(ripple: ripple)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct RippleRing: View {
    let ripple: Ripple
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false

    var body: some View {
        Circle()
            .stroke(ripple.tint.opacity(0.75), lineWidth: 1.5)
            .frame(width: ripple.size, height: ripple.size)
            .scaleEffect(isExpanded ? 3.0 : 0.35)
            .opacity(isExpanded ? 0 : 0.9)
            .position(ripple.location)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(Motion.ripple) { isExpanded = true }
            }
    }
}

/// Drives a short-lived list of ripples for a control.
@MainActor
@Observable
final class RippleController {
    private(set) var ripples: [Ripple] = []

    func emit(at location: CGPoint, tint: Color = Palette.gold) {
        let ripple = Ripple(location: location, tint: tint)
        ripples.append(ripple)
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            self?.ripples.removeAll { $0.id == ripple.id }
        }
    }
}
