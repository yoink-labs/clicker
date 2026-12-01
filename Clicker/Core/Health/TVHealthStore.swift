import Foundation
import Observation

/// Everything the health sheet knows is measured, not invented: round-trip
/// latency for each key, how many commands of each kind went out, and how long
/// this session has been live.
@MainActor
@Observable
final class TVHealthStore {
    struct Sample: Identifiable, Equatable, Sendable {
        let id = UUID()
        let date: Date
        let milliseconds: Double
    }

    private(set) var samples: [Sample] = []
    private(set) var commandCounts: [TVCommandKind: Int] = [:]
    private(set) var connectedAt: Date?
    private(set) var lastCommand: TVCommand?
    private(set) var lastCommandAt: Date?

    private let sampleLimit = 48

    func connected(at date: Date = .now) {
        connectedAt = date
        samples = []
        commandCounts = [:]
        lastCommand = nil
        lastCommandAt = nil
    }

    func disconnected() {
        connectedAt = nil
    }

    func record(latency: Duration, command: TVCommand?) {
        samples.append(Sample(date: .now, milliseconds: latency.milliseconds))
        if samples.count > sampleLimit {
            samples.removeFirst(samples.count - sampleLimit)
        }

        if let command {
            commandCounts[command.kind, default: 0] += 1
            lastCommand = command
            lastCommandAt = .now
        }
    }

    var averageLatency: Double? {
        guard !samples.isEmpty else { return nil }
        return samples.reduce(0) { $0 + $1.milliseconds } / Double(samples.count)
    }

    var fastestLatency: Double? {
        samples.map(\.milliseconds).min()
    }

    var slowestLatency: Double? {
        samples.map(\.milliseconds).max()
    }

    /// 100 is instant. The curve is gentle at the top so the number feels
    /// stable instead of twitching on every key.
    var signalScore: Int {
        guard let averageLatency else { return 0 }
        return Self.score(for: averageLatency)
    }

    var totalCommands: Int {
        commandCounts.values.reduce(0, +)
    }

    var sessionDuration: TimeInterval {
        guard let connectedAt else { return 0 }
        return Date.now.timeIntervalSince(connectedAt)
    }

    func count(for kind: TVCommandKind) -> Int {
        commandCounts[kind, default: 0]
    }

    static func score(for milliseconds: Double) -> Int {
        let ms = max(milliseconds, 1)
        let score: Double
        switch ms {
        case ..<15:
            score = 100
        case ..<40:
            score = 100 - (ms - 15) / 25 * 10
        case ..<100:
            score = 90 - (ms - 40) / 60 * 20
        case ..<250:
            score = 70 - (ms - 100) / 150 * 30
        default:
            score = max(10, 40 - (ms - 250) / 250 * 30)
        }
        return Int(score.rounded())
    }
}
