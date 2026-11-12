import CoreGraphics
import RealityKit
import UIKit

/// The product shot: a slim TV with a living picture on it and a remote
/// resting in front, lit like a room at night. Everything is generated in
/// code, so there is no model to ship or download.
@MainActor
final class TVStageScene {
    let root = Entity()
    private(set) var lights: [Entity] = []

    private let tvGroup = Entity()
    private let remotePivot = Entity()
    private var screenGlow: PointLight?
    private var built = false

    private var yaw: Float = -0.30
    private var pitch: Float = 0.06
    private var zoom: Float = 1

    func buildIfNeeded() {
        guard !built else { return }
        built = true

        root.position = [0, 0.04, -0.95]
        root.addChild(tvGroup)
        root.addChild(remotePivot)

        buildTV()
        buildRemote()
        buildLights()
        applyOrientation()
    }

    func orbit(by delta: CGSize) {
        yaw += Float(delta.width) * 0.0055
        pitch += Float(delta.height) * 0.0035
        pitch = min(max(pitch, -0.18), 0.30)
        applyOrientation()
    }

    func resetOrientation() {
        yaw = -0.30
        pitch = 0.06
        applyOrientation()
    }

    /// Larger stages get a larger set, so the TV fills the frame on a phone
    /// and on the Duo's inner display instead of shrinking into the middle.
    func setZoom(_ value: CGFloat) {
        let clamped = Float(min(max(value, 0.8), 2.6))
        zoom = clamped
        root.scale = SIMD3(repeating: clamped)
    }

    /// The screen warms up a little when a TV is connected.
    func setLive(_ isLive: Bool) {
        screenGlow?.light.intensity = isLive ? 900 : 420
    }

    // MARK: - Geometry

    private func buildTV() {
        let body = ModelEntity(
            mesh: .generateBox(width: 2.05, height: 1.20, depth: 0.055, cornerRadius: 0.022),
            materials: [metal(UIColor(white: 0.055, alpha: 1), roughness: 0.32)]
        )
        body.position = [0, 0.24, 0]
        tvGroup.addChild(body)

        let screenEntity = ModelEntity(
            mesh: .generateBox(width: 1.94, height: 1.09, depth: 0.006, cornerRadius: 0.010),
            materials: [UnlitMaterial(color: UIColor(white: 0.4, alpha: 1))]
        )
        screenEntity.position = [0, 0.24, 0.032]
        if let texture = makeScreenTexture() {
            screenEntity.model?.materials = [UnlitMaterial(texture: texture)]
        }
        tvGroup.addChild(screenEntity)

        // A hairline of light along the bottom bezel, like a real set.
        let led = ModelEntity(
            mesh: .generateBox(width: 0.035, height: 0.008, depth: 0.006, cornerRadius: 0.004),
            materials: [UnlitMaterial(color: UIColor(red: 0.91, green: 0.70, blue: 0.36, alpha: 1))]
        )
        led.position = [0, -0.325, 0.031]
        tvGroup.addChild(led)

        let neck = ModelEntity(
            mesh: .generateBox(width: 0.10, height: 0.16, depth: 0.09, cornerRadius: 0.02),
            materials: [metal(UIColor(white: 0.08, alpha: 1), roughness: 0.4)]
        )
        neck.position = [0, -0.46, -0.01]
        tvGroup.addChild(neck)

        let foot = ModelEntity(
            mesh: .generateBox(width: 0.78, height: 0.022, depth: 0.26, cornerRadius: 0.011),
            materials: [metal(UIColor(white: 0.07, alpha: 1), roughness: 0.35)]
        )
        foot.position = [0, -0.55, 0.01]
        tvGroup.addChild(foot)
    }

