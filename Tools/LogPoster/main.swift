// Renders a text log as a dark, readable PNG for proof. Useful for server
// logs and terminal output that should be attached to a PR.
//
//   swift Tools/LogPoster/main.swift <input.log> <output.png> [title]

import AppKit
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    FileHandle.standardError.write(Data("usage: main.swift <input.log> <output.png> [title]\n".utf8))
    exit(1)
}

let inputURL = URL(fileURLWithPath: arguments[1])
let outputURL = URL(fileURLWithPath: arguments[2])
let title = arguments.count > 3 ? arguments[3] : "Log"

guard let text = try? String(contentsOf: inputURL, encoding: .utf8) else {
    FileHandle.standardError.write(Data("could not read \(inputURL.path)\n".utf8))
    exit(1)
}

let fontSize: CGFloat = 12
let lineHeight: CGFloat = 17
let characterWidth: CGFloat = 7.4
let horizontalPadding: CGFloat = 32
let verticalPadding: CGFloat = 28
let titleHeight: CGFloat = 44
let maxCharacters = 118

var lines: [String] = []
for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    let string = String(line)
    if string.count <= maxCharacters {
        lines.append(string)
    } else {
        var remaining = string
        while remaining.count > maxCharacters {
            let cut = remaining.index(remaining.startIndex, offsetBy: maxCharacters)
            lines.append(String(remaining[..<cut]))
            remaining = String(remaining[cut...])
        }
        lines.append(remaining)
    }
}

let width = CGFloat(maxCharacters) * characterWidth + horizontalPadding * 2
let height = titleHeight + CGFloat(lines.count) * lineHeight + verticalPadding * 2

let image = NSImage(size: NSSize(width: width, height: height))
image.lockFocus()

let background = NSColor(srgbRed: 0.043, green: 0.035, blue: 0.063, alpha: 1)
background.setFill()
NSRect(x: 0, y: 0, width: width, height: height).fill()

let titleAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 16, weight: .semibold),
    .foregroundColor: NSColor(srgbRed: 0.941, green: 0.718, blue: 0.369, alpha: 1)
]
(title as NSString).draw(
    at: NSPoint(x: horizontalPadding, y: height - verticalPadding - 20),
    withAttributes: titleAttributes
)

let logAttributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular),
    .foregroundColor: NSColor(srgbRed: 0.96, green: 0.93, blue: 0.89, alpha: 1)
]

for (index, line) in lines.enumerated() {
    let y = height - verticalPadding - titleHeight - CGFloat(index + 1) * lineHeight
    (line as NSString).draw(at: NSPoint(x: horizontalPadding, y: y), withAttributes: logAttributes)
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:])
else {
    FileHandle.standardError.write(Data("could not render PNG\n".utf8))
    exit(1)
}

try png.write(to: outputURL)
print("wrote \(outputURL.path)")
