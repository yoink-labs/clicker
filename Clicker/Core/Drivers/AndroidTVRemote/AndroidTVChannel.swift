import Foundation
import Network
import Security

enum AndroidTVChannelError: LocalizedError, Equatable, Sendable {
    /// Couldn't open TCP at all (refused, no route, DNS).
    case unreachable(String)
    /// TLS failed: during the handshake or as an alert afterwards. A TV that
    /// doesn't know Clicker's certificate ends up here.
    case tls(String)
    /// The TV closed the connection.
    case closed
    case timedOut
    case malformed
    case notOpen

    var errorDescription: String? {
        switch self {
        case .unreachable(let reason): "Couldn't reach the TV. \(reason)"
        case .tls(let reason): "Couldn't open a secure connection to the TV. \(reason)"
        case .closed: "The TV closed the connection."
        case .timedOut: "The TV didn't answer in time."
        case .malformed: "The TV sent something Clicker doesn't understand."
        case .notOpen: "The TV isn't connected."
        }
    }
}

/// One TLS connection carrying varint-framed protobuf messages. Callers keep
/// at most one `receive` in flight; sends may overlap.
protocol AndroidTVChannel: AnyObject, Sendable {
    func open(host: String, port: Int, identity: AndroidTVIdentity) async throws
    /// The TV's RSA public key from its TLS certificate, once open. Nil if it
    /// wasn't RSA.
    func peerPublicKey() -> RSAPublicComponents?
    /// Sends one message; the channel adds the length prefix.
    func send(_ message: Data) async throws
    /// The next message, without its length prefix. A timeout closes the
    /// channel, since a late reply could no longer be matched.
    func receive(timeout: Duration) async throws -> Data
    func close() async
}

/// Network.framework TLS with Clicker's client certificate. The TV's
/// certificate is self-signed, so any certificate is accepted; trust comes
/// from the pairing code, which hashes both public keys.
///
/// Untested against real hardware.
final class TLSAndroidTVChannel: AndroidTVChannel, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.yoinklabs.clicker.androidtv.channel")
    private let lock = NSLock()
    private var connection: NWConnection?
    private var buffer = ProtoFrameBuffer()
    private var peerKey: RSAPublicComponents?

    init() {}

    func open(host: String, port: Int, identity: AndroidTVIdentity) async throws {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)), port > 0 else {
            throw AndroidTVChannelError.unreachable("Port \(port) is not valid.")
        }

        let tls = NWProtocolTLS.Options()
        let security = tls.securityProtocolOptions
        guard let local = sec_identity_create(identity.identity) else {
            throw AndroidTVChannelError.tls("Clicker's certificate couldn't be loaded.")
        }
        sec_protocol_options_set_local_identity(security, local)
        sec_protocol_options_set_verify_block(security, { [weak self] _, trust, complete in
            let trustRef = sec_trust_copy_ref(trust).takeRetainedValue()
            if let chain = SecTrustCopyCertificateChain(trustRef) as? [SecCertificate],
               let leaf = chain.first {
                self?.setPeerKey(try? RSAPublicComponents(certificate: leaf))
            }
            complete(true)
        }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 8
        tcp.noDelay = true
        let parameters = NWParameters(tls: tls, tcp: tcp)

        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: parameters)
        lock.withLock {
            self.connection = connection
            buffer = ProtoFrameBuffer()
            peerKey = nil
        }

        let gate = AndroidTVGate<Void>()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            gate.install(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.finish(.success(()))
                case .waiting(let error), .failed(let error):
                    gate.finish(.failure(Self.map(error, opening: true)))
                    connection.cancel()
                case .cancelled:
                    gate.finish(.failure(AndroidTVChannelError.closed))
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 10) {
                if gate.finish(.failure(AndroidTVChannelError.timedOut)) {
                    connection.cancel()
                }
            }
        }
    }

    func peerPublicKey() -> RSAPublicComponents? {
        lock.withLock { peerKey }
    }

    private func setPeerKey(_ key: RSAPublicComponents?) {
        lock.withLock { peerKey = key }
    }

    func send(_ message: Data) async throws {
        guard let connection = lock.withLock({ self.connection }) else {
            throw AndroidTVChannelError.notOpen
        }
        let framed = ProtoFrame.frame(message)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: framed, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: Self.map(error, opening: false))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func receive(timeout: Duration) async throws -> Data {
        while true {
            let (connection, frame): (NWConnection?, Data?) = try lock.withLock {
                do {
                    return (self.connection, try buffer.nextFrame())
                } catch {
                    throw AndroidTVChannelError.malformed
                }
            }
            if let frame { return frame }
            guard let connection else { throw AndroidTVChannelError.notOpen }
            let chunk = try await receiveChunk(on: connection, timeout: timeout)
            lock.withLock { buffer.append(chunk) }
        }
    }

    private func receiveChunk(on connection: NWConnection, timeout: Duration) async throws -> Data {
        let gate = AndroidTVGate<Data>()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            gate.install(continuation)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, _, error in
                if let data, !data.isEmpty {
                    gate.finish(.success(data))
                } else if let error {
                    gate.finish(.failure(Self.map(error, opening: false)))
                } else {
                    // Complete with no data, or an empty read: the TV hung up.
                    gate.finish(.failure(AndroidTVChannelError.closed))
                }
            }
            queue.asyncAfter(deadline: .now() + timeout.androidTVSeconds) {
                if gate.finish(.failure(AndroidTVChannelError.timedOut)) {
                    connection.cancel()
                }
            }
        }
    }

    func close() async {
        let connection = lock.withLock {
            let current = self.connection
            self.connection = nil
            return current
        }
        connection?.cancel()
    }

    private static func map(_ error: NWError, opening: Bool) -> AndroidTVChannelError {
        switch error {
        case .tls(let status):
            return .tls("TLS error \(status).")
        case .posix(let code):
            switch code {
            case .ECONNRESET, .EPIPE, .ENOTCONN, .ECANCELED:
                return opening ? .unreachable(error.localizedDescription) : .closed
            case .ETIMEDOUT:
                return .timedOut
            default:
                return opening ? .unreachable(error.localizedDescription) : .closed
            }
        case .dns:
            return .unreachable(error.localizedDescription)
        default:
            return opening ? .unreachable(error.localizedDescription) : .closed
        }
    }
}

/// A continuation resumed once, by the socket callback or a timeout,
/// whichever comes first.
final class AndroidTVGate<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var result: Result<Value, Error>?

    func install(_ continuation: CheckedContinuation<Value, Error>) {
        lock.lock()
        if let result {
            lock.unlock()
            continuation.resume(with: result)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    /// Returns true if this call delivered the result.
    @discardableResult
    func finish(_ result: Result<Value, Error>) -> Bool {
        lock.lock()
        guard self.result == nil else {
            lock.unlock()
            return false
        }
        self.result = result
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
        return true
    }
}

fileprivate extension Duration {
    /// Seconds as a `TimeInterval`, for Dispatch deadlines.
    var androidTVSeconds: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
