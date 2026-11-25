import Darwin
import Foundation

/// The phone's own IPv4 address on Wi-Fi and the hosts around it.
enum LocalNetwork {
    struct Interface: Equatable, Sendable {
        let name: String
        /// Host byte order.
        let address: UInt32
        /// Host byte order.
        let netmask: UInt32

        var addressString: String { LocalNetwork.format(address) }
        var netmaskString: String { LocalNetwork.format(netmask) }
        var prefixLength: Int { netmask.nonzeroBitCount }
    }

    /// The sweep never covers more than this many prefix bits' worth of hosts,
    /// even on a /16 office network.
    static let widestPrefix = 24

    // MARK: - Live

    /// en0 if it has a private IPv4 address, otherwise the first other
    /// private-range interface that isn't cellular, a VPN or loopback.
    static func currentWiFiInterface() -> Interface? {
        pickInterface(from: allIPv4Interfaces())
    }

    /// The addresses to sweep for the current Wi-Fi network.
    static func currentHosts() -> [String] {
        guard let interface = currentWiFiInterface() else { return [] }
        return hosts(address: interface.address, netmask: interface.netmask)
    }

    static func allIPv4Interfaces() -> [Interface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        var result: [Interface] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0 else { continue }
            guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            guard let mask = entry.pointee.ifa_netmask else { continue }

            let address = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            let netmask = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
            }
            result.append(
                Interface(name: String(cString: entry.pointee.ifa_name), address: address, netmask: netmask)
            )
        }
        return result
    }

    // MARK: - Pure

    static func pickInterface(from interfaces: [Interface]) -> Interface? {
        let excludedPrefixes = ["pdp_ip", "utun", "ipsec", "lo", "awdl", "llw", "ap", "anpi", "gif", "stf"]
        let candidates = interfaces.filter { interface in
            isPrivate(interface.address)
                && interface.netmask != 0
                && !excludedPrefixes.contains { interface.name.hasPrefix($0) }
        }
        if let en0 = candidates.first(where: { $0.name == "en0" }) {
            return en0
        }
        if let ethernet = candidates.first(where: { $0.name.hasPrefix("en") }) {
            return ethernet
        }
        return candidates.first
    }

    /// 10/8, 172.16/12 and 192.168/16.
    static func isPrivate(_ address: UInt32) -> Bool {
        let a = address >> 24
        let b = (address >> 16) & 0xFF
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168)
    }

    /// Every usable host on the subnet, capped at a /24 around `address`,
    /// without the network, broadcast or the phone's own address.
    static func hosts(address: UInt32, netmask: UInt32) -> [String] {
        let prefix = netmask.nonzeroBitCount
        guard prefix > 0, prefix <= 30 else { return [] }
        let effectivePrefix = max(prefix, widestPrefix)
        let mask: UInt32 = effectivePrefix == 32 ? .max : ~(UInt32.max >> UInt32(effectivePrefix))
        let network = address & mask
        let broadcast = network | ~mask
        guard broadcast > network + 1 else { return [] }
        return ((network + 1)..<broadcast)
            .filter { $0 != address }
            .map(format)
    }

    static func hosts(ip: String, netmask: String) -> [String] {
        guard let address = parseIPv4(ip), let mask = parseIPv4(netmask) else { return [] }
        return hosts(address: address, netmask: mask)
    }

    static func parseIPv4(_ string: String) -> UInt32? {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy({ $0.isASCII && $0.isNumber }), let octet = UInt32(part), octet <= 255 else {
                return nil
            }
            value = value << 8 | octet
        }
        return value
    }

    static func format(_ address: UInt32) -> String {
        "\(address >> 24).\((address >> 16) & 0xFF).\((address >> 8) & 0xFF).\(address & 0xFF)"
    }
}
