import Foundation
import Testing
@testable import Clicker

// MARK: - Fakes

@MainActor
final class FakeDiscovery: DeviceDiscovery {
    var onUpdate: (([TVDevice]) -> Void)?
    private(set) var isScanning = false
    private(set) var startCount = 0

    func start() {
        isScanning = true
        startCount += 1
    }

    func stop() {
        isScanning = false
    }

    func emit(_ devices: [TVDevice]) {
        onUpdate?(devices)
    }
}

struct FakeProber: NetworkProber {
    /// Ports that accept a connection.
    var open: [String: Set<Int>] = [:]
    /// Hosts that answer closed ports with a reset.
    var alive: Set<String> = []
    var pages: [String: String] = [:]

    func probe(host: String, port: Int, timeout: Duration) async -> ProbeResult {
        if open[host]?.contains(port) == true { return .open }
        return alive.contains(host) ? .refused : .silent
    }

    func fetch(_ url: URL, timeout: Duration) async -> Data? {
        pages[url.absoluteString].map { Data($0.utf8) }
    }
}

let rokuDeviceInfo = """
<?xml version="1.0" encoding="UTF-8" ?>
<device-info>
  <udn>28001240-0000-1000-8000-d8313402b11e</udn>
  <vendor-name>TCL</vendor-name>
  <model-name>7105X</model-name>
  <friendly-model-name>TCL Roku TV</friendly-model-name>
  <user-device-name>Tom &amp; Jerry&apos;s TV</user-device-name>
  <friendly-device-name>55" TCL Roku TV</friendly-device-name>
  <is-tv>true</is-tv>
</device-info>
"""

let samsungAPIInfo = """
{"device":{"FrameTVSupport":"false","name":"[TV] Samsung Q80 Series (55)","modelName":"QN55Q80TAFXZA","type":"Samsung SmartTV","TokenAuthSupport":"true"},"name":"[TV] Samsung Q80 Series (55)","type":"Samsung SmartTV","version":"2.0.25"}
"""

// MARK: - Local network

struct LocalNetworkTests {
    @Test func listsEveryHostInASlash24ExceptOurOwn() {
        let hosts = LocalNetwork.hosts(ip: "192.168.1.24", netmask: "255.255.255.0")
        #expect(hosts.count == 253)
        #expect(hosts.first == "192.168.1.1")
        #expect(hosts.last == "192.168.1.254")
        #expect(!hosts.contains("192.168.1.24"))
        #expect(!hosts.contains("192.168.1.0"))
        #expect(!hosts.contains("192.168.1.255"))
    }

    @Test func capsAWideNetworkAtTheSlash24AroundUs() {
        let hosts = LocalNetwork.hosts(ip: "10.0.37.9", netmask: "255.255.0.0")
        #expect(hosts.count == 253)
        #expect(hosts.allSatisfy { $0.hasPrefix("10.0.37.") })
    }

    @Test func respectsANarrowerMask() {
        let hosts = LocalNetwork.hosts(ip: "192.168.1.200", netmask: "255.255.255.128")
        #expect(hosts.count == 125)
        #expect(hosts.first == "192.168.1.129")
        #expect(hosts.last == "192.168.1.254")
    }

    @Test func rejectsJunk() {
        #expect(LocalNetwork.hosts(ip: "192.168.1", netmask: "255.255.255.0").isEmpty)
        #expect(LocalNetwork.parseIPv4("256.1.1.1") == nil)
        #expect(LocalNetwork.parseIPv4("1.2.3.+4") == nil)
        #expect(LocalNetwork.parseIPv4("192.168.0.1") == 0xC0A8_0001)
        #expect(LocalNetwork.format(0xC0A8_0001) == "192.168.0.1")
    }

