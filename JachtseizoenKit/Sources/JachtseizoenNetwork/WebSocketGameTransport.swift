import Foundation
import JachtseizoenCore

public actor WebSocketGameTransport: GameTransport {
    public let url: URL
    public nonisolated let events: AsyncStream<TransportEvent>

    private let continuation: AsyncStream<TransportEvent>.Continuation
    private let session: URLSession
    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var pingTask: Task<Void, Never>?
    private var isConnected = false

    public init(url: URL, session: URLSession = .shared) {
        self.url = url
        self.session = session
        let (stream, cont) = AsyncStream.makeStream(of: TransportEvent.self)
        self.events = stream
        self.continuation = cont
    }

    public func connect() async throws {
        await disconnectInternal(emitDisconnected: false)

        let task = session.webSocketTask(with: url)
        self.webSocketTask = task
        task.resume()
        isConnected = true
        continuation.yield(.connected)

        receiveTask = Task { [weak self] in
            await self?.receiveLoop(task: task)
        }

        pingTask = Task { [weak self] in
            await self?.pingLoop(task: task)
        }
    }

    public func disconnect() async {
        await disconnectInternal(emitDisconnected: true)
    }

    private func disconnectInternal(emitDisconnected: Bool) async {
        let wasConnected = isConnected
        isConnected = false
        receiveTask?.cancel()
        receiveTask = nil
        pingTask?.cancel()
        pingTask = nil
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
        if emitDisconnected && wasConnected {
            continuation.yield(.disconnected(nil))
        }
    }

    public func send(_ message: ClientMessage) async throws {
        guard let task = webSocketTask, isConnected else {
            throw URLError(.notConnectedToInternet)
        }
        let jsonText = try ProtocolCodec.encode(message)
        try await task.send(.string(jsonText))
    }

    private func receiveLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled && isConnected {
            do {
                let message = try await task.receive()
                let text: String
                switch message {
                case .string(let value):
                    text = value
                case .data(let data):
                    guard let decoded = String(data: data, encoding: .utf8) else { continue }
                    text = decoded
                @unknown default:
                    continue
                }

                do {
                    let parsed = try ProtocolCodec.decodeServerMessage(from: text)
                    switch parsed {
                    case .welcome(let playerId, let roomCode):
                        continuation.yield(.welcome(playerId: playerId, roomCode: roomCode))
                    case .stateSync(let state, let fugitiveLiveLocation):
                        continuation.yield(.stateUpdated(state, fugitiveLiveLocation: fugitiveLiveLocation))
                    case .alert(let alert):
                        continuation.yield(.alert(alert))
                    case .error(let msg):
                        continuation.yield(.error(msg))
                    }
                } catch {
                    continuation.yield(.error("Fout bij verwerken serverbericht: \(error.localizedDescription)"))
                }
            } catch {
                if !Task.isCancelled && isConnected {
                    isConnected = false
                    continuation.yield(.disconnected(error.localizedDescription))
                }
                break
            }
        }
    }

    private func pingLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled && isConnected {
            try? await Task.sleep(for: .seconds(20))
            if Task.isCancelled || !isConnected { break }
            task.sendPing { [weak self] error in
                if let error {
                    Task {
                        await self?.handlePingError(error.localizedDescription)
                    }
                }
            }
        }
    }

    private func handlePingError(_ reason: String) {
        if isConnected {
            isConnected = false
            continuation.yield(.disconnected(reason))
        }
    }

    public static func healthCheckURL(from webSocketURL: URL) -> URL? {
        guard var components = URLComponents(url: webSocketURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.scheme = (components.scheme == "wss") ? "https" : "http"
        components.path = "/health"
        components.query = nil
        components.fragment = nil
        return components.url
    }
}
