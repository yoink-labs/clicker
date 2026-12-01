import Foundation

extension Duration {
    /// Round-trip measurements arrive as a `Duration`; the UI speaks ms.
    var milliseconds: Double {
        let parts = components
        return Double(parts.seconds) * 1_000
            + Double(parts.attoseconds) / 1_000_000_000_000_000
    }
}

enum Formatters {
    static func milliseconds(_ value: Double?) -> String {
        guard let value else { return "—" }
        if value < 10 {
            return String(format: "%.1f ms", value)
        }
        return "\(Int(value.rounded())) ms"
    }

    static func score(_ value: Int) -> String {
        "\(value)"
    }

    static func duration(_ interval: TimeInterval) -> String {
        guard interval >= 1 else { return "Just now" }
        let totalSeconds = Int(interval.rounded())
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        if minutes >= 60 {
            let hours = minutes / 60
            return "\(hours)h \(minutes % 60)m"
        }
        if minutes > 0 {
            return "\(minutes)m \(seconds)s"
        }
        return "\(seconds)s"
    }

    static func relative(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: .now)
    }
}
