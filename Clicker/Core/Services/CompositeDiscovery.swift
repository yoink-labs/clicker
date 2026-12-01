import Foundation

/// Runs several discovery sources at once (Bonjour and the subnet sweep in the
/// app) and publishes one list with one row per host.
///
/// Each TV keeps the same id across updates even when a different source
/// becomes the richest, so a selected row stays selected.
@MainActor
final class CompositeDiscovery: DeviceDiscovery {
    var onUpdate: (([TVDevice]) -> Void)?

    var isScanning: Bool {
        sources.contains { $0.isScanning }
    }

    private let sources: [any DeviceDiscovery]
    private var latest: [[TVDevice]]
    /// "id:<source id>" and "host:<host>" → the id we publish.
    private var stableIDs: [String: UUID] = [:]

    init(sources: [any DeviceDiscovery]) {
        self.sources = sources
        latest = Array(repeating: [], count: sources.count)
        for (index, source) in sources.enumerated() {
            source.onUpdate = { [weak self] devices in
                self?.receive(devices, from: index)
            }
        }
    }

    /// Bonjour plus the unicast sweep of the current Wi-Fi /24.
    static func live() -> CompositeDiscovery {
        CompositeDiscovery(sources: [BonjourDiscoveryService(), SubnetDiscoveryService()])
    }

    func start() {
        sources.forEach { $0.start() }
    }

    func stop() {
        sources.forEach { $0.stop() }
    }

    /// The current merged list, also what `onUpdate` last received.
    private(set) var devices: [TVDevice] = []

    private func receive(_ devices: [TVDevice], from index: Int) {
        latest[index] = devices
        self.devices = merge(latest.flatMap { $0 })
        onUpdate?(self.devices)
    }

    private func merge(_ all: [TVDevice]) -> [TVDevice] {
        var used = Set<UUID>()
        return DeviceMerge.groups(all).map { group in
            let combined = DeviceMerge.combine(group)
            let keys = group.map { "id:\($0.id.uuidString)" }
                + ["host:\(DeviceMerge.normalizedHost(combined.host))"]
            var id = keys.lazy.compactMap { self.stableIDs[$0] }.first ?? combined.id
            if used.contains(id) {
                id = group.first { !used.contains($0.id) }?.id ?? UUID()
            }
            used.insert(id)
            for key in keys {
                stableIDs[key] = id
            }
            return combined.with(id: id)
        }
    }
}

extension TVDevice {
    /// The same TV under another id.
    func with(id: UUID) -> TVDevice {
        TVDevice(
            id: id,
            name: name,
            brand: brand,
            host: host,
            port: port,
            model: model,
            discovery: discovery,
            lastSeen: lastSeen,
            customName: customName,
            isFavorite: isFavorite
        )
    }
}
