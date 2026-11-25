import Foundation
import Network
import Synchronization

// MARK: - Probing

enum ProbeResult: Sendable, Equatable {
    /// The port accepted a TCP connection.
    case open
    /// The host answered with a reset: it is alive, the port is closed.
    case refused
    /// Nothing came back before the timeout: no host, or a firewall.
    case silent

    var hostIsAlive: Bool { self != .silent }
}

/// The two network operations the sweep needs, so tests can fake them.
protocol NetworkProber: Sendable {
    func probe(host: String, port: Int, timeout: Duration) async -> ProbeResult
    func fetch(_ url: URL, timeout: Duration) async -> Data?
}

/// TCP connects through `NWConnection` and plain HTTP GETs through an
/// ephemeral `URLSession`. Unicast only, so no multicast entitlement is needed.
struct LiveNetworkProber: NetworkProber {
    private static let queue = DispatchQueue(
        label: "dev.yoinklabs.clicker.subnet-scan",
        qos: .userInitiated,
        attributes: .concurrent
    )

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 3
        configuration.waitsForConnectivity = false
        configuration.allowsCellularAccess = false
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    func probe(host: String, port: Int, timeout: Duration) async -> ProbeResult {
        guard (1...65_535).contains(port), let endpointPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            return .silent
        }
        let parameters = NWParameters.tcp
        parameters.prohibitedInterfaceTypes = [.cellular]
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
            tcp.connectionTimeout = 2
        }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: endpointPort, using: parameters)
        let gate = ResumeGate()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ProbeResult, Never>) in
                let finish: @Sendable (ProbeResult) -> Void = { result in
                    guard gate.claim() else { return }
                    connection.stateUpdateHandler = nil
                    connection.cancel()
                    continuation.resume(returning: result)
                }
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        finish(.open)
                    case .waiting(let error):
                        if Self.isRefused(error) { finish(.refused) }
                    case .failed(let error):
                        finish(Self.isRefused(error) ? .refused : .silent)
                    case .cancelled:
                        finish(.silent)
                    default:
                        break
                    }
                }
                connection.start(queue: Self.queue)
                Self.queue.asyncAfter(deadline: .now() + timeout.seconds) {
                    finish(.silent)
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    func fetch(_ url: URL, timeout: Duration) async -> Data? {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout.seconds
        guard let (data, response) = try? await Self.session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return data
    }

    private static func isRefused(_ error: NWError) -> Bool {
        if case .posix(let code) = error {
            return code == .ECONNREFUSED || code == .ECONNRESET
        }
        return false
    }
}

/// Makes sure a continuation resumes exactly once when several callbacks race.
final class ResumeGate: Sendable {
    private let done = Mutex(false)

    func claim() -> Bool {
        done.withLock { done in
            guard !done else { return false }
            done = true
            return true
        }
    }
}

