import Foundation
import Observation

@MainActor
@Observable
final class AppModel {
    private(set) var discovered: [TVDevice] = []
    private(set) var isScanning = false
    private(set) var remote: RemoteViewModel?

    var selectedDeviceID: TVDevice.ID?
    var navigationPath: [TVDevice] = []
    var isShowingSettings = false
    var onboardingStep = 0

    let settings: SettingsStore
    let purchases: any PurchasesService
    /// The saved TVs. Persistent in the app, in memory for tests and UI tests.
    let deviceStore: DeviceStore

    private let discovery: any DeviceDiscovery
    private let controllerFactory: any TVControllerFactory
    private let haptics: any HapticsService
    private let isUITesting: Bool
    private var scanTask: Task<Void, Never>?
    private var didRestoreLastTV = false

    /// How long a scan runs. Covers the subnet sweep (about 8 s on a full /24)
    /// with room for Bonjour names to resolve.
    static let scanDuration: Duration = .seconds(10)

    private var merged: DeviceMerge.Result {
        DeviceMerge.merge(saved: deviceStore.devices, discovered: discovered)
    }

    /// The demo TV first, so the app has something to show on a first launch
    /// with no hardware around; then saved TVs (favorites first) with their
    /// custom names; then everything else found on the network.
    var devices: [TVDevice] {
        [.demo] + merged.devices
    }

    /// Saved TVs as they appear in `devices` (custom names applied, newest
    /// host), favorites first.
    var savedDevices: [TVDevice] {
        merged.devices.filter { deviceStore.device(id: $0.id) != nil }
    }

    func isSaved(_ device: TVDevice) -> Bool {
        !device.isDemo && deviceStore.device(id: device.id) != nil
    }

    var selectedDevice: TVDevice? {
        guard let selectedDeviceID else { return nil }
        return devices.first { $0.id == selectedDeviceID }
    }

    var otherDevices: [TVDevice] {
        merged.devices
    }

    init(
        settings: SettingsStore = SettingsStore(),
        discovery: any DeviceDiscovery = CompositeDiscovery.live(),
        controllerFactory: any TVControllerFactory = DefaultTVControllerFactory(),
        deviceStore: DeviceStore = .inMemory(),
        haptics: any HapticsService = SystemHaptics(),
        purchases: any PurchasesService = StoreKitPurchasesService(),
        isUITesting: Bool = false
    ) {
        self.settings = settings
        self.discovery = discovery
        self.controllerFactory = controllerFactory
        self.haptics = haptics
        self.purchases = purchases
        self.isUITesting = isUITesting
        self.deviceStore = deviceStore
        haptics.isEnabled = settings.hapticsEnabled
        discovery.onUpdate = { [weak self] devices in
            self?.receiveDiscovered(devices)
        }
    }

    // MARK: - Devices

    func select(_ device: TVDevice) {
        if selectedDeviceID != device.id || remote == nil {
            selectedDeviceID = device.id
            remote = RemoteViewModel(
                device: device,
                controller: controllerFactory.makeController(for: device),
                haptics: haptics,
                onConnected: { [weak self] device in
                    self?.didConnect(device)
                }
            )
        }
        Task { await remote?.connectIfNeeded() }
    }

    func open(_ device: TVDevice, push: Bool) {
        select(device)
        guard push else { return }
        if navigationPath.last?.id != device.id {
            navigationPath.append(device)
        }
    }

    func clearSelection() {
        selectedDeviceID = nil
        remote = nil
    }

    func addManualDevice(host: String, port: Int?, brand: TVBrand) -> TVDevice? {
        guard let address = ManualAddress.parse(host, defaultPort: port ?? brand.defaultPort) else {
            return nil
        }
        let device = TVDevice(
            id: UUID(),
            name: "\(brand.displayName) at \(address.host)",
            brand: brand,
            host: address.host,
            port: address.port,
            model: nil,
            discovery: .manual,
            lastSeen: .now
        )
        guard let saved = deviceStore.upsert(device) else { return nil }
        let shown = devices.first { $0.id == saved.id } ?? saved
        select(shown)
        return shown
    }

    /// Gives a TV a name of its own. Renaming a TV that isn't saved yet saves
    /// it. An empty name goes back to the TV's own name.
    func rename(_ device: TVDevice, to name: String) {
        guard let saved = save(device) else { return }
        deviceStore.rename(id: saved.id, to: name)
    }

    /// Removes a saved TV and any pairing Clicker holds for it. If it is still
    /// on the network it stays in the list as an unsaved TV.
    func forget(_ device: TVDevice) {
        guard !device.isDemo else { return }
        controllerFactory.makeController(for: device).forgetPairing()
        deviceStore.forget(id: device.id)
        navigationPath.removeAll { $0.id == device.id }
        if selectedDeviceID == device.id {
            clearSelection()
        }
    }

