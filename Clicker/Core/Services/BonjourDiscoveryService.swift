import Foundation
import Network

/// Browses the Bonjour service types a smart TV can advertise. This is the
/// quiet half of discovery: mDNS needs no multicast entitlement, so it works
/// from the first build. The unicast `SubnetScanner` covers TVs that don't
/// advertise (most Rokus), and `CompositeDiscovery` merges the two.
@MainActor
final class BonjourDiscoveryService: DeviceDiscovery {
    struct Service: Sendable {
        let type: String
        /// Nil when the brand comes from the TXT record (AirPlay).
        let brand: TVBrand?
    }

    struct Identity: Equatable, Sendable {
        var name: String
        var brand: TVBrand
        var model: String?
    }

    /// Every type here must also be listed in `NSBonjourServices`.
    static let services: [Service] = [
        Service(type: "_amzn-wplay._tcp", brand: .fireTV),
        Service(type: "_androidtvremote2._tcp", brand: .androidTV),
        Service(type: "_googlecast._tcp", brand: .androidTV),
        Service(type: "_samsungmsf._tcp", brand: .samsung),
        Service(type: "_viziocast._tcp", brand: .vizio),
        // Samsung, LG, Roku, Vizio and Sony TVs with AirPlay 2 name their
        // maker in the TXT record. Apple TVs, Macs and speakers are skipped.
        Service(type: "_airplay._tcp", brand: nil)
    ]

    private(set) var isScanning = false
    var onUpdate: (([TVDevice]) -> Void)?

    private let stream: AsyncStream<DiscoveredService>
    private let events: AsyncStream<DiscoveredService>.Continuation
    private var consumer: Task<Void, Never>?
    private var browsers: [NWBrowser] = []
    private var devicesByKey: [String: TVDevice] = [:]

    init() {
        (stream, events) = AsyncStream.makeStream()
    }

    func start() {
        guard !isScanning else { return }
        isScanning = true
        ensureConsumer()

        for service in Self.services {
            let parameters = NWParameters()
            parameters.includePeerToPeer = false
            let browser = NWBrowser(
                for: .bonjourWithTXTRecord(type: service.type, domain: nil),
                using: parameters
            )
            let events = self.events

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    guard case let .service(instance, _, _, _) = result.endpoint else { continue }
                    var txt: [String: String] = [:]
                    if case let .bonjour(record) = result.metadata {
                        txt = record.dictionary
                    }
                    guard let identity = Self.identify(
                        type: service.type,
                        instance: instance,
                        brand: service.brand,
                        txt: txt
                    ) else { continue }

                    // Publish the name immediately so the row appears while
                    // the address resolves.
                    let pending = DiscoveredService(
                        name: identity.name,
                        brand: identity.brand,
                        host: nil,
                        port: nil,
                        model: identity.model
                    )
                    events.yield(pending)

                    Self.resolve(result.endpoint, ipv4Only: true) { host in
                        var resolved = pending
                        resolved.host = host
                        resolved.port = identity.brand.defaultPort
                        events.yield(resolved)
                    }
                }
            }

            browser.stateUpdateHandler = { state in
                if case .failed = state {
                    browser.cancel()
                }
            }

