import Foundation

/// Pure functions that turn several discovery sources and the saved list into
/// the one list the device screen shows.
enum DeviceMerge {
    struct Result: Equatable {
        /// Saved TVs first (favorites, then save order), then everything else
        /// on the network sorted by name. Names already have custom names
        /// applied.
        var devices: [TVDevice]
        /// Saved TVs whose stored host, name or model should change because
        /// the network now reports something newer.
        var savedUpdates: [TVDevice]
    }

    /// Lowercased, without an interface scope, brackets or a trailing dot, so
    /// `192.168.1.5%en0` and `192.168.1.5` compare equal.
    static func normalizedHost(_ host: String) -> String {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("["), value.hasSuffix("]") {
            value = String(value.dropFirst().dropLast())
        }
        if let percent = value.firstIndex(of: "%") {
            value = String(value[..<percent])
        }
        while value.hasSuffix(".") {
            value.removeLast()
        }
        return value
    }

    /// True for names we made up ("Fire TV at 10.0.0.4") or that are just the
    /// address.
    static func isGenericName(_ device: TVDevice) -> Bool {
        let name = device.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return true }
        let host = normalizedHost(device.host)
        let lowered = name.lowercased()
        return lowered == host
            || lowered.hasSuffix(" at \(host)")
            || placeholderNames.contains(lowered)
    }

    /// Names a source uses when the TV didn't tell us its own.
    static let placeholderNames: Set<String> = ["lg webos tv", "fire tv", "tv", "google tv", "roku", "samsung tv"]

    /// Whether the host is a resolved address rather than a Bonjour name still
    /// waiting to resolve.
    static func isAddress(_ host: String) -> Bool {
        let value = normalizedHost(host)
        return LocalNetwork.parseIPv4(value) != nil || value.contains(":")
    }

    static func richness(_ device: TVDevice) -> Int {
        var score = 0
        if device.brand != .unknown { score += 4 }
        if !isGenericName(device) { score += 2 }
        if let model = device.model, !model.isEmpty { score += 1 }
        return score
    }

    /// Collapses results that point at the same host into one TV, keeping
    /// first-seen order. The richest entry (known brand, real name, model)
    /// wins; gaps are filled from the others.
    static func dedupe(_ devices: [TVDevice]) -> [TVDevice] {
        groups(devices).map(combine)
    }

    /// Results grouped by normalized host, in first-seen order. The demo TV
    /// is dropped.
    static func groups(_ devices: [TVDevice]) -> [[TVDevice]] {
        var order: [String] = []
        var groups: [String: [TVDevice]] = [:]
        for device in devices where !device.isDemo {
            let key = normalizedHost(device.host)
            if groups[key] == nil {
                order.append(key)
            }
            groups[key, default: []].append(device)
        }
        return order.compactMap { groups[$0] }
    }

    static func combine(_ group: [TVDevice]) -> TVDevice {
        precondition(!group.isEmpty)
        var best = group[0]
        for candidate in group.dropFirst() where richness(candidate) > richness(best) {
            best = candidate
        }
        var merged = best
        let others = group.filter { $0.id != best.id }
        if isGenericName(merged), let named = others.first(where: { !isGenericName($0) }) {
            merged.name = named.name
        }
        if merged.brand == .unknown, let known = others.first(where: { $0.brand != .unknown }) {
            merged.brand = known.brand
        }
        if merged.model?.isEmpty ?? true {
            merged.model = others.lazy.compactMap(\.model).first { !$0.isEmpty }
        }
        merged.port = merged.port ?? others.lazy.compactMap(\.port).first
        merged.lastSeen = group.map(\.lastSeen).max() ?? merged.lastSeen
        return merged
    }

    /// Lays discovered TVs over the saved list. A rediscovered saved TV keeps
    /// its saved id, brand, port and custom name; it picks up the newest host,
    /// name (unless renamed) and last-seen time. Matching is by id, then by
    /// host, then by brand + the TV's own name (for a TV whose address moved).
    static func merge(saved: [TVDevice], discovered: [TVDevice]) -> Result {
        var remaining = dedupe(discovered)
        var savedOut: [TVDevice] = []
        var updates: [TVDevice] = []

        for stored in saved where !stored.isDemo {
            var index = remaining.firstIndex { $0.id == stored.id }
            if index == nil {
                // Same address, compatible brand. Two TVs that swapped DHCP
                // addresses must not overwrite each other.
                let host = normalizedHost(stored.host)
                index = remaining.firstIndex {
                    normalizedHost($0.host) == host
                        && ($0.brand == stored.brand || $0.brand == .unknown || stored.brand == .unknown)
                }
            }
            if index == nil, !isGenericName(stored) {
                index = remaining.firstIndex {
                    $0.brand == stored.brand
                        && isAddress($0.host)
                        && !isGenericName($0)
                        && $0.name.localizedCaseInsensitiveCompare(stored.name) == .orderedSame
                }
            }

            var refreshed = stored
            if let index {
                let found = remaining.remove(at: index)
                if isAddress(found.host) {
                    refreshed.host = found.host
                }
                if refreshed.model?.isEmpty ?? true {
                    refreshed.model = found.model
                }
                // `name` is the TV's own name; a custom name only changes
                // what is shown, below.
                if !isGenericName(found) {
                    refreshed.name = found.name
                }
                if refreshed.host != stored.host || refreshed.name != stored.name || refreshed.model != stored.model {
                    updates.append(refreshed)
                }
                refreshed.lastSeen = max(stored.lastSeen, found.lastSeen)
            }

            var shown = refreshed
            if let custom = shown.customName, !custom.isEmpty {
                shown.name = custom
            }
            savedOut.append(shown)
        }

        let favorites = savedOut.filter(\.isFavorite)
        let others = savedOut.filter { !$0.isFavorite }
        let unsaved = remaining.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return Result(devices: favorites + others + unsaved, savedUpdates: updates)
    }
}