    @Test func picksWiFiOverCellularAndVPN() throws {
        func interface(_ name: String, _ ip: String) throws -> LocalNetwork.Interface {
            LocalNetwork.Interface(
                name: name,
                address: try #require(LocalNetwork.parseIPv4(ip)),
                netmask: try #require(LocalNetwork.parseIPv4("255.255.255.0"))
            )
        }
        let cellular = try interface("pdp_ip0", "10.44.1.2")
        let vpn = try interface("utun3", "10.8.0.2")
        let wifi = try interface("en0", "192.168.1.5")
        let hotspot = try interface("en2", "172.20.10.3")
        let publicIP = try interface("en0", "8.8.4.4")

        #expect(LocalNetwork.pickInterface(from: [cellular, vpn, wifi]) == wifi)
        #expect(LocalNetwork.pickInterface(from: [cellular, vpn, hotspot]) == hotspot)
        #expect(LocalNetwork.pickInterface(from: [cellular, vpn]) == nil)
        #expect(LocalNetwork.pickInterface(from: [publicIP]) == nil)
    }
}

// MARK: - Identification

struct ScanParsingTests {
    @Test func readsRokuDeviceInfo() throws {
        let info = try #require(SubnetScanner.parseRokuDeviceInfo(Data(rokuDeviceInfo.utf8)))
        #expect(info.name == "Tom & Jerry's TV")
        #expect(info.model == "TCL Roku TV")
        #expect(info.isTV == true)
    }

    @Test func rokuFallsBackToTheFactoryName() throws {
        let xml = "<device-info><friendly-device-name>Roku Ultra</friendly-device-name><model-name>4800X</model-name><is-tv>false</is-tv></device-info>"
        let info = try #require(SubnetScanner.parseRokuDeviceInfo(Data(xml.utf8)))
        #expect(info.name == "Roku Ultra")
        #expect(info.model == "4800X")
        #expect(info.isTV == false)
    }

    @Test func readsSamsungAPIInfo() throws {
        let info = try #require(SubnetScanner.parseSamsungInfo(Data(samsungAPIInfo.utf8)))
        #expect(info.name == "Samsung Q80 Series (55)")
        #expect(info.model == "QN55Q80TAFXZA")
        #expect(info.isTV == true)
    }

    @Test func samsungNamesAreUnescaped() throws {
        let json = #"{"device":{"name":"[TV] Mom&#39;s &quot;Frame&quot;","modelName":"QN43LS03"}}"#
        let info = try #require(SubnetScanner.parseSamsungInfo(Data(json.utf8)))
        #expect(info.name == "Mom's \"Frame\"")
    }

    @Test func junkIsNotATV() {
        #expect(SubnetScanner.parseRokuDeviceInfo(Data("<html>nope".utf8)) == nil)
        #expect(SubnetScanner.parseSamsungInfo(Data("not json".utf8)) == nil)
        #expect(SubnetScanner.parseSamsungInfo(Data("{}".utf8)) == nil)
    }

    @Test func portsPickTheBrand() {
        #expect(SubnetScanner.classify(openPorts: [8060])?.brand == .roku)
        #expect(SubnetScanner.classify(openPorts: [8002])?.port == 8002)
        #expect(SubnetScanner.classify(openPorts: [5555, 6466])?.brand == .androidTV)
        #expect(SubnetScanner.classify(openPorts: [5555])?.brand == .fireTV)
        #expect(SubnetScanner.classify(openPorts: [3000, 3001])?.brand == .lg)
        #expect(SubnetScanner.classify(openPorts: [7345])?.brand == .vizio)
        #expect(SubnetScanner.classify(openPorts: [22, 80]) == nil)
    }

    @Test func bonjourSkipsAppleDevicesAndSpeakers() {
        #expect(BonjourDiscoveryService.identify(type: "_airplay._tcp", instance: "Living Room", brand: nil, txt: ["model": "AppleTV14,1"]) == nil)
        #expect(BonjourDiscoveryService.identify(type: "_airplay._tcp", instance: "Kitchen", brand: nil, txt: ["manufacturer": "Sonos", "model": "One"]) == nil)
        #expect(BonjourDiscoveryService.identify(type: "_googlecast._tcp", instance: "Google-Home-Mini-abc", brand: .androidTV, txt: ["md": "Google Home Mini", "fn": "Kitchen", "ca": "2052"]) == nil)
        #expect(BonjourDiscoveryService.identify(type: "_googlecast._tcp", instance: "x", brand: .androidTV, txt: ["md": "Speaker Group", "ca": "4101"]) == nil)
    }

