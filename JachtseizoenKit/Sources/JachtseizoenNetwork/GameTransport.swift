import Foundation
import JachtseizoenCore

public enum TransportEvent: Sendable, Equatable {
    case connected
    case disconnected(String?)
    case welcome(playerId: String, roomCode: String)
    case stateUpdated(GameSessionState, fugitiveLiveLocation: Coordinate?)
    case alert(GameAlert)
    case error(String)
}

public protocol GameTransport: Sendable {
    var events: AsyncStream<TransportEvent> { get }
    func connect() async throws
    func disconnect() async
    func send(_ message: ClientMessage) async throws
}
