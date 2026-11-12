import Foundation

enum DiscoveryMethod: String, Codable, Sendable {
    case bonjour
    case ssdp
    case manual
    case demo

    var displayName: String {
        switch self {
        case .bonjour: "Found on Wi-Fi"
        case .ssdp: "Found on Wi-Fi"
        case .manual: "Added by IP"
        case .demo: "Demo"
        }
    }
}

struct TVDevice: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var name: String
    var brand: TVBrand
    var host: String
    var port: Int?
    var model: String?
    var discovery: DiscoveryMethod
    var lastSeen: Date

    var isDemo: Bool { discovery == .demo }

    var address: String {
        guard let port else { return host }
        return "\(host):\(port)"
    }

    var connectionSummary: String {
        var parts = [brand.displayName]
        if let model, !model.isEmpty {
            parts.append(model)
        }
        return parts.joined(separator: " · ")
    }

    static let demo = TVDevice(
        id: UUID(uuidString: "C11C4E00-0000-4000-8000-000000000001") ?? UUID(),
        name: "Clicker Demo TV",
        brand: .fireTV,
        host: "demo.clicker.local",
        port: 5555,
        model: "Fire TV Stick",
        discovery: .demo,
        lastSeen: .now
    )
}
