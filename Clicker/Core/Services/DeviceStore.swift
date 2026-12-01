import Foundation
import Observation

/// Where the saved-TV list lives. The app uses a JSON file in Application
/// Support; tests use UserDefaults or memory.
protocol DeviceStoreBackend: Sendable {
    func load() -> Data?
    func save(_ data: Data)
}

/// The TVs the person has added or connected to, in the order they were
/// saved. The demo TV is never stored.
@MainActor
@Observable
final class DeviceStore {
    struct Snapshot: Codable, Equatable {
        var version: Int = 1
        var devices: [TVDevice] = []
        var lastConnectedID: UUID?

        init(devices: [TVDevice] = [], lastConnectedID: UUID? = nil) {
            self.devices = devices
            self.lastConnectedID = lastConnectedID
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
            devices = try container.decodeIfPresent([TVDevice].self, forKey: .devices) ?? []
            lastConnectedID = try container.decodeIfPresent(UUID.self, forKey: .lastConnectedID)
        }
    }

    private(set) var devices: [TVDevice]
    private(set) var lastConnectedID: UUID?

    private let backend: any DeviceStoreBackend

    init(backend: any DeviceStoreBackend) {
        self.backend = backend
        let snapshot = backend.load().flatMap(Self.decode) ?? Snapshot()
        devices = snapshot.devices.filter { !$0.isDemo }
        lastConnectedID = snapshot.lastConnectedID
        if let lastConnectedID, !devices.contains(where: { $0.id == lastConnectedID }) {
            self.lastConnectedID = nil
        }
    }

    static func inMemory() -> DeviceStore {
        DeviceStore(backend: MemoryDeviceStoreBackend())
    }

    static func persistent() -> DeviceStore {
        DeviceStore(backend: FileDeviceStoreBackend(url: FileDeviceStoreBackend.defaultURL))
    }

    static func userDefaults(_ defaults: UserDefaults, key: String = "clicker.saved-tvs") -> DeviceStore {
        DeviceStore(backend: UserDefaultsDeviceStoreBackend(defaults: defaults, key: key))
    }

    // MARK: - Reading

    var lastConnected: TVDevice? {
        guard let lastConnectedID else { return nil }
        return device(id: lastConnectedID)
    }

    func device(id: UUID) -> TVDevice? {
        devices.first { $0.id == id }
    }

    func contains(_ device: TVDevice) -> Bool {
        match(for: device) != nil
    }

    // MARK: - Writing

    /// Saves a TV, or refreshes the saved copy of the same TV (same id, or the
    /// same host). The saved id, custom name and favorite flag always win.
    @discardableResult
    func upsert(_ device: TVDevice) -> TVDevice? {
        guard !device.isDemo else { return nil }
        if let index = match(for: device) {
            var saved = devices[index]
            saved.host = device.host
            saved.port = device.port ?? saved.port
            saved.model = device.model ?? saved.model
            if device.brand != .unknown {
                saved.brand = device.brand
            }
            if saved.customName == nil {
                saved.name = device.name
            }
            saved.lastSeen = max(saved.lastSeen, device.lastSeen)
            if saved != devices[index] {
                devices[index] = saved
                persist()
            }
            return saved
        }
        var new = device
        if let custom = new.customName, custom.isEmpty {
            new.customName = nil
        }
        devices.append(new)
        persist()
        return new
    }

    /// Updates a saved TV in place (host moved, the TV's own name changed)
    /// without touching the custom name, favorite or port. `device.name` must
    /// be the TV's own name, as in `DeviceMerge.Result.savedUpdates`. Unknown
    /// ids are ignored.
    func refresh(_ device: TVDevice) {
        guard let index = devices.firstIndex(where: { $0.id == device.id }) else { return }
        var saved = devices[index]
        saved.host = device.host
        saved.model = device.model ?? saved.model
        saved.name = device.name
        saved.lastSeen = max(saved.lastSeen, device.lastSeen)
        guard saved != devices[index] else { return }
        devices[index] = saved
        persist()
    }

    /// An empty name clears the custom name.
    func rename(id: UUID, to name: String) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        devices[index].customName = trimmed.isEmpty ? nil : trimmed
        persist()
    }

    func setFavorite(id: UUID, _ isFavorite: Bool) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        guard devices[index].isFavorite != isFavorite else { return }
        devices[index].isFavorite = isFavorite
        persist()
    }

    func forget(id: UUID) {
        let before = devices.count
        devices.removeAll { $0.id == id }
        let clearedLast = lastConnectedID == id
        if clearedLast {
            lastConnectedID = nil
        }
        if devices.count != before || clearedLast {
            persist()
        }
    }

    func recordConnection(id: UUID) {
        guard devices.contains(where: { $0.id == id }), lastConnectedID != id else { return }
        lastConnectedID = id
        persist()
    }

    // MARK: - Private

    private func match(for device: TVDevice) -> Int? {
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            return index
        }
        let host = DeviceMerge.normalizedHost(device.host)
        return devices.firstIndex { DeviceMerge.normalizedHost($0.host) == host }
    }

    private func persist() {
        let snapshot = Snapshot(devices: devices, lastConnectedID: lastConnectedID)
        guard let data = Self.encode(snapshot) else { return }
        backend.save(data)
    }

    nonisolated static func encode(_ snapshot: Snapshot) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(snapshot)
    }

    nonisolated static func decode(_ data: Data) -> Snapshot? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let snapshot = try? decoder.decode(Snapshot.self, from: data) {
            return snapshot
        }
        // A bare array, in case a TV list was ever written without the wrapper.
        if let devices = try? decoder.decode([TVDevice].self, from: data) {
            return Snapshot(devices: devices)
        }
        return nil
    }
}

// MARK: - Backends

final class MemoryDeviceStoreBackend: DeviceStoreBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?

    init(data: Data? = nil) {
        self.data = data
    }

    func load() -> Data? {
        lock.withLock { data }
    }

    func save(_ data: Data) {
        lock.withLock { self.data = data }
    }
}

struct UserDefaultsDeviceStoreBackend: DeviceStoreBackend, @unchecked Sendable {
    let defaults: UserDefaults
    let key: String

    func load() -> Data? {
        defaults.data(forKey: key)
    }

    func save(_ data: Data) {
        defaults.set(data, forKey: key)
    }
}

struct FileDeviceStoreBackend: DeviceStoreBackend {
    let url: URL

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appending(path: "Clicker", directoryHint: .isDirectory)
            .appending(path: "saved-tvs.json", directoryHint: .notDirectory)
    }

    func load() -> Data? {
        try? Data(contentsOf: url)
    }

    func save(_ data: Data) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
