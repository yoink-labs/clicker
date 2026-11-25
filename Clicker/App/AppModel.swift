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

    private let discovery: any DeviceDiscovery
    private let controllerFactory: any TVControllerFactory
    private let haptics: any HapticsService
    private let isUITesting: Bool
    private var scanTask: Task<Void, Never>?

    /// The demo TV is always available so the app has something to show on a
    /// first launch with no hardware around. It is labelled Demo everywhere.
    var devices: [TVDevice] {
        [.demo] + discovered
    }

    var selectedDevice: TVDevice? {
        guard let selectedDeviceID else { return nil }
        return devices.first { $0.id == selectedDeviceID }
    }

    var otherDevices: [TVDevice] {
        discovered.filter { !$0.isDemo }
    }

    init(
        settings: SettingsStore = SettingsStore(),
        discovery: any DeviceDiscovery = BonjourDiscoveryService(),
        controllerFactory: any TVControllerFactory = DefaultTVControllerFactory(),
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
        haptics.isEnabled = settings.hapticsEnabled
        discovery.onUpdate = { [weak self] devices in
            self?.discovered = devices
        }
    }

    // MARK: - Devices

    func select(_ device: TVDevice) {
        if selectedDeviceID != device.id || remote == nil {
            selectedDeviceID = device.id
            remote = RemoteViewModel(
                device: device,
                controller: controllerFactory.makeController(for: device),
                haptics: haptics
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
        discovered.removeAll { $0.host == device.host && $0.brand == device.brand }
        discovered.append(device)
        select(device)
        return device
    }

    // MARK: - Discovery

    func scan(duration: Duration = .seconds(6)) {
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

        let model = AppModel(settings: settings, haptics: haptics, isUITesting: isUITesting)

        // A local mock ADB server on the Mac, for end-to-end protocol proof.
        if arguments.contains("--mock-adb") {
            if let device = model.addManualDevice(host: "127.0.0.1", port: 5555, brand: .fireTV) {
                model.navigationPath = [device]
            }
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
