import Foundation
import JachtseizoenCore

public enum ProtocolCodec {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        return encoder
    }

    public static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return decoder
    }

    public static func encode(_ message: ClientMessage) throws -> String {
        let data = try makeEncoder().encode(message)
        guard let string = String(data: data, encoding: .utf8) else {
            throw ProtocolError.invalidUTF8
        }
        return string
    }

    public static func decodeServerMessage(from text: String) throws -> ServerMessage {
        guard let data = text.data(using: .utf8) else {
            throw ProtocolError.invalidUTF8
        }
        return try makeDecoder().decode(ServerMessage.self, from: data)
    }
}

public enum ProtocolError: Error, LocalizedError, Sendable {
    case invalidUTF8
    case unknownMessageType(String)
    case missingField(String)

    public var errorDescription: String? {
        switch self {
        case .invalidUTF8: return "Ongeldige tekencodering in netwerkbericht."
        case .unknownMessageType(let type): return "Onbekend berichttype: \(type)"
        case .missingField(let field): return "Verplicht veld ontbreekt: \(field)"
        }
    }
}

public enum ClientMessage: Sendable, Equatable {
    case createRoom(playerName: String, settings: GameSettings?)
    case joinRoom(roomCode: String, playerName: String, playerId: String?)
    case updateSettings(settings: GameSettings)
    case assignRole(targetPlayerId: String, role: PlayerRole)
    case startGame(allowSinglePlayer: Bool)
    case updateLocation(coordinate: Coordinate)
    case triggerManualPing
    case triggerChallenge
    case completeChallenge
    case requestCatch(note: String?, location: Coordinate?, targetFugitiveId: String? = nil)
    case respondCatch(accept: Bool, forceByHost: Bool)
    case endGame
    case leaveRoom
}

extension ClientMessage: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case playerName
        case settings
        case roomCode
        case playerId
        case targetPlayerId
        case role
        case allowSinglePlayer
        case latitude
        case longitude
        case accuracyMeters
        case note
        case targetFugitiveId
        case accept
        case forceByHost
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .createRoom(let playerName, let settings):
            try container.encode("createRoom", forKey: .type)
            try container.encode(playerName, forKey: .playerName)
            try container.encodeIfPresent(settings, forKey: .settings)
        case .joinRoom(let roomCode, let playerName, let playerId):
            try container.encode("joinRoom", forKey: .type)
            try container.encode(roomCode, forKey: .roomCode)
            try container.encode(playerName, forKey: .playerName)
            try container.encodeIfPresent(playerId, forKey: .playerId)
        case .updateSettings(let settings):
            try container.encode("updateSettings", forKey: .type)
            try container.encode(settings, forKey: .settings)
        case .assignRole(let targetPlayerId, let role):
            try container.encode("assignRole", forKey: .type)
            try container.encode(targetPlayerId, forKey: .targetPlayerId)
            try container.encode(role, forKey: .role)
        case .startGame(let allowSinglePlayer):
            try container.encode("startGame", forKey: .type)
            try container.encode(allowSinglePlayer, forKey: .allowSinglePlayer)
        case .updateLocation(let coordinate):
            try container.encode("updateLocation", forKey: .type)
            try container.encode(coordinate.latitude, forKey: .latitude)
            try container.encode(coordinate.longitude, forKey: .longitude)
            try container.encodeIfPresent(coordinate.accuracyMeters, forKey: .accuracyMeters)
        case .triggerManualPing:
            try container.encode("triggerManualPing", forKey: .type)
        case .triggerChallenge:
            try container.encode("triggerChallenge", forKey: .type)
        case .completeChallenge:
            try container.encode("completeChallenge", forKey: .type)
        case .requestCatch(let note, let location, let targetFugitiveId):
            try container.encode("requestCatch", forKey: .type)
            try container.encodeIfPresent(note, forKey: .note)
            try container.encodeIfPresent(targetFugitiveId, forKey: .targetFugitiveId)
            if let location {
                try container.encode(location.latitude, forKey: .latitude)
                try container.encode(location.longitude, forKey: .longitude)
            }
        case .respondCatch(let accept, let forceByHost):
            try container.encode("respondCatch", forKey: .type)
            try container.encode(accept, forKey: .accept)
            try container.encode(forceByHost, forKey: .forceByHost)
        case .endGame:
            try container.encode("endGame", forKey: .type)
        case .leaveRoom:
            try container.encode("leaveRoom", forKey: .type)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "createRoom":
            self = .createRoom(
                playerName: try container.decode(String.self, forKey: .playerName),
                settings: try container.decodeIfPresent(GameSettings.self, forKey: .settings)
            )
        case "joinRoom":
            self = .joinRoom(
                roomCode: try container.decode(String.self, forKey: .roomCode),
                playerName: try container.decode(String.self, forKey: .playerName),
                playerId: try container.decodeIfPresent(String.self, forKey: .playerId)
            )
        case "updateSettings":
            self = .updateSettings(settings: try container.decode(GameSettings.self, forKey: .settings))
        case "assignRole":
            self = .assignRole(
                targetPlayerId: try container.decode(String.self, forKey: .targetPlayerId),
                role: try container.decode(PlayerRole.self, forKey: .role)
            )
        case "startGame":
            self = .startGame(allowSinglePlayer: try container.decodeIfPresent(Bool.self, forKey: .allowSinglePlayer) ?? false)
        case "updateLocation":
            let coord = Coordinate(
                latitude: try container.decode(Double.self, forKey: .latitude),
                longitude: try container.decode(Double.self, forKey: .longitude),
                accuracyMeters: try container.decodeIfPresent(Double.self, forKey: .accuracyMeters)
            )
            self = .updateLocation(coordinate: coord)
        case "triggerManualPing":
            self = .triggerManualPing
        case "triggerChallenge":
            self = .triggerChallenge
        case "completeChallenge":
            self = .completeChallenge
        case "requestCatch":
            let lat = try container.decodeIfPresent(Double.self, forKey: .latitude)
            let lon = try container.decodeIfPresent(Double.self, forKey: .longitude)
            let loc: Coordinate? = (lat != nil && lon != nil) ? Coordinate(latitude: lat!, longitude: lon!) : nil
            self = .requestCatch(
                note: try container.decodeIfPresent(String.self, forKey: .note),
                location: loc,
                targetFugitiveId: try container.decodeIfPresent(String.self, forKey: .targetFugitiveId)
            )
        case "respondCatch":
            self = .respondCatch(
                accept: try container.decode(Bool.self, forKey: .accept),
                forceByHost: try container.decodeIfPresent(Bool.self, forKey: .forceByHost) ?? false
            )
        case "endGame":
            self = .endGame
        case "leaveRoom":
            self = .leaveRoom
        default:
            throw ProtocolError.unknownMessageType(type)
        }
    }
}

