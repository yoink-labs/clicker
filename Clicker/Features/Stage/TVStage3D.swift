import RealityKit
import SwiftUI

/// The 3D product shot. Drag to turn it; the scene is built in code and needs
/// no assets.
struct TVStage3D: View {
    var isLive: Bool = false
    var zoom: CGFloat = 1

    @State private var scene = TVStageScene()
    @State private var lastTranslation: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            RealityView { content in
                content.camera = .virtual
                content.environment = .default
                scene.buildIfNeeded()
                content.add(scene.root)
                for light in scene.lights {
                    content.add(light)
                }
            } update: { _ in
                scene.setLive(isLive)
            } placeholder: {
                TVStagePlaceholder()
            }
            .gesture(orbitGesture)
            .onAppear {
                scene.setZoom(zoom * autoZoom(for: proxy.size))
            }
            .onChange(of: proxy.size) { _, size in
                scene.setZoom(zoom * autoZoom(for: size))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("A TV and a remote in a dark room")
        .accessibilityHint("Drag to turn the scene")
    }

    private func autoZoom(for size: CGSize) -> CGFloat {
        guard size.height > 0 else { return 1 }
        return min(max(size.height / 360, 1), 1.9)
    }

    private var orbitGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let delta = CGSize(
                    width: value.translation.width - lastTranslation.width,
                    height: value.translation.height - lastTranslation.height
                )
                lastTranslation = value.translation
                scene.orbit(by: delta)
            }
            .onEnded { _ in
                lastTranslation = .zero
            }
    }
}

/// Shown for the moment RealityKit takes to warm up. It is the same set,
/// drawn flat, so the stage never flashes empty.
struct TVStagePlaceholder: View {
    var body: some View {
        GeometryReader { proxy in
            let width = min(proxy.size.width * 0.72, 360)
            let height = width * 0.5625

            VStack(spacing: height * 0.055) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Palette.inkDeep)
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(hex: 0x1B0F2C), Color(hex: 0x7A2E45), Color(hex: 0xD97A46)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .padding(4)
                }
                .frame(width: width, height: height)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Palette.hairlineStrong, lineWidth: 1)
                }

                Capsule()
                    .fill(Palette.velvetHi)
                    .frame(width: width * 0.24, height: 5)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }
}
