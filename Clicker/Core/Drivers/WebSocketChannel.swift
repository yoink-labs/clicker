import Foundation
import Synchronization

/// Session delegate for one WebSocket. It reports when the handshake finishes
/// and, when asked, accepts a self-signed certificate from exactly one host.
/// TLS checks stay on for every other host.
final class WebSocketSessionDelegate: NSObject, URLSessionWebSocketDelegate, Sendable {
    let trustedHost: String?
    private let openResult = Mutex<OpenState>(OpenState())

    private struct OpenState {
        var result: Result<Void, any Error>?
        var waiter: CheckedContinuation<Void, any Error>?
    }

    init(trustedHost: String?) {
        self.trustedHost = trustedHost?.lowercased()
    }

    /// Whether a challenge for `host` may skip normal certificate checks.
    static func shouldTrust(challengeHost: String, method: String, trustedHost: String?) -> Bool {
        guard method == NSURLAuthenticationMethodServerTrust, let trustedHost else { return false }
        return challengeHost.lowercased() == trustedHost
    }

    func waitForOpen() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            let ready = openResult.withLock { state -> Result<Void, any Error>? in
                if let result = state.result { return result }
                state.waiter = continuation
                return nil
            }
            if let ready { continuation.resume(with: ready) }
        }
    }

    /// First result wins; later calls are ignored.
    func resolveOpen(_ result: Result<Void, any Error>) {
        let waiter = openResult.withLock { state -> CheckedContinuation<Void, any Error>? in
            guard state.result == nil else { return nil }
            state.result = result
            defer { state.waiter = nil }
            return state.waiter
        }
        waiter?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        if Self.shouldTrust(challengeHost: space.host, method: space.authenticationMethod, trustedHost: trustedHost),
           let trust = space.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        resolveOpen(.success(()))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        resolveOpen(.failure(error ?? TVControllerError.notConnected))
    }
}

/// A text WebSocket with a receive loop and reply matching. Callers wait for
/// the next message that passes a predicate (an id, an event name). Messages
/// nobody is waiting for are kept briefly, so a reply that lands before its
/// waiter is not lost.
actor WebSocketChannel {
    typealias Matcher = @Sendable (String) -> Bool

    private struct Waiter {
        let id: UUID
        let matches: Matcher
        let continuation: CheckedContinuation<String, any Error>
    }

    let url: URL
    private let session: URLSession
    private let delegate: WebSocketSessionDelegate
    private let task: URLSessionWebSocketTask
    private var waiters: [Waiter] = []
    private var backlog: [String] = []
    private var receiveLoop: Task<Void, Never>?
    private var closedError: (any Error)?
    private var closeHandler: (@Sendable ((any Error)?) -> Void)?

    private static let backlogLimit = 64

    /// Opens the socket and waits for the handshake. `trustedHost` turns on
    /// self-signed certificate acceptance for that host only.
    static func open(url: URL, trustedHost: String? = nil, timeout: Duration) async throws -> WebSocketChannel {
        let channel = WebSocketChannel(url: url, trustedHost: trustedHost)
        do {
            try await channel.start(timeout: timeout)
            return channel
        } catch {
            await channel.close()
            throw error
        }
    }

    private init(url: URL, trustedHost: String?) {
        self.url = url
        let delegate = WebSocketSessionDelegate(trustedHost: trustedHost)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = false
        self.delegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        self.task = session.webSocketTask(with: url)
        self.task.maximumMessageSize = 4 * 1024 * 1024
    }

    deinit {
        receiveLoop?.cancel()
        session.invalidateAndCancel()
    }

    var isOpen: Bool { closedError == nil }

    func setCloseHandler(_ handler: @escaping @Sendable ((any Error)?) -> Void) {
        closeHandler = handler
    }

    private func start(timeout: Duration) async throws {
        task.resume()
        let delegate = self.delegate
        let timer = Task {
            do { try await Task.sleep(for: timeout) } catch { return }
            delegate.resolveOpen(.failure(TVControllerError.timedOut))
        }
        defer { timer.cancel() }
        try await delegate.waitForOpen()
        startReceiving()
    }

    private func startReceiving() {
        let task = self.task
        receiveLoop = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let text: String
                    switch try await task.receive() {
                    case .string(let string): text = string
                    case .data(let data): text = String(decoding: data, as: UTF8.self)
                    @unknown default: continue
                    }
                    await self?.deliver(text)
                } catch {
                    await self?.finish(with: error)
                    return
                }
            }
        }
    }

    func send(_ text: String) async throws {
        if let closedError { throw closedError }
        try await task.send(.string(text))
    }

    /// Waits for the next message that matches, checking the backlog first.
    func next(timeout: Duration, matching: @escaping Matcher) async throws -> String {
        try await enqueue(sending: nil, timeout: timeout, matching: matching)
    }

    /// Sends `text` and waits for the reply that matches. The waiter is in
    /// place before the send, so a fast reply can't slip past.
    func request(_ text: String, timeout: Duration, matching: @escaping Matcher) async throws -> String {
        try await enqueue(sending: text, timeout: timeout, matching: matching)
    }

    private func enqueue(sending text: String?, timeout: Duration, matching: @escaping Matcher) async throws -> String {
        if text == nil, let index = backlog.firstIndex(where: matching) {
            return backlog.remove(at: index)
        }
        if let closedError { throw closedError }

        let id = UUID()
        let timer = Task { [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            await self?.fail(id, with: TVControllerError.timedOut)
        }
        defer { timer.cancel() }

        return try await withCheckedThrowingContinuation { continuation in
            waiters.append(Waiter(id: id, matches: matching, continuation: continuation))
            guard let text else { return }
            let task = self.task
            Task { [weak self] in
                do {
                    try await task.send(.string(text))
                } catch {
                    await self?.fail(id, with: error)
                }
            }
        }
    }

    private func deliver(_ text: String) {
        if let index = waiters.firstIndex(where: { $0.matches(text) }) {
            let waiter = waiters.remove(at: index)
            waiter.continuation.resume(returning: text)
            return
        }
        backlog.append(text)
        if backlog.count > Self.backlogLimit {
            backlog.removeFirst(backlog.count - Self.backlogLimit)
        }
    }

    private func fail(_ id: UUID, with error: any Error) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: error)
    }

    private func finish(with error: (any Error)?) {
        guard closedError == nil else { return }
        closedError = TVControllerError.notConnected
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.continuation.resume(throwing: TVControllerError.notConnected) }
        closeHandler?(error)
        closeHandler = nil
    }

    func close() {
        receiveLoop?.cancel()
        receiveLoop = nil
        closeHandler = nil
        task.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
        finish(with: nil)
    }
}

/// Small JSON helpers shared by the WebSocket drivers.
enum DriverJSON {
    static func object(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func string(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
        else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
