import Foundation

/// A typed address: `192.168.1.24`, `192.168.1.24:5555`, `[fe80::1]:8060`,
/// or a Bonjour name. Scheme and path are stripped because people paste URLs.
struct ManualAddress: Equatable, Sendable {
    let host: String
    let port: Int?

    static func parse(_ raw: String, defaultPort: Int?) -> ManualAddress? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if let schemeRange = text.range(of: "://") {
            text = String(text[schemeRange.upperBound...])
        }
        if let slash = text.firstIndex(of: "/") {
            text = String(text[..<slash])
        }
        guard !text.isEmpty else { return nil }

        var host = text
        var port: Int?

        if text.hasPrefix("["), let close = text.firstIndex(of: "]") {
            host = String(text[text.index(after: text.startIndex)..<close])
            let remainder = text[text.index(after: close)...]
            if remainder.hasPrefix(":") {
                guard let parsed = Int(remainder.dropFirst()), (1...65535).contains(parsed) else {
                    return nil
                }
                port = parsed
            }
        } else if let colon = text.lastIndex(of: ":") {
            let portText = text[text.index(after: colon)...]
            if let parsed = Int(portText) {
                guard (1...65535).contains(parsed) else { return nil }
                port = parsed
                host = String(text[..<colon])
            } else if !portText.isEmpty {
                return nil
            }
        }

        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard !host.isEmpty, !host.contains(" "), !host.contains("/") else { return nil }

        return ManualAddress(host: host, port: port ?? defaultPort)
    }
}