    private func buildRemote() {
        remotePivot.position = [0.74, -0.34, 0.24]
        remotePivot.scale = [0.78, 0.78, 0.78]
        remotePivot.orientation = simd_quatf(angle: -0.42, axis: [0, 1, 0])
            * simd_quatf(angle: 0.18, axis: [1, 0, 0])
            * simd_quatf(angle: 0.10, axis: [0, 0, 1])

        let shell = ModelEntity(
            mesh: .generateBox(width: 0.25, height: 0.66, depth: 0.05, cornerRadius: 0.065),
            materials: [SimpleMaterial(
                color: UIColor(red: 0.10, green: 0.07, blue: 0.13, alpha: 1),
                roughness: 0.55,
                isMetallic: false
            )]
        )
        remotePivot.addChild(shell)

        // A warm ring around the D-pad.
        let ring = ModelEntity(
            mesh: .generateCylinder(height: 0.006, radius: 0.086),
            materials: [goldMaterial()]
        )
        ring.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        ring.position = [0, 0.13, 0.028]
        remotePivot.addChild(ring)

        let ringInset = ModelEntity(
            mesh: .generateCylinder(height: 0.008, radius: 0.064),
            materials: [SimpleMaterial(
                color: UIColor(red: 0.09, green: 0.06, blue: 0.11, alpha: 1),
                roughness: 0.6,
                isMetallic: false
            )]
        )
        ringInset.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        ringInset.position = [0, 0.13, 0.032]
        remotePivot.addChild(ringInset)

        let ok = ModelEntity(
            mesh: .generateCylinder(height: 0.006, radius: 0.028),
            materials: [goldMaterial()]
        )
        ok.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        ok.position = [0, 0.13, 0.038]
        remotePivot.addChild(ok)

        for index in 0..<4 {
            let column: Float = index % 2 == 0 ? -0.055 : 0.055
            let row: Float = index < 2 ? -0.09 : -0.19
            let key = ModelEntity(
                mesh: .generateCylinder(height: 0.005, radius: 0.020),
                materials: [SimpleMaterial(
                    color: UIColor(white: 0.62, alpha: 1),
                    roughness: 0.5,
                    isMetallic: false
                )]
            )
            key.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            key.position = [column, row, 0.029]
            remotePivot.addChild(key)
        }

        let led = ModelEntity(
            mesh: .generateCylinder(height: 0.004, radius: 0.008),
            materials: [goldMaterial()]
        )
        led.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        led.position = [0, 0.275, 0.028]
        remotePivot.addChild(led)
    }

    private func buildLights() {
        let key = DirectionalLight()
        key.light.color = UIColor(red: 1.0, green: 0.86, blue: 0.68, alpha: 1)
        key.light.intensity = 5200
        key.look(at: [0, 0, 0], from: [-1.4, 2.1, 2.2], relativeTo: nil)
        lights.append(key)

        let fill = DirectionalLight()
        fill.light.color = UIColor(red: 0.58, green: 0.66, blue: 1.0, alpha: 1)
        fill.light.intensity = 1600
        fill.look(at: [0, 0, 0], from: [1.8, 0.4, 1.6], relativeTo: nil)
        lights.append(fill)

        let rim = PointLight()
        rim.light.color = UIColor(red: 0.95, green: 0.72, blue: 0.38, alpha: 1)
        rim.light.intensity = 900
        rim.light.attenuationRadius = 3.2
        rim.position = [1.35, 0.55, 0.8]
        lights.append(rim)

        let glow = PointLight()
        glow.light.color = UIColor(red: 1.0, green: 0.72, blue: 0.52, alpha: 1)
        glow.light.intensity = 420
        glow.light.attenuationRadius = 2.4
        glow.position = [0, 0.28, 0.55]
        lights.append(glow)
        screenGlow = glow
    }

    private func applyOrientation() {
        root.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
            * simd_quatf(angle: pitch, axis: [1, 0, 0])
    }

    private func metal(_ color: UIColor, roughness: Float) -> SimpleMaterial {
        SimpleMaterial(color: color, roughness: MaterialScalarParameter(floatLiteral: roughness), isMetallic: true)
    }

    private func goldMaterial() -> SimpleMaterial {
        SimpleMaterial(
            color: UIColor(red: 0.92, green: 0.71, blue: 0.37, alpha: 1),
            roughness: MaterialScalarParameter(floatLiteral: 0.28),
            isMetallic: true
        )
    }

    // MARK: - The picture