    @Test func bonjourNamesTVsFromTheirTXTRecords() {
        let lg = BonjourDiscoveryService.identify(
            type: "_airplay._tcp",
            instance: "[LG] webOS TV OLED55C1",
            brand: nil,
            txt: ["manufacturer": "LG Electronics", "model": "OLED55C1PUB"]
        )
        #expect(lg == .init(name: "[LG] webOS TV OLED55C1", brand: .lg, model: "OLED55C1PUB"))

        let samsung = BonjourDiscoveryService.identify(
            type: "_airplay._tcp",
            instance: "[TV] Samsung Q80 Series (55)",
            brand: nil,
            txt: ["Manufacturer": "Samsung", "Model": "QN55Q80TAFXZA"]
        )
        #expect(samsung?.brand == .samsung)
        #expect(samsung?.name == "Samsung Q80 Series (55)")

        let cast = BonjourDiscoveryService.identify(
            type: "_googlecast._tcp",
            instance: "Chromecast-HD-1a2b3c",
            brand: .androidTV,
            txt: ["md": "Chromecast HD", "fn": "Bedroom TV", "ca": "465413"]
        )
        #expect(cast == .init(name: "Bedroom TV", brand: .androidTV, model: "Chromecast HD"))

        let fire = BonjourDiscoveryService.identify(
            type: "_amzn-wplay._tcp",
            instance: "amzn.dmgr:4F2A9C",
            brand: .fireTV,
            txt: ["n": "Den Fire TV"]
        )
        #expect(fire?.name == "Den Fire TV")
        #expect(BonjourDiscoveryService.identify(type: "_amzn-wplay._tcp", instance: "amzn.dmgr:4F2A9C", brand: .fireTV, txt: [:])?.name == "Fire TV")

        let google = BonjourDiscoveryService.identify(type: "_androidtvremote2._tcp", instance: "Living Room TV", brand: .androidTV, txt: [:])
        #expect(google == .init(name: "Living Room TV", brand: .androidTV, model: nil))
    }
}

// MARK: - Scanner