    /// Favorites sort to the top. Favoriting a TV that isn't saved saves it.
    func toggleFavorite(_ device: TVDevice) {
        guard let saved = save(device) else { return }
        deviceStore.setFavorite(id: saved.id, !saved.isFavorite)
    }

    /// Reopens the last TV that connected, once per launch, if the setting
    /// allows. Never under UI testing.
    func restoreLastConnectedTV() {
        guard !didRestoreLastTV, !isUITesting else { return }
        didRestoreLastTV = true
        guard settings.autoConnectLastTV,
              selectedDeviceID == nil,
              let id = deviceStore.lastConnectedID,
              let device = devices.first(where: { $0.id == id }) else {
            return
        }
        select(device)
    }

    /// App start: reopen the last TV and look for the rest.
    func launch() {
        restoreLastConnectedTV()
        if settings.hasCompletedOnboarding && !isUITesting {
            scan()
        }
    }

    private func save(_ device: TVDevice) -> TVDevice? {
        guard !device.isDemo else { return nil }
        if let saved = deviceStore.device(id: device.id) {
            return saved
        }
        return deviceStore.upsert(device)
    }

    private func didConnect(_ device: TVDevice) {
        guard !device.isDemo, let saved = deviceStore.upsert(device) else { return }
        deviceStore.recordConnection(id: saved.id)
    }

    private func receiveDiscovered(_ devices: [TVDevice]) {
        discovered = devices.filter { !$0.isDemo }
        for update in merged.savedUpdates {
            deviceStore.refresh(update)
        }
    }

    // MARK: - Discovery

    func scan(duration: Duration = AppModel.scanDuration) {
        guard !isScanning else { return }
        isScanning = true
        discovery.start()

        scanTask?.cancel()
        scanTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.discovery.stop()
            self?.isScanning = false
        }
    }

    func stopScan() {
        scanTask?.cancel()
        discovery.stop()
        isScanning = false
    }

    // MARK: - Onboarding

    func advanceOnboarding() {
        onboardingStep = min(onboardingStep + 1, OnboardingView.stepCount - 1)
    }

    func completeOnboarding() {
        settings.hasCompletedOnboarding = true
        onboardingStep = 0
        if !isUITesting {
            scan()
        }
    }

    func replayOnboarding() {
        onboardingStep = 0
        settings.hasCompletedOnboarding = false
    }

    // MARK: - Settings

    func setHaptics(_ enabled: Bool) {
        settings.hapticsEnabled = enabled
        haptics.isEnabled = enabled
        if enabled {
            haptics.selection()
        }
    }

    // MARK: - Factory

    static func live() -> AppModel {
        let arguments = ProcessInfo.processInfo.arguments
        let isUITesting = arguments.contains("--ui-testing")
            || arguments.contains("--ui-testing-onboarding")
        let skipsOnboarding = arguments.contains("--ui-testing")

        if isUITesting {
            // Remote preferences live in standard defaults via @AppStorage.
            for key in ["remote.mode", "keyboard.live"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }

        let defaults: UserDefaults
        if isUITesting, let suite = UserDefaults(suiteName: "clicker.ui-testing") {
            suite.removePersistentDomain(forName: "clicker.ui-testing")
            defaults = suite
        } else {
            defaults = .standard
        }

        let settings = SettingsStore(
            defaults: defaults,
            forceOnboardingComplete: skipsOnboarding
        )
        let haptics: any HapticsService = isUITesting ? NoHaptics() : SystemHaptics()

        let usesMockADB = arguments.contains("--mock-adb")
        // UI tests and the mock ADB proof run must not read or write the
        // person's saved TVs.
        let deviceStore: DeviceStore = isUITesting || usesMockADB ? .inMemory() : .persistent()

        let model = AppModel(
            settings: settings,
            deviceStore: deviceStore,
            haptics: haptics,
            isUITesting: isUITesting
        )

        // A local mock ADB server on the Mac, for end-to-end protocol proof.
        if usesMockADB {
            if let device = model.addManualDevice(host: "127.0.0.1", port: 5555, brand: .fireTV) {
                model.navigationPath = [device]
            }
        } else {
            model.launch()
        }

        // A local mock Roku ECP server (Tools/MockECP).
        if arguments.contains("--mock-ecp") {
            if let device = model.addManualDevice(host: "127.0.0.1", port: 8060, brand: .roku) {
                model.navigationPath = [device]
            }
        }

        return model
    }
}
