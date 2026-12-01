import Foundation

/// Builds ECP URLs for one Roku. ECP is plain HTTP on port 8060.
struct RokuEndpoint: Sendable, Equatable {
    static let defaultPort = 8060

    let host: String
    let port: Int

    init(host: String, port: Int?) {
        self.host = host
        self.port = port ?? Self.defaultPort
    }

    var baseURL: URL? {
        // IPv6 literals need brackets in a URL.
        let hostPart = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return URL(string: "http://\(hostPart):\(port)/")
    }

    var deviceInfo: URL? { url("query/device-info") }
    var apps: URL? { url("query/apps") }

    func keypress(_ key: String) -> URL? { url("keypress/\(key)") }

    func launch(_ appID: String) -> URL? {
        url("launch/\(RokuKeyMapper.percentEncoded(appID))")
    }

    func icon(_ appID: String) -> URL? {
        url("query/icon/\(RokuKeyMapper.percentEncoded(appID))")
    }

    /// `path` must already be percent-encoded.
    private func url(_ path: String) -> URL? {
        guard let baseURL else { return nil }
        return URL(string: path, relativeTo: baseURL)?.absoluteURL
    }
}

enum RokuMessages {
    static let controlByMobileApps = "Your Roku is blocking remote apps. On the Roku, go to Settings > System > Advanced system settings > Control by mobile apps, and set Network access to Default or Permissive."

    static func unreachable(_ device: TVDevice, port: Int) -> String {
        "Couldn't reach \(device.name) on port \(port). Check that the Roku is on and on the same Wi-Fi as this iPhone."
    }

    static let notARoku = "That address answered, but it doesn't look like a Roku."
}

@MainActor
final class RokuController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    /// Filled in by `connect()`.
    private(set) var info: RokuDeviceInfo?

    let endpoint: RokuEndpoint
    private let session: URLSession
    private let timeout: TimeInterval

    init(device: TVDevice, session: URLSession? = nil, timeout: TimeInterval = 3) {
        self.device = device
        self.endpoint = RokuEndpoint(host: device.host, port: device.port)
        self.timeout = timeout
        self.session = session ?? Self.makeSession(timeout: timeout)
    }

    static func makeSession(timeout: TimeInterval) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.waitsForConnectivity = false
        configuration.httpMaximumConnectionsPerHost = 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }

    /// Bumped by every connect and disconnect so a late answer from an
    /// earlier attempt can't mark the TV connected again.
    private var attempt = 0

    func connect() async throws {
        attempt += 1
        let current = attempt
        transition(.connecting)
        do {
            let data = try await request(endpoint.deviceInfo, method: "GET")
            guard current == attempt else { throw CancellationError() }
            let parsed: RokuDeviceInfo
            do {
                parsed = try RokuXML.deviceInfo(from: data)
            } catch {
                throw TVControllerError.rejected(RokuMessages.notARoku)
            }
            info = parsed
            transition(.connected)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            guard current == attempt else { throw CancellationError() }
            let mapped = mapped(error)
            transition(.failed(mapped.errorDescription ?? RokuMessages.unreachable(device, port: endpoint.port)))
            throw mapped
        }
    }

    func disconnect() async {
        attempt += 1
        transition(.disconnected)
    }

    func send(_ command: TVCommand) async throws {
        guard state.isConnected else {
            throw TVControllerError.notConnected
        }

        switch command {
        case .launchApp(let id):
            try await post(endpoint.launch(id), notFound: "That app isn't installed on this Roku.")
        case .text(let text):
            for key in RokuKeyMapper.textKeys(text) {
                try await post(endpoint.keypress(key), notFound: "This Roku didn't accept that text.")
            }
        default:
            guard let key = RokuKeyMapper.key(for: command) else {
                throw TVControllerError.unsupported("That key isn't supported on Roku.")
            }
            try await post(endpoint.keypress(key), notFound: "This Roku doesn't have that key.")
        }
    }

    func supports(_ command: TVCommand) -> Bool {
        RokuKeyMapper.supports(command, info: info)
    }

    func apps() async throws -> [TVApp] {
        guard state.isConnected else { return [] }
        let data = try await request(endpoint.apps, method: "GET")
        return RokuAppCatalog.apps(from: try RokuXML.apps(from: data))
    }

    /// Where the Roku serves an app's icon. Data only; nothing loads it yet.
    func iconURL(for appID: String) -> URL? {
        endpoint.icon(appID)
    }

    func ping() async -> Duration? {
        guard state.isConnected else { return nil }
        let start = ContinuousClock.now
        do {
            _ = try await request(endpoint.deviceInfo, method: "GET")
            return ContinuousClock.now - start
        } catch {
            return nil
        }
    }

    // MARK: - HTTP

    private func post(_ url: URL?, notFound: String) async throws {
        do {
            _ = try await request(url, method: "POST")
        } catch RokuHTTPError.status(404) {
            throw TVControllerError.unsupported(notFound)
        } catch let error as URLError where Self.meansGone(error) {
            // The TV went away. Say so instead of staying "connected".
            let mapped = mapped(error)
            transition(.failed(mapped.errorDescription ?? RokuMessages.unreachable(device, port: endpoint.port)))
            throw mapped
        } catch {
            throw mapped(error)
        }
    }

    /// A single slow reply is not a lost TV; a refused connection is.
    private static func meansGone(_ error: URLError) -> Bool {
        switch error.code {
        case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost,
             .notConnectedToInternet, .dnsLookupFailed:
            true
        default:
            false
        }
    }

    private func request(_ url: URL?, method: String) async throws -> Data {
        guard let url else {
            throw TVControllerError.rejected("That address isn't valid.")
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if method == "POST" {
            // An empty body so URLSession sends Content-Length: 0.
            request.httpBody = Data()
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw RokuHTTPError.status(0)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw RokuHTTPError.status(http.statusCode)
        }
        return data
    }

    private func mapped(_ error: Error) -> TVControllerError {
        if let error = error as? TVControllerError {
            return error
        }
        if case RokuHTTPError.status(let code) = error {
            switch code {
            case 401, 403:
                return .rejected(RokuMessages.controlByMobileApps)
            default:
                return .rejected("The Roku answered with an error (HTTP \(code)).")
            }
        }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut:
                return .timedOut
            default:
                return .rejected(RokuMessages.unreachable(device, port: endpoint.port))
            }
        }
        return .rejected(RokuMessages.unreachable(device, port: endpoint.port))
    }

    private func transition(_ newState: TVConnectionState) {
        state = newState
        onStateChange?(newState)
    }
}

enum RokuHTTPError: Error, Equatable {
    case status(Int)
}
