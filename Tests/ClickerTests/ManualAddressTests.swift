import Foundation
import Testing
@testable import Clicker

struct ManualAddressTests {
    @Test func parsesAHostWithTheBrandPort() {
        let address = ManualAddress.parse("192.168.1.24", defaultPort: 5555)
        #expect(address == ManualAddress(host: "192.168.1.24", port: 5555))
    }

    @Test func parsesAnExplicitPort() {
        let address = ManualAddress.parse("192.168.1.24:8060", defaultPort: 5555)
        #expect(address == ManualAddress(host: "192.168.1.24", port: 8060))
    }

    @Test func stripsASchemeAndPath() {
        let address = ManualAddress.parse("http://192.168.1.24:8060/query/device-info", defaultPort: nil)
        #expect(address == ManualAddress(host: "192.168.1.24", port: 8060))
    }

    @Test func trimsWhitespace() {
        let address = ManualAddress.parse("  10.0.0.4  ", defaultPort: nil)
        #expect(address == ManualAddress(host: "10.0.0.4", port: nil))
    }

    @Test func parsesABonjourName() {
        let address = ManualAddress.parse("living-room-tv.local", defaultPort: nil)
        #expect(address == ManualAddress(host: "living-room-tv.local", port: nil))
    }

    @Test func parsesAnIPv6LiteralWithAPort() {
        let address = ManualAddress.parse("[fe80::1]:8060", defaultPort: nil)
        #expect(address == ManualAddress(host: "fe80::1", port: 8060))
    }

    @Test func rejectsAnOutOfRangePort() {
        #expect(ManualAddress.parse("192.168.1.24:70000", defaultPort: nil) == nil)
    }

    @Test func rejectsJunkAfterAColon() {
        #expect(ManualAddress.parse("192.168.1.24:abc", defaultPort: nil) == nil)
    }

    @Test func rejectsEmptyInput() {
        #expect(ManualAddress.parse("   ", defaultPort: nil) == nil)
    }
}

struct TVHealthStoreTests {
    @MainActor
    @Test func scoresFollowTheLatencyCurve() {
        #expect(TVHealthStore.score(for: 10) == 100)
        #expect(TVHealthStore.score(for: 15) == 100)
        #expect(TVHealthStore.score(for: 40) == 90)
        #expect(TVHealthStore.score(for: 100) == 70)
        #expect(TVHealthStore.score(for: 250) == 40)
        #expect(TVHealthStore.score(for: 1_000) == 10)
    }

    @MainActor
    @Test func recordsLatencyAndCommandCounts() {
        let store = TVHealthStore()
        store.connected()
        store.record(latency: .milliseconds(20), command: .up)
        store.record(latency: .milliseconds(40), command: .volumeUp)
        store.record(latency: .milliseconds(30), command: nil)

        #expect(store.samples.count == 3)
        #expect(store.averageLatency == 30)
        #expect(store.fastestLatency == 20)
        #expect(store.slowestLatency == 40)
        #expect(store.totalCommands == 2)
        #expect(store.count(for: .navigation) == 1)
        #expect(store.count(for: .volume) == 1)
        #expect(store.lastCommand == .volumeUp)
    }

    @MainActor
    @Test func reconnectingStartsAFreshSession() {
        let store = TVHealthStore()
        store.connected()
        store.record(latency: .milliseconds(20), command: .select)
        #expect(store.totalCommands == 1)

        store.connected()
        #expect(store.samples.isEmpty)
        #expect(store.totalCommands == 0)
        #expect(store.lastCommand == nil)
    }
}