    /// A generated sunset. The TV is showing something worth looking at, which
    /// is the whole point of the product.
    private func makeScreenTexture() -> TextureResource? {
        let width = 960
        let height = 540
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let sky = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(srgbRed: 0.07, green: 0.05, blue: 0.16, alpha: 1),
                CGColor(srgbRed: 0.36, green: 0.16, blue: 0.34, alpha: 1),
                CGColor(srgbRed: 0.93, green: 0.48, blue: 0.31, alpha: 1)
            ] as CFArray,
            locations: [0, 0.55, 1]
        )!
        context.drawLinearGradient(
            sky,
            start: CGPoint(x: 0, y: height),
            end: CGPoint(x: 0, y: 0),
            options: []
        )

        let sun = CGGradient(
            colorsSpace: colorSpace,
            colors: [
                CGColor(srgbRed: 1.0, green: 0.86, blue: 0.62, alpha: 0.98),
                CGColor(srgbRed: 1.0, green: 0.62, blue: 0.34, alpha: 0.45),
                CGColor(srgbRed: 1.0, green: 0.5, blue: 0.28, alpha: 0)
            ] as CFArray,
            locations: [0, 0.35, 1]
        )!
        context.drawRadialGradient(
            sun,
            startCenter: CGPoint(x: 640, y: 190),
            startRadius: 0,
            endCenter: CGPoint(x: 640, y: 190),
            endRadius: 280,
            options: []
        )

        // Water line and city skyline.
        context.setFillColor(CGColor(srgbRed: 0.05, green: 0.03, blue: 0.09, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: 58))

        let buildings: [(CGFloat, CGFloat, CGFloat)] = [
            (0, 58, 118), (52, 46, 168), (96, 66, 136), (158, 42, 204),
            (198, 62, 158), (258, 54, 188), (310, 78, 128), (386, 48, 226),
            (430, 66, 176), (494, 58, 148), (548, 86, 198), (632, 52, 168),
            (682, 72, 214), (752, 58, 136), (808, 82, 186), (888, 68, 156)
        ]

        for (x, buildingWidth, buildingHeight) in buildings {
            context.setFillColor(CGColor(srgbRed: 0.07, green: 0.04, blue: 0.10, alpha: 1))
            context.fill(CGRect(x: x, y: 58, width: buildingWidth, height: buildingHeight))

            context.setFillColor(CGColor(srgbRed: 1.0, green: 0.72, blue: 0.42, alpha: 0.42))
            var row = 0
            while CGFloat(row) * 14 + 10 < buildingHeight {
                var column = 0
                while CGFloat(column) * 12 + 8 < buildingWidth {
                    if (row + column) % 4 != 0 {
                        context.fill(
                            CGRect(
                                x: x + 5 + CGFloat(column) * 12,
                                y: 58 + 8 + CGFloat(row) * 14,
                                width: 3,
                                height: 4
                            )
                        )
                    }
                    column += 1
                }
                row += 1
            }
        }

        // Antennae.
        context.setStrokeColor(CGColor(srgbRed: 0.07, green: 0.04, blue: 0.10, alpha: 1))
        context.setLineWidth(2)
        context.move(to: CGPoint(x: 406, y: 284))
        context.addLine(to: CGPoint(x: 406, y: 330))
        context.strokePath()
        context.move(to: CGPoint(x: 720, y: 272))
        context.addLine(to: CGPoint(x: 720, y: 312))
        context.strokePath()

        // Warm reflections on the water.
        for index in 0..<10 {
            let y = CGFloat(index) * 5 + 4
            let alpha = 0.10 - Double(index) * 0.008
            context.setFillColor(CGColor(srgbRed: 1.0, green: 0.62, blue: 0.36, alpha: alpha))
            context.fill(
                CGRect(
                    x: 560 + CGFloat(index % 3) * 20,
                    y: y,
                    width: 160,
                    height: 1
                )
            )
        }

        guard let image = context.makeImage() else { return nil }
        return try? TextureResource(
            image: image,
            options: TextureResource.CreateOptions(semantic: .color)
        )
    }
}