public enum ServerMessage: Sendable, Equatable {
    case welcome(playerId: String, roomCode: String)
    case stateSync(state: GameSessionState, fugitiveLiveLocation: Coordinate?)
    case alert(alert: GameAlert)
    case error(message: String)
}

extension ServerMessage: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case playerId
        case roomCode
        case state
        case fugitiveLiveLocation
        case alert
        case message
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .welcome(let playerId, let roomCode):
            try container.encode("welcome", forKey: .type)
            try container.encode(playerId, forKey: .playerId)
            try container.encode(roomCode, forKey: .roomCode)
        case .stateSync(let state, let fugitiveLiveLocation):
            try container.encode("stateSync", forKey: .type)
            try container.encode(state, forKey: .state)
            try container.encodeIfPresent(fugitiveLiveLocation, forKey: .fugitiveLiveLocation)
        case .alert(let alert):
            try container.encode("alert", forKey: .type)
            try container.encode(alert, forKey: .alert)
        case .error(let message):
            try container.encode("error", forKey: .type)
            try container.encode(message, forKey: .message)
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "welcome":
            self = .welcome(
                playerId: try container.decode(String.self, forKey: .playerId),
                roomCode: try container.decode(String.self, forKey: .roomCode)
            )
        case "stateSync":
            self = .stateSync(
                state: try container.decode(GameSessionState.self, forKey: .state),
                fugitiveLiveLocation: try container.decodeIfPresent(Coordinate.self, forKey: .fugitiveLiveLocation)
            )
        case "alert":
            self = .alert(alert: try container.decode(GameAlert.self, forKey: .alert))
        case "error":
            self = .error(message: try container.decode(String.self, forKey: .message))
        default:
            throw ProtocolError.unknownMessageType(type)
        }
    }
}
