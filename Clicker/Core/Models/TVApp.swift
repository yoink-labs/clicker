import Foundation

enum TVAppTint: String, CaseIterable, Codable, Sendable {
    case red
    case teal
    case blue
    case green
    case gold
    case plum
    case slate
}

struct TVApp: Identifiable, Hashable, Codable, Sendable {
    /// The package name, channel id or app id the TV understands.
    let id: String
    let name: String
    var tint: TVAppTint
    var monogram: String?

    var initial: String {
        if let monogram, !monogram.isEmpty { return monogram }
        return String(name.prefix(1)).uppercased()
    }

    static let demoApps: [TVApp] = [
        TVApp(id: "com.amazon.avod", name: "Prime Video", tint: .teal, monogram: "P"),
        TVApp(id: "com.netflix.ninja", name: "Netflix", tint: .red, monogram: "N"),
        TVApp(id: "com.google.android.youtube.tv", name: "YouTube", tint: .red, monogram: "Y"),
        TVApp(id: "com.disney.disneyplus", name: "Disney+", tint: .blue, monogram: "D+"),
        TVApp(id: "com.plexapp.android", name: "Plex", tint: .gold, monogram: "P"),
        TVApp(id: "com.spotify.tv.android", name: "Spotify", tint: .green, monogram: "S")
    ]
}
