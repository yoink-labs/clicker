// Generates Clicker's app icon and grain texture.
//
//   swift Tools/IconGenerator/main.swift <app-icon.png> <grain.png>
//
// The output files are committed, so this only needs to run when the artwork
// changes. Everything is drawn with Core Graphics: no external assets.

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    FileHandle.standardError.write(Data("usage: main.swift <app-icon.png> <grain.png>\n".utf8))
    exit(1)
}

let iconURL = URL(fileURLWithPath: arguments[1])
let grainURL = URL(fileURLWithPath: arguments[2])

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "IconGenerator", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create PNG destination"])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "IconGenerator", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not write PNG"])
    }
}

// MARK: - App icon

func makeIcon() -> CGImage {
    let size = 1024
    let context = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    // The room: a warm plum falling to near black.
    let background = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0x1E1426), color(0x0A070D)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        background,
        start: CGPoint(x: 512, y: 1024),
        end: CGPoint(x: 512, y: 0),
        options: []
    )

    // Tungsten glow behind the remote.
    let glow = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0xE9B45C, alpha: 0.38), color(0xE9B45C, alpha: 0)] as CFArray,
        locations: [0, 1]
    )!
    context.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 512, y: 500),
        startRadius: 0,
        endCenter: CGPoint(x: 512, y: 500),
        endRadius: 460,
        options: []
    )

    // Remote body.
    let bodyRect = CGRect(x: 332, y: 128, width: 360, height: 768)
    let bodyPath = CGPath(
        roundedRect: bodyRect,
        cornerWidth: 116,
        cornerHeight: 116,
        transform: nil
    )
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -28), blur: 70, color: color(0x000000, alpha: 0.55))
    context.addPath(bodyPath)
    context.setFillColor(color(0x17101E))
    context.fillPath()
    context.restoreGState()

    // Body highlight and hairline.
    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    let sheen = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(0xFFFFFF, alpha: 0.09), color(0xFFFFFF, alpha: 0)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(
        sheen,
        start: CGPoint(x: 332, y: 896),
        end: CGPoint(x: 332, y: 560),
        options: []
    )
    context.restoreGState()

    context.addPath(bodyPath)
    context.setStrokeColor(color(0xF6EFE4, alpha: 0.16))
    context.setLineWidth(5)
    context.strokePath()

    // Status LED.
    context.setFillColor(color(0xE9B45C))
    context.fillEllipse(in: CGRect(x: 500, y: 806, width: 24, height: 24))

    // D-pad ring and OK key.
    context.setStrokeColor(color(0xE9B45C))
    context.setLineWidth(38)
    context.strokeEllipse(in: CGRect(x: 390, y: 456, width: 244, height: 244))
    context.setFillColor(color(0xE9B45C))
    context.fillEllipse(in: CGRect(x: 470, y: 536, width: 84, height: 84))

    // Four quiet keys under the pad.
    context.setFillColor(color(0xF6EFE4, alpha: 0.42))
    for row in 0..<2 {
        for column in 0..<2 {
            let rect = CGRect(
                x: 414 + CGFloat(column) * 108,
                y: 316 - CGFloat(row) * 92,
                width: 88,
                height: 52
            )
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 26, cornerHeight: 26, transform: nil))
            context.fillPath()
        }
    }

    // A single home key below the rows.
    context.setFillColor(color(0xF6EFE4, alpha: 0.30))
    context.fillEllipse(in: CGRect(x: 482, y: 196, width: 60, height: 60))

    return context.makeImage()!
}

// MARK: - Grain

func makeGrain() -> CGImage {
    let size = 160
    let pixels = UnsafeMutablePointer<UInt8>.allocate(capacity: size * size * 4)
    defer { pixels.deallocate() }
    var generator = SystemRandomNumberGenerator()
    for index in stride(from: 0, to: size * size * 4, by: 4) {
        let value = UInt8.random(in: 0...255, using: &generator)
        pixels[index] = value
        pixels[index + 1] = value
        pixels[index + 2] = value
        pixels[index + 3] = 255
    }
    let data = Data(bytes: pixels, count: size * size * 4)
    let provider = CGDataProvider(data: data as CFData)!
    return CGImage(
        width: size,
        height: size,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
    )!
}

do {
    try FileManager.default.createDirectory(at: iconURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: grainURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try writePNG(makeIcon(), to: iconURL)
    try writePNG(makeGrain(), to: grainURL)
    print("wrote \(iconURL.path)")
    print("wrote \(grainURL.path)")
} catch {
    FileHandle.standardError.write(Data("icon generation failed: \(error)\n".utf8))
    exit(1)
}