struct SubnetScannerTests {
    @Test func findsAndNamesEachKindOfTV() async {
        var prober = FakeProber()
        prober.open = [
            "10.0.0.2": [8060],
            "10.0.0.3": [8001, 8002],
            "10.0.0.5": [5555],
            "10.0.0.6": [3000],
            "10.0.0.7": [3000],
            "10.0.0.8": [6466, 5555],
            "10.0.0.9": [8060]
        ]
        prober.alive = ["10.0.0.4", "10.0.0.5", "10.0.0.6", "10.0.0.7", "10.0.0.8"]
        prober.pages = [
            "http://10.0.0.2:8060/query/device-info": rokuDeviceInfo,
            "http://10.0.0.3:8001/api/v2/": samsungAPIInfo,
            "http://10.0.0.6:3000/": "<!doctype html><title>Vite</title>",
            "http://10.0.0.7:3000/": "Hello world"
        ]
        let scanner = SubnetScanner(prober: prober, probeTimeout: .milliseconds(10))
        let hosts = (1...12).map { "10.0.0.\($0)" }

        var hits: [ScanHit] = []
        for await hit in scanner.scan(hosts: hosts) {
            hits.append(hit)
        }
        hits.sort { LocalNetwork.parseIPv4($0.host)! < LocalNetwork.parseIPv4($1.host)! }

        #expect(hits == [
            ScanHit(host: "10.0.0.2", brand: .roku, name: "Tom & Jerry's TV", model: "TCL Roku TV", port: 8060),
            ScanHit(host: "10.0.0.3", brand: .samsung, name: "Samsung Q80 Series (55)", model: "QN55Q80TAFXZA", port: 8001),
            ScanHit(host: "10.0.0.5", brand: .fireTV, name: "Fire TV at 10.0.0.5", model: nil, port: 5555),
            ScanHit(host: "10.0.0.7", brand: .lg, name: "LG webOS TV", model: nil, port: 3000),
            ScanHit(host: "10.0.0.8", brand: .androidTV, name: "Google TV at 10.0.0.8", model: nil, port: 6466),
            // device-info refused (Roku "limited" mode): still a Roku.
            ScanHit(host: "10.0.0.9", brand: .roku, name: "Roku at 10.0.0.9", model: nil, port: 8060)
        ])
    }

    @Test func aHostSilentOnTheKnockPortsIsSkipped() async {
        // Documents the trade-off: a host that drops (rather than resets) the
        // two knock ports never gets its other ports probed.
        var prober = FakeProber()
        prober.open = ["10.0.0.5": [5555]]
        let scanner = SubnetScanner(prober: prober, probeTimeout: .milliseconds(10))
        var hits: [ScanHit] = []
        for await hit in scanner.scan(hosts: ["10.0.0.5"]) {
            hits.append(hit)
        }
        #expect(hits.isEmpty)
    }

    @Test func stopsWhenCancelled() async {
        struct SlowProber: NetworkProber {
            func probe(host: String, port: Int, timeout: Duration) async -> ProbeResult {
                try? await Task.sleep(for: .seconds(5))
                return .open
            }
            func fetch(_ url: URL, timeout: Duration) async -> Data? { nil }
        }
        let scanner = SubnetScanner(prober: SlowProber())
        let task = Task {
            var count = 0
            for await _ in scanner.scan(hosts: (1...254).map { "10.0.0.\($0)" }) {
                count += 1
            }
            return count
        }
        try? await Task.sleep(for: .milliseconds(50))
        let start = ContinuousClock.now
        task.cancel()
        let count = await task.value
        #expect(count == 0)
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @MainActor
    @Test func theDiscoveryServiceReportsAsItGoesAndStops() async {
        var prober = FakeProber()
        prober.open = ["10.0.0.2": [8060]]
        let service = SubnetDiscoveryService(
            scanner: SubnetScanner(prober: prober, probeTimeout: .milliseconds(10)),
            hosts: { ["10.0.0.1", "10.0.0.2"] }
        )
        var updates: [[TVDevice]] = []
        service.onUpdate = { updates.append($0) }

        service.start()
        #expect(service.isScanning)
        for _ in 0..<100 where service.isScanning {
            try? await Task.sleep(for: .milliseconds(20))
        }

        #expect(!service.isScanning)
        #expect(updates.last?.map(\.host) == ["10.0.0.2"])
        #expect(updates.last?.first?.discovery == .scan)
        #expect(updates.last?.first?.discovery.displayName == "Found on Wi-Fi")
    }
}

// MARK: - Merge

struct DeviceMergeTests {
    @Test func dedupesByHostAndKeepsTheRichestEntry() {
        let bonjour = makeDevice(name: "Living Room TV", brand: .androidTV, host: "10.0.0.5", port: 6466, discovery: .bonjour)
        let scan = makeDevice(name: "Google TV at 10.0.0.5", brand: .androidTV, host: "10.0.0.5", port: 6466, model: "Chromecast HD", discovery: .scan)
        let other = makeDevice(name: "Roku at 10.0.0.9", host: "10.0.0.9")

        let result = DeviceMerge.dedupe([scan, other, bonjour])

        #expect(result.count == 2)
        #expect(result[0].name == "Living Room TV")
        #expect(result[0].model == "Chromecast HD")
        #expect(result[1].host == "10.0.0.9")
    }

    @Test func hostsCompareWithoutScopeOrCase() {
        #expect(DeviceMerge.normalizedHost("FE80::1%en0") == "fe80::1")
        #expect(DeviceMerge.normalizedHost("[fe80::1]") == "fe80::1")
        #expect(DeviceMerge.normalizedHost("Living-Room.local.") == "living-room.local")
    }