            browser.start(queue: .main)
            browsers.append(browser)
        }
    }

    func stop() {
        isScanning = false
        browsers.forEach { $0.cancel() }
        browsers.removeAll()
    }

    // MARK: - Identification (pure)

    /// What a Bonjour result is, or nil if it isn't a TV we can drive.
    nonisolated static func identify(
        type: String,
        instance: String,
        brand: TVBrand?,
        txt rawTXT: [String: String]
    ) -> Identity? {
        let txt = Dictionary(rawTXT.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        func value(_ key: String) -> String? {
            guard let raw = txt[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return nil
            }
            return raw
        }

        switch type {
        case "_amzn-wplay._tcp":
            let fallback = instance.hasPrefix("amzn.") ? "Fire TV" : instance
            return Identity(name: value("n") ?? fallback, brand: .fireTV, model: nil)

        case "_googlecast._tcp":
            let model = value("md") ?? ""
            let loweredModel = model.lowercased()
            let notTVs = ["group", "nest", "home", "speaker", "audio", "hub"]
            if notTVs.contains(where: loweredModel.contains) { return nil }
            // Bit 0 of `ca` is video out; speakers and audio groups lack it.
            if let capabilities = value("ca").flatMap(Int.init), capabilities & 1 == 0 { return nil }
            let name = value("fn") ?? instance
            let combined = "\(loweredModel) \(name.lowercased())"
            let castBrand: TVBrand
            if combined.contains("vizio") {
                castBrand = .vizio
            } else if combined.contains("bravia") || combined.contains("sony") {
                castBrand = .sony
            } else {
                castBrand = .androidTV
            }
            return Identity(name: name, brand: castBrand, model: model.isEmpty ? nil : model)

        case "_samsungmsf._tcp":
            var name = value("fn") ?? instance
            if name.hasPrefix("[TV] ") {
                name = String(name.dropFirst(5))
            }
            return Identity(name: name, brand: .samsung, model: value("md"))

        case "_airplay._tcp":
            let model = value("model") ?? ""
            let applePrefixes = ["AppleTV", "AudioAccessory", "Mac", "iMac", "iPad", "iPhone", "iPod"]
            if applePrefixes.contains(where: model.hasPrefix) { return nil }
            guard let maker = value("manufacturer")?.lowercased() else { return nil }
            let airplayBrand: TVBrand
            if maker.contains("samsung") {
                airplayBrand = .samsung
            } else if maker.hasPrefix("lg") {
                airplayBrand = .lg
            } else if maker.contains("roku") {
                airplayBrand = .roku
            } else if maker.contains("vizio") {
                airplayBrand = .vizio
            } else if maker.contains("sony") {
                airplayBrand = .sony
            } else {
                return nil
            }
            var name = instance
            if name.hasPrefix("[TV] ") {
                name = String(name.dropFirst(5))
            }
            return Identity(name: name, brand: airplayBrand, model: model.isEmpty ? nil : model)

        default:
            guard let brand else { return nil }
            return Identity(name: instance, brand: brand, model: nil)
        }
    }

    // MARK: - Address resolution

    /// Opens a throwaway connection to learn the service's address. IPv4 is
    /// asked for first, because that is what the TV drivers and the subnet
    /// sweep use; IPv6 is the fallback.
    private nonisolated static func resolve(
        _ endpoint: NWEndpoint,
        ipv4Only: Bool,
        found: @escaping @Sendable (String) -> Void
    ) {
        let parameters = NWParameters.tcp
        parameters.prohibitedInterfaceTypes = [.cellular]
        if ipv4Only, let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: endpoint, using: parameters)
        let gate = ResumeGate()
        let finish: @Sendable (String?) -> Void = { host in
            guard gate.claim() else { return }
            connection.stateUpdateHandler = nil
            connection.cancel()
            if let host {
                found(host)
            } else if ipv4Only {
                resolve(endpoint, ipv4Only: false, found: found)
            }
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                if case let .hostPort(host, _) = connection.currentPath?.remoteEndpoint {
                    finish(Self.hostString(host))
                } else {
                    finish(nil)
                }
            case .failed:
                finish(nil)
            // `.waiting` can mean the Local Network prompt is still up; let
            // the timeout decide.
            default:
                break
            }
        }
        connection.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + (ipv4Only ? 5 : 8)) {
            finish(nil)
        }
    }

    nonisolated static func hostString(_ host: NWEndpoint.Host) -> String {
        let raw: String
        switch host {
        case .ipv4(let address): raw = "\(address)"
        case .ipv6(let address): raw = "\(address)"
        case .name(let name, _): raw = name
        @unknown default: raw = "\(host)"
        }
        if let percent = raw.firstIndex(of: "%") {
            return String(raw[..<percent])
        }
        return raw
    }

    // MARK: - Publishing

    private func ensureConsumer() {
        guard consumer == nil else { return }
        consumer = Task { [weak self] in
            guard let self else { return }
            for await service in self.stream {
                self.ingest(service)
            }
        }
    }

    private func ingest(_ service: DiscoveredService) {
        let key = "\(service.brand.rawValue)|\(service.name)"
        var device = devicesByKey[key] ?? TVDevice(
            id: UUID(),
            name: service.name,
            brand: service.brand,
            host: service.name,
            port: service.port,
            model: service.model,
            discovery: .bonjour,
            lastSeen: .now
        )

        if let host = service.host {
            device.host = host
        }
        device.port = service.port ?? device.port
        device.model = service.model ?? device.model
        device.lastSeen = .now
        devicesByKey[key] = device
        publish()
    }

    private func publish() {
        let devices = devicesByKey.values.sorted { left, right in
            left.name.localizedStandardCompare(right.name) == .orderedAscending
        }
        onUpdate?(devices)
    }
}
