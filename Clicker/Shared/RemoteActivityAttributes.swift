import ActivityKit
import Foundation

/// The Live Activity shown while a TV is connected. Compiled into both the app
/// (which starts, updates and ends it) and the widget extension (which draws it).
struct RemoteActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var isConnected: Bool
        /// The label of the last key that was sent, if any.
        var lastCommandLabel: String?
        var startedAt: Date
    }

    var tvName: String
    /// The brand's display name, e.g. "Fire TV".
    var brandName: String
}