    @Test func aRediscoveredSavedTVKeepsItsIDAndCustomName() {
        var saved = makeDevice(name: "Roku at 192.168.1.30", discovery: .manual, lastSeen: .distantPast)
        saved.customName = "Den"
        let found = makeDevice(name: "Living Room Roku", host: "192.168.1.30", model: "Roku Ultra", lastSeen: Date(timeIntervalSince1970: 5_000))

        let result = DeviceMerge.merge(saved: [saved], discovered: [found])

        #expect(result.devices.count == 1)
        let shown = result.devices[0]
        #expect(shown.id == saved.id)
        #expect(shown.name == "Den")
        #expect(shown.model == "Roku Ultra")
        #expect(shown.lastSeen == found.lastSeen)
        #expect(shown.discovery == .manual)
        // The stored own-name updates underneath the custom name.
        #expect(result.savedUpdates.first?.name == "Living Room Roku")
        #expect(result.savedUpdates.first?.customName == "Den")
    }

    @Test func aSavedTVThatMovedIsFoundByName() {
        let saved = makeDevice(name: "Living Room Roku", host: "192.168.1.30")
        let found = makeDevice(name: "Living Room Roku", host: "192.168.1.41")

        let result = DeviceMerge.merge(saved: [saved], discovered: [found])

        #expect(result.devices.map(\.id) == [saved.id])
        #expect(result.devices[0].host == "192.168.1.41")
        #expect(result.savedUpdates.map(\.host) == ["192.168.1.41"])
    }

    @Test func genericNamesNeverMatchAcrossHostsOrOverwriteARealName() {
        let saved = makeDevice(name: "LG webOS TV", brand: .lg, host: "192.168.1.30", port: 3000)
        let otherLG = makeDevice(name: "LG webOS TV", brand: .lg, host: "192.168.1.31", port: 3000)
        let named = makeDevice(name: "Den Fire TV", brand: .fireTV, host: "192.168.1.40", port: 5555)
        let genericSameHost = makeDevice(name: "Fire TV at 192.168.1.40", brand: .fireTV, host: "192.168.1.40", port: 5555)

        let result = DeviceMerge.merge(saved: [saved, named], discovered: [otherLG, genericSameHost])

        #expect(result.devices.count == 3)
        #expect(result.devices.first { $0.id == named.id }?.name == "Den Fire TV")
        #expect(result.savedUpdates.isEmpty)
    }

    @Test func favoritesComeFirstThenSavedThenTheRestByName() {
        let first = makeDevice(name: "A", host: "10.0.0.1")
        var favorite = makeDevice(name: "B", host: "10.0.0.2")
        favorite.isFavorite = true
        let zed = makeDevice(name: "Zed", host: "10.0.0.8")
        let alpha = makeDevice(name: "Alpha", host: "10.0.0.9")

        let result = DeviceMerge.merge(saved: [first, favorite], discovered: [zed, alpha])

        #expect(result.devices.map(\.name) == ["B", "A", "Alpha", "Zed"])
    }
}

// MARK: - Composite

@MainActor
struct CompositeDiscoveryTests {
    @Test func mergesSourcesByHostWithStableIDs() {
        let bonjour = FakeDiscovery()
        let sweep = FakeDiscovery()
        let composite = CompositeDiscovery(sources: [bonjour, sweep])
        var latest: [TVDevice] = []
        composite.onUpdate = { latest = $0 }

        composite.start()
        #expect(bonjour.startCount == 1 && sweep.startCount == 1)
        #expect(composite.isScanning)

        let pending = makeDevice(name: "Living Room TV", brand: .androidTV, host: "Living Room TV", port: nil, discovery: .bonjour)
        bonjour.emit([pending])
        let firstID = latest.first?.id
        #expect(latest.count == 1)

        // The Bonjour name resolves to an address...
        var resolved = pending
        resolved.host = "10.0.0.5"
        resolved.port = 6466
        bonjour.emit([resolved])
        #expect(latest.first?.id == firstID)

        // ...and the sweep reports the same box under its own id.
        sweep.emit([makeDevice(name: "Google TV at 10.0.0.5", brand: .androidTV, host: "10.0.0.5", port: 6466, model: "Chromecast HD")])
        #expect(latest.count == 1)
        #expect(latest.first?.id == firstID)
        #expect(latest.first?.name == "Living Room TV")
        #expect(latest.first?.model == "Chromecast HD")

        composite.stop()
        #expect(!composite.isScanning)
    }
}