/// Caps how many sockets the sweep has open at once.
actor ProbeLimiter {
    private var available: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) {
        available = max(1, limit)
    }

    func acquire() async {
        if available > 0 {
            available -= 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty {
            available += 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}

extension Duration {
    var seconds: TimeInterval {
        let parts = components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}

// MARK: - Scanner

/// One TV the sweep found and identified.
struct ScanHit: Sendable, Equatable {
    var host: String
    var brand: TVBrand
    var name: String
    var model: String?
    var port: Int

    func makeDevice(id: UUID = UUID(), seen: Date = .now) -> TVDevice {
        TVDevice(
            id: id,
            name: name,
            brand: brand,
            host: host,
            port: port,
            model: model,
            discovery: .scan,
            lastSeen: seen
        )
    }
}

/// Sweeps the local /24 with short TCP connects to the ports TVs listen on,
/// then asks the TV for its name where the protocol allows it.
///
/// Phase one knocks on two ports per host; any answer (open or reset) means
/// something is there. Only live hosts get the rest of the ports, which keeps
/// a full /24 to a few seconds.
struct SubnetScanner: Sendable {
    static let livenessPorts = [8060, 8001]
    static let followUpPorts = [8002, 3000, 3001, 5555, 6466, 7345]

    var prober: any NetworkProber = LiveNetworkProber()
    var maxConcurrentProbes = 48
    var maxConcurrentHosts = 32
    var probeTimeout: Duration = .milliseconds(500)
    var fetchTimeout: Duration = .milliseconds(1_500)

    /// Results arrive as each host is identified. Cancelling the consuming
    /// task (or dropping the stream) stops the sweep.
    func scan(hosts: [String]) -> AsyncStream<ScanHit> {
        AsyncStream { continuation in
            let task = Task {
                await run(hosts: hosts) { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func run(hosts: [String], report: @escaping @Sendable (ScanHit) -> Void) async {
        let limiter = ProbeLimiter(limit: maxConcurrentProbes)
        await withTaskGroup(of: Void.self) { group in
            var inFlight = 0
            for host in hosts {
                if Task.isCancelled { break }
                if inFlight >= maxConcurrentHosts {
                    await group.next()
                    inFlight -= 1
                }
                group.addTask {
                    if let hit = await examine(host, limiter: limiter) {
                        report(hit)
                    }
                }
                inFlight += 1
            }
        }
    }

    func examine(_ host: String, limiter: ProbeLimiter) async -> ScanHit? {
        let first = await probe(host, ports: Self.livenessPorts, limiter: limiter)
        guard first.values.contains(where: \.hostIsAlive), !Task.isCancelled else { return nil }
        let second = await probe(host, ports: Self.followUpPorts, limiter: limiter)
        guard !Task.isCancelled else { return nil }
        let open = Set(first.merging(second) { left, _ in left }.filter { $0.value == .open }.keys)
        return await identify(host: host, openPorts: open)
    }

    func identify(host: String, openPorts: Set<Int>) async -> ScanHit? {
        guard let (brand, port) = Self.classify(openPorts: openPorts) else { return nil }
        var hit = ScanHit(host: host, brand: brand, name: Self.placeholderName(for: brand, host: host), model: nil, port: port)

        switch brand {
        case .roku:
            if let url = URL(string: "http://\(host):8060/query/device-info"),
               let data = await prober.fetch(url, timeout: fetchTimeout),
               let info = Self.parseRokuDeviceInfo(data) {
                hit.name = info.name ?? hit.name
                hit.model = info.model
            }
        case .samsung:
            if openPorts.contains(8001),
               let url = URL(string: "http://\(host):8001/api/v2/"),
               let data = await prober.fetch(url, timeout: fetchTimeout),
               let info = Self.parseSamsungInfo(data) {
                hit.name = info.name ?? hit.name
                hit.model = info.model
            }
        case .lg:
            // 3000 alone is also every web developer's dev server; LG's SSAP
            // socket answers a plain GET with "Hello world".
            if !openPorts.contains(3001) {
                guard let url = URL(string: "http://\(host):3000/"),
                      let data = await prober.fetch(url, timeout: fetchTimeout),
                      Self.isLGHello(data) else {
                    return nil
                }
            }
        default:
            break
        }
        return hit
    }

    private func probe(_ host: String, ports: [Int], limiter: ProbeLimiter) async -> [Int: ProbeResult] {
        let prober = self.prober
        let timeout = probeTimeout
        return await withTaskGroup(of: (Int, ProbeResult).self) { group in
            for port in ports {
                group.addTask {
                    await limiter.acquire()
                    let result: ProbeResult = Task.isCancelled
                        ? .silent
                        : await prober.probe(host: host, port: port, timeout: timeout)
                    await limiter.release()
                    return (port, result)
                }
            }
            var results: [Int: ProbeResult] = [:]
            for await (port, result) in group {
                results[port] = result
            }
            return results
        }
    }

    // MARK: Pure identification

    /// Which brand a set of open ports points to, and the port to control it
    /// on. Ordered from the most to the least distinctive port.
    static func classify(openPorts: Set<Int>) -> (brand: TVBrand, port: Int)? {
        if openPorts.contains(8060) { return (.roku, 8060) }
        if openPorts.contains(8001) { return (.samsung, 8001) }
        if openPorts.contains(8002) { return (.samsung, 8002) }
        if openPorts.contains(6466) { return (.androidTV, 6466) }
        if openPorts.contains(3001) || openPorts.contains(3000) { return (.lg, 3000) }
        if openPorts.contains(5555) { return (.fireTV, 5555) }
        if openPorts.contains(7345) { return (.vizio, 7345) }
        return nil
    }

    static func placeholderName(for brand: TVBrand, host: String) -> String {
        switch brand {
        case .lg: "LG webOS TV"
        default: "\(brand.displayName) at \(host)"
        }
    }

    struct DeviceInfo: Equatable, Sendable {
        var name: String?
        var model: String?
        var isTV: Bool?
    }

    /// Roku ECP `/query/device-info`. The person's own name wins over the
    /// factory one.
    static func parseRokuDeviceInfo(_ data: Data) -> DeviceInfo? {
        let fields = FlatXMLReader.fields(in: data)
        guard !fields.isEmpty else { return nil }
        func value(_ key: String) -> String? {
            guard let raw = fields[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return nil
            }
            return raw
        }
        let name = value("user-device-name") ?? value("friendly-device-name") ?? value("default-device-name")
        let model = value("friendly-model-name") ?? value("model-name")
        let isTV = value("is-tv").map { $0.lowercased() == "true" }
        guard name != nil || model != nil else { return nil }
        return DeviceInfo(name: name, model: model, isTV: isTV)
    }

    /// Samsung Tizen `http://<ip>:8001/api/v2/`.
    static func parseSamsungInfo(_ data: Data) -> DeviceInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let device = root["device"] as? [String: Any] ?? [:]
        func string(_ value: Any?) -> String? {
            guard let raw = value as? String else { return nil }
            let decoded = decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            return decoded.isEmpty ? nil : decoded
        }
        var name = string(device["name"]) ?? string(root["name"])
        if let current = name, current.hasPrefix("[TV] ") {
            name = String(current.dropFirst(5))
        }
        let model = string(device["modelName"]) ?? string(root["model"])
        let isTV = string(device["type"]).map { $0.localizedCaseInsensitiveContains("TV") }
        guard name != nil || model != nil else { return nil }
        return DeviceInfo(name: name, model: model, isTV: isTV)
    }

    static func isLGHello(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "hello world"
    }

    static func decodeHTMLEntities(_ string: String) -> String {
        guard string.contains("&") else { return string }
        return string
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#34;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

/// Reads `<a>1</a><b>2</b>` style XML (Roku device-info) into a dictionary of
/// leaf element names to text.
private final class FlatXMLReader: NSObject, XMLParserDelegate {
    private var fields: [String: String] = [:]
    private var text = ""

    static func fields(in data: Data) -> [String: String] {
        let reader = FlatXMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse() else { return [:] }
        return reader.fields
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if fields[elementName] == nil {
            fields[elementName] = text
        }
        text = ""
    }
}

// MARK: - Discovery source

/// Runs one `SubnetScanner` sweep per `start()` and reports TVs as they are
/// identified. Ids stay stable per host for the life of the app.
@MainActor
final class SubnetDiscoveryService: DeviceDiscovery {
    private(set) var isScanning = false
    var onUpdate: (([TVDevice]) -> Void)?

    private let scanner: SubnetScanner
    private let hostProvider: @Sendable () -> [String]
    private var task: Task<Void, Never>?
    private var devicesByHost: [String: TVDevice] = [:]

    init(
        scanner: SubnetScanner = SubnetScanner(),
        hosts: @escaping @Sendable () -> [String] = { LocalNetwork.currentHosts() }
    ) {
        self.scanner = scanner
        hostProvider = hosts
    }

    func start() {
        guard !isScanning else { return }
        isScanning = true
        let scanner = scanner
        let hostProvider = hostProvider
        task = Task { [weak self] in
            let hosts = await Task.detached(priority: .userInitiated) { hostProvider() }.value
            for await hit in scanner.scan(hosts: hosts) {
                guard let self, !Task.isCancelled else { break }
                self.ingest(hit)
            }
            if !Task.isCancelled {
                self?.isScanning = false
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isScanning = false
    }

    private func ingest(_ hit: ScanHit) {
        let key = DeviceMerge.normalizedHost(hit.host)
        let id = devicesByHost[key]?.id ?? UUID()
        devicesByHost[key] = hit.makeDevice(id: id)
        let devices = devicesByHost.values.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        onUpdate?(devices)
    }
}
