import Foundation
import Network

protocol ADBTransport: Sendable {
    func open(host: String, port: Int) async throws
    func send(_ data: Data) async throws
    func receive(timeout: Duration) async throws -> Data
    func close() async
}

/// A TCP socket to the TV. The ADB client serializes calls, so one receive
/// and one send are in flight at a time.
final class TCPADBTransport: ADBTransport, @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.yoinklabs.clicker.adb.transport")
    private var connection: NWConnection?

    func open(host: String, port: Int) async throws {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else {
            throw ADBError.connectionFailed("Port \(port) is not valid.")
        }

        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: nwPort,
            using: .tcp
        )
        self.connection = connection

        let gate = ContinuationGate<Void>()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            gate.install(continuation)
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.finish(.success(()))
                case .failed(let error):
                    gate.finish(.failure(ADBError.connectionFailed(error.localizedDescription)))
                case .cancelled:
                    gate.finish(.failure(ADBError.connectionFailed("The TV closed the connection.")))
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 8) {
                gate.finish(.failure(ADBError.timedOut))
            }
        }
    }

    func send(_ data: Data) async throws {
        guard let connection else { throw ADBError.notConnected }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: ADBError.connectionFailed(error.localizedDescription))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func receive(timeout: Duration) async throws -> Data {
        guard let connection else { throw ADBError.notConnected }
        let gate = ContinuationGate<Data>()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
            gate.install(continuation)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
                if let error {
                    gate.finish(.failure(ADBError.connectionFailed(error.localizedDescription)))
                } else if let data, !data.isEmpty {
                    gate.finish(.success(data))
                } else if isComplete {
                    gate.finish(.failure(ADBError.connectionFailed("The TV closed the connection.")))
                } else {
                    gate.finish(.failure(ADBError.timedOut))
                }
            }
            queue.asyncAfter(deadline: .now() + timeout.timeInterval) {
                gate.finish(.failure(ADBError.timedOut))
            }
        }
    }

    func close() async {
        connection?.cancel()
        connection = nil
    }
}

/// A continuation that can be resumed once, from either the socket callback or
/// a timeout. The first result wins.
private final class ContinuationGate<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    private var storedResult: Result<Value, Error>?
    private var isFinished = false

    func install(_ continuation: CheckedContinuation<Value, Error>) {
        lock.lock()
        if let storedResult {
            lock.unlock()
            continuation.resume(with: storedResult)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func finish(_ result: Result<Value, Error>) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        isFinished = true
        let continuation = self.continuation
        self.continuation = nil
        storedResult = result
        lock.unlock()
        continuation?.resume(with: result)
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1_000_000_000_000_000_000
    }
}
