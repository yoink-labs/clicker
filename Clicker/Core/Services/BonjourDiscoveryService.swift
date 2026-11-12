import Foundation
import Network

/// Browses the Bonjour service types a smart TV can advertise. This is the
/// quiet half of discovery: mDNS needs no multicast entitlement, so it works
/// from the first build. SSDP joins it in Milestone 1 for Roku.
@MainActor
final class BonjourDiscoveryService: DeviceDiscovery {
    struct Service: Sendable {
        let type: String
        let brand: TVBrand
    }

    /// Every type here must also be listed in `NSBonjourServices`.
    static let services: [Service] = [
        Service(type: "_amzn-wplay._tcp", brand: .fireTV),
        Service(type: "_androidtvremote2._tcp", brand: .androidTV),
        Service(type: "_googlecast._tcp", brand: .androidTV),
        Service(type: "_samsungmsf._tcp", brand: .samsung),
        Service(type: "_viziocast._tcp", brand: .vizio),
        Service(type: "_roku-rcp._tcp", brand: .roku)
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
            parameters.includePeerToPeer = true
            let browser = NWBrowser(
                for: .bonjour(type: service.type, domain: nil),
                using: parameters
            )
            let events = self.events

            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    guard case let .service(name, _, _, _) = result.endpoint else { continue }

                    // Publish the name immediately so the row appears while
                    // the address resolves.
                    events.yield(
                        DiscoveredService(name: name, brand: service.brand)
                    )

                    let connection = NWConnection(to: result.endpoint, using: .tcp)
                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            if case let .hostPort(host, port) = connection.currentPath?.remoteEndpoint {
                                let hostString = "\(host)"
                                    .replacingOccurrences(of: "%en0", with: "")
                                    .replacingOccurrences(of: "%en1", with: "")
                                events.yield(
                                    DiscoveredService(
                                        name: name,
                                        brand: service.brand,
                                        host: hostString,
                                        port: Int("\(port)")
                                    )
                                )
                            }
                            connection.cancel()
                        case .failed, .cancelled:
                            connection.cancel()
                        default:
                            break
                        }
                    }
                    connection.start(queue: .main)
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
            model: nil,
            discovery: .bonjour,
            lastSeen: .now
        )

        if let host = service.host {
            device.host = host
        }
        device.port = service.port ?? device.port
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
