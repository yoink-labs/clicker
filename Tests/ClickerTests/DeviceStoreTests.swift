import Foundation
import Testing
@testable import Clicker

func makeDevice(
    name: String = "Living Room Roku",
    brand: TVBrand = .roku,
    host: String = "192.168.1.30",
    port: Int? = 8060,
    model: String? = nil,
    discovery: DiscoveryMethod = .scan,
    lastSeen: Date = Date(timeIntervalSince1970: 1_000),
    id: UUID = UUID()
) -> TVDevice {
    TVDevice(
        id: id,
        name: name,
        brand: brand,
        host: host,
        port: port,
        model: model,
        discovery: discovery,
        lastSeen: lastSeen
    )
}

func freshDefaults() -> UserDefaults {
    let name = "clicker-tests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@MainActor
struct DeviceStoreTests {
    @Test func savedTVsSurviveARoundTrip() {
        let defaults = freshDefaults()
        let store = DeviceStore.userDefaults(defaults)
        let roku = makeDevice()
        let fire = makeDevice(name: "Fire TV at 192.168.1.40", brand: .fireTV, host: "192.168.1.40", port: 5555, discovery: .manual)

        store.upsert(roku)
        store.upsert(fire)
        store.rename(id: roku.id, to: "  Den  ")
        store.setFavorite(id: fire.id, true)
        store.recordConnection(id: fire.id)

        let reloaded = DeviceStore.userDefaults(defaults)
        #expect(reloaded.devices.map(\.id) == [roku.id, fire.id])
        #expect(reloaded.devices[0].customName == "Den")
        #expect(reloaded.devices[0].name == "Living Room Roku")
        #expect(reloaded.devices[1].isFavorite)
        #expect(reloaded.devices[1].port == 5555)
        #expect(reloaded.lastConnectedID == fire.id)
        #expect(reloaded.lastConnected?.host == "192.168.1.40")
    }

    @Test func theDemoTVIsNeverStored() {
        let store = DeviceStore.inMemory()
        #expect(store.upsert(.demo) == nil)
        store.recordConnection(id: TVDevice.demo.id)
        #expect(store.devices.isEmpty)
        #expect(store.lastConnectedID == nil)
    }

    @Test func upsertMatchesByHostAndKeepsWhatThePersonChose() {
        let store = DeviceStore.inMemory()
        let saved = makeDevice(name: "Roku at 192.168.1.30", model: nil)
        store.upsert(saved)
        store.rename(id: saved.id, to: "Bedroom")
        store.setFavorite(id: saved.id, true)

        let again = makeDevice(name: "Living Room Roku", host: "192.168.1.30", model: "Roku Ultra", id: UUID())
        let result = store.upsert(again)

        #expect(store.devices.count == 1)
        #expect(result?.id == saved.id)
        #expect(result?.customName == "Bedroom")
        #expect(result?.isFavorite == true)
        #expect(result?.model == "Roku Ultra")
    }

    @Test func forgetRemovesTheTVAndTheLastConnection() {
        let store = DeviceStore.inMemory()
        let device = makeDevice()
        store.upsert(device)
        store.recordConnection(id: device.id)

        store.forget(id: device.id)

        #expect(store.devices.isEmpty)
        #expect(store.lastConnectedID == nil)
    }

    @Test func anEmptyNameClearsTheCustomName() {
        let store = DeviceStore.inMemory()
        let device = makeDevice()
        store.upsert(device)
        store.rename(id: device.id, to: "Den")
        store.rename(id: device.id, to: "   ")
        #expect(store.devices.first?.customName == nil)
    }

    @Test func aTVSavedByAnOlderBuildStillDecodes() throws {
        // The TVDevice shape before customName / isFavorite / .scan existed.
        let json = """
        {
          "devices": [
            {
              "id": "6B1E2F4A-1111-4222-8333-944455556666",
              "name": "Fire TV at 192.168.1.40",
              "brand": "fireTV",
              "host": "192.168.1.40",
              "port": 5555,
              "discovery": "manual",
              "lastSeen": "2026-01-02T03:04:05Z"
            },
            {
              "id": "6B1E2F4A-1111-4222-8333-944455557777",
              "name": "Mystery",
              "brand": "someFutureBrand",
              "host": "192.168.1.41",
              "discovery": "bonjour",
              "lastSeen": "2026-01-02T03:04:05Z"
            }
          ]
        }
        """
        let defaults = freshDefaults()
        defaults.set(Data(json.utf8), forKey: "clicker.saved-tvs")

        let store = DeviceStore.userDefaults(defaults)

        #expect(store.devices.count == 2)
        let fire = try #require(store.devices.first)
        #expect(fire.customName == nil)
        #expect(fire.isFavorite == false)
        #expect(fire.brand == .fireTV)
        #expect(fire.port == 5555)
        #expect(fire.model == nil)
        #expect(store.devices[1].brand == .unknown)
        #expect(store.devices[1].port == nil)
        #expect(store.lastConnectedID == nil)
    }

    @Test func aBareArrayOfTVsAlsoDecodes() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode([makeDevice()])
        let snapshot = try #require(DeviceStore.decode(data))
        #expect(snapshot.devices.count == 1)
    }

    @Test func theFileBackendWritesAndReads() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "clicker-tests-\(UUID().uuidString)")
            .appending(path: "saved-tvs.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let device = makeDevice()

        DeviceStore(backend: FileDeviceStoreBackend(url: url)).upsert(device)
        let reloaded = DeviceStore(backend: FileDeviceStoreBackend(url: url))

        #expect(reloaded.devices.map(\.id) == [device.id])
    }
}
