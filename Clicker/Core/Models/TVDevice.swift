import Foundation

enum DiscoveryMethod: String, Codable, Sendable {
    case bonjour
    case ssdp
    case manual
    case demo
    /// Found by the unicast sweep of the local /24 (`SubnetScanner`).
    case scan

    var displayName: String {
        switch self {
        case .bonjour: "Found on Wi-Fi"
        case .ssdp: "Found on Wi-Fi"
        case .scan: "Found on Wi-Fi"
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
    /// The name the person gave this TV. Rediscovery never overwrites it.
    var customName: String? = nil
    var isFavorite: Bool = false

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
        brand: .demo,
        host: "demo.clicker.local",
        port: nil,
        model: nil,
        discovery: .demo,
        lastSeen: .now
    )
}

extension TVDevice {
    private enum CodingKeys: String, CodingKey {
        case id, name, brand, host, port, model, discovery, lastSeen
        case customName, isFavorite
    }

    /// Fields added after the first release decode with defaults, so TVs saved
    /// by an older build still load.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        brand = (try? container.decode(TVBrand.self, forKey: .brand)) ?? .unknown
        host = try container.decode(String.self, forKey: .host)
        port = try container.decodeIfPresent(Int.self, forKey: .port)
        model = try container.decodeIfPresent(String.self, forKey: .model)
        discovery = (try? container.decode(DiscoveryMethod.self, forKey: .discovery)) ?? .manual
        lastSeen = try container.decodeIfPresent(Date.self, forKey: .lastSeen) ?? .distantPast
        customName = try container.decodeIfPresent(String.self, forKey: .customName)
        isFavorite = try container.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
    }
}
