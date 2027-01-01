import Foundation
import CoreLocation

public struct Coordinate: Codable, Sendable, Equatable, Hashable {
    public var latitude: Double
    public var longitude: Double
    public var accuracyMeters: Double?
    public var timestamp: Date?

    public init(
        latitude: Double,
        longitude: Double,
        accuracyMeters: Double? = nil,
        timestamp: Date? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracyMeters = accuracyMeters
        self.timestamp = timestamp
    }

    public var clLocationCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    public init(_ coordinate: CLLocationCoordinate2D, accuracyMeters: Double? = nil, timestamp: Date? = nil) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
        self.accuracyMeters = accuracyMeters
        self.timestamp = timestamp
    }
}

public enum PlayerRole: String, Codable, Sendable, CaseIterable, Identifiable {
    case fugitive
    case hunter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fugitive: return "Vluchteling"
        case .hunter: return "Jager"
        }
    }

    public var uppercaseLabel: String {
        switch self {
        case .fugitive: return "VLUCHTELING"
        case .hunter: return "JAGER"
        }
    }
}

public enum GamePhase: String, Codable, Sendable, Equatable {
    case lobby
    case headStart
    case hunting
    case finished

    public var displayName: String {
        switch self {
        case .lobby: return "Lobby"
        case .headStart: return "Voorsprong"
        case .hunting: return "De Jacht"
        case .finished: return "Afgelopen"
        }
    }
}

public enum GameWinner: String, Codable, Sendable, Equatable {
    case hunters
    case fugitive
    case none

    public var displayName: String {
        switch self {
        case .hunters: return "Jagers"
        case .fugitive: return "Vluchteling"
        case .none: return "Geen winnaar"
        }
    }
}

public enum GameEndReason: String, Codable, Sendable, Equatable {
    case caught
    case timeExpired
    case cancelled
}

public enum GamePreset: String, Codable, Sendable, CaseIterable, Identifiable {
    case stukTVKlassiek
    case kortAvondspel
    case snelPotje
    case evasRegels
    case demoSneltest

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stukTVKlassiek: return "StukTV Klassiek"
        case .kortAvondspel: return "Kort Avondspel"
        case .snelPotje: return "Snel Potje"
        case .evasRegels: return "Eva's regels"
        case .demoSneltest: return "Demo / Sneltest"
        }
    }

    public var subtitle: String {
        switch self {
        case .stukTVKlassiek: return "4u • 20m voorsprong • ping elke 10m"
        case .kortAvondspel: return "2u • 15m voorsprong • ping elke 7m"
        case .snelPotje: return "1u • 10m voorsprong • ping elke 5m"
        case .evasRegels: return "2u • 2m voorsprong • ping 5m • opdrachten"
        case .demoSneltest: return "10m • 30s voorsprong • ping elke 20s"
        }
    }

    public var settings: GameSettings {
        switch self {
        case .stukTVKlassiek:
            return GameSettings(
                gameDurationSeconds: 14400,
                headStartSeconds: 1200,
                pingIntervalSeconds: 600,
                catchRadiusMeters: 50,
                maxVehicleMinutes: 20,
                showHuntersToFugitive: false,
                randomChallengesEnabled: false,
                preset: .stukTVKlassiek
            )
        case .kortAvondspel:
            return GameSettings(
                gameDurationSeconds: 7200,
                headStartSeconds: 900,
                pingIntervalSeconds: 420,
                catchRadiusMeters: 50,
                maxVehicleMinutes: 20,
                showHuntersToFugitive: false,
                randomChallengesEnabled: false,
                preset: .kortAvondspel
            )
        case .snelPotje:
            return GameSettings(
                gameDurationSeconds: 3600,
                headStartSeconds: 600,
                pingIntervalSeconds: 300,
                catchRadiusMeters: 50,
                maxVehicleMinutes: 15,
                showHuntersToFugitive: false,
                randomChallengesEnabled: false,
                preset: .snelPotje
            )
        case .evasRegels:
            return GameSettings(
                gameDurationSeconds: 7200,
                headStartSeconds: 120,
                pingIntervalSeconds: 300,
                catchRadiusMeters: 50,
                maxVehicleMinutes: 20,
                showHuntersToFugitive: false,
                randomChallengesEnabled: true,
                preset: .evasRegels
            )
        case .demoSneltest:
            return GameSettings(
                gameDurationSeconds: 600,
                headStartSeconds: 30,
                pingIntervalSeconds: 20,
                catchRadiusMeters: 60,
                maxVehicleMinutes: 20,
                showHuntersToFugitive: false,
                randomChallengesEnabled: false,
                preset: .demoSneltest
            )
        }
    }
}

public struct GameSettings: Codable, Sendable, Equatable {
    public var gameDurationSeconds: Int
    public var headStartSeconds: Int
    public var pingIntervalSeconds: Int
    public var catchRadiusMeters: Int
    public var maxVehicleMinutes: Int
    public var showHuntersToFugitive: Bool
    public var randomChallengesEnabled: Bool
    public var preset: GamePreset?

    private enum CodingKeys: String, CodingKey {
        case gameDurationSeconds
        case headStartSeconds
        case pingIntervalSeconds
        case catchRadiusMeters
        case maxVehicleMinutes
        case showHuntersToFugitive
        case randomChallengesEnabled
        case preset
    }

    public init(
        gameDurationSeconds: Int = 14400,
        headStartSeconds: Int = 1200,
        pingIntervalSeconds: Int = 600,
        catchRadiusMeters: Int = 50,
        maxVehicleMinutes: Int = 20,
        showHuntersToFugitive: Bool = false,
        randomChallengesEnabled: Bool = false,
        preset: GamePreset? = .stukTVKlassiek
    ) {
        self.gameDurationSeconds = gameDurationSeconds
        self.headStartSeconds = headStartSeconds
        self.pingIntervalSeconds = pingIntervalSeconds
        self.catchRadiusMeters = catchRadiusMeters
        self.maxVehicleMinutes = maxVehicleMinutes
        self.showHuntersToFugitive = showHuntersToFugitive
        self.randomChallengesEnabled = randomChallengesEnabled
        self.preset = preset
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.gameDurationSeconds = try container.decode(Int.self, forKey: .gameDurationSeconds)
        self.headStartSeconds = try container.decode(Int.self, forKey: .headStartSeconds)
        self.pingIntervalSeconds = try container.decode(Int.self, forKey: .pingIntervalSeconds)
        self.catchRadiusMeters = try container.decode(Int.self, forKey: .catchRadiusMeters)
        self.maxVehicleMinutes = try container.decode(Int.self, forKey: .maxVehicleMinutes)
        self.showHuntersToFugitive = try container.decode(Bool.self, forKey: .showHuntersToFugitive)
        self.randomChallengesEnabled = try container.decodeIfPresent(Bool.self, forKey: .randomChallengesEnabled) ?? false
        self.preset = try container.decodeIfPresent(GamePreset.self, forKey: .preset)
    }

    public static let stukTVDefault = GamePreset.stukTVKlassiek.settings

    public var isTagOnlyCatch: Bool {
        catchRadiusMeters <= 0
    }

    public var catchRadiusDisplayText: String {
        isTagOnlyCatch ? "Tikken" : "\(catchRadiusMeters) m"
    }
}

public struct Player: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var role: PlayerRole
    public var isHost: Bool
    public var isConnected: Bool
    public var isCaught: Bool
    public var hasLocation: Bool
    public var lastLocation: Coordinate?

    private enum CodingKeys: String, CodingKey {
        case id, name, role, isHost, isConnected, isCaught, hasLocation, lastLocation
    }

    public init(
        id: String,
        name: String,
        role: PlayerRole,
        isHost: Bool = false,
        isConnected: Bool = true,
        isCaught: Bool = false,
        hasLocation: Bool = false,
        lastLocation: Coordinate? = nil
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.isHost = isHost
        self.isConnected = isConnected
        self.isCaught = isCaught
        self.hasLocation = hasLocation || lastLocation != nil
        self.lastLocation = lastLocation
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.role = try c.decode(PlayerRole.self, forKey: .role)
        self.isHost = try c.decode(Bool.self, forKey: .isHost)
        self.isConnected = try c.decode(Bool.self, forKey: .isConnected)
        self.isCaught = try c.decodeIfPresent(Bool.self, forKey: .isCaught) ?? false
        let decodedLoc = try c.decodeIfPresent(Coordinate.self, forKey: .lastLocation)
        self.lastLocation = decodedLoc
        self.hasLocation = try c.decodeIfPresent(Bool.self, forKey: .hasLocation) ?? (decodedLoc != nil)
    }
}

public struct PingRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var index: Int
    public var playerId: String?
    public var playerName: String?
    public var coordinate: Coordinate
    public var timestamp: Date
    public var isManual: Bool

    public init(
        id: String = UUID().uuidString,
        index: Int,
        playerId: String? = nil,
        playerName: String? = nil,
        coordinate: Coordinate,
        timestamp: Date,
        isManual: Bool = false
    ) {
        self.id = id
        self.index = index
        self.playerId = playerId
        self.playerName = playerName
        self.coordinate = coordinate
        self.timestamp = timestamp
        self.isManual = isManual
    }
}

public struct CatchRequest: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var hunterId: String
    public var hunterName: String
    public var targetFugitiveId: String?
    public var targetFugitiveName: String?
    public var requestedAt: Date
    public var distanceMeters: Double?
    public var note: String?

    public init(
        id: String = UUID().uuidString,
        hunterId: String,
        hunterName: String,
        targetFugitiveId: String? = nil,
        targetFugitiveName: String? = nil,
        requestedAt: Date,
        distanceMeters: Double? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.hunterId = hunterId
        self.hunterName = hunterName
        self.targetFugitiveId = targetFugitiveId
        self.targetFugitiveName = targetFugitiveName
        self.requestedAt = requestedAt
        self.distanceMeters = distanceMeters
        self.note = note
    }
}

public struct ChallengeRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var text: String
    public var issuedAt: Date
    public var completedByName: String?
    public var completedAt: Date?

    public init(
        id: String = UUID().uuidString,
        text: String,
        issuedAt: Date,
        completedByName: String? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.text = text
        self.issuedAt = issuedAt
        self.completedByName = completedByName
        self.completedAt = completedAt
    }
}

public struct GameEvent: Codable, Sendable, Equatable, Identifiable {
    public enum EventKind: String, Codable, Sendable, Equatable {
        case system
        case ping
        case challenge
        case catchRequested
        case catchRejected
        case caught
        case phaseChanged
    }

    public var id: String
    public var timestamp: Date
    public var kind: EventKind
    public var message: String

    public init(
        id: String = UUID().uuidString,
        timestamp: Date,
        kind: EventKind,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.message = message
    }
}

public struct GameAlert: Codable, Sendable, Equatable, Identifiable {
    public enum Severity: String, Codable, Sendable, Equatable {
        case info
        case warning
        case urgent
        case success
    }

    public var id: String
    public var title: String
    public var body: String
    public var severity: Severity
    public var timestamp: Date

    public init(
        id: String = UUID().uuidString,
        title: String,
        body: String,
        severity: Severity = .info,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.severity = severity
        self.timestamp = timestamp
    }
}

public struct GameSessionState: Codable, Sendable, Equatable {
    public var roomCode: String
    public var phase: GamePhase
    public var settings: GameSettings
    public var players: [Player]
    public var pings: [PingRecord]
    public var pendingCatch: CatchRequest?
    public var activeChallenge: ChallengeRecord?
    public var events: [GameEvent]
    public var startedAt: Date?
    public var headStartEndsAt: Date?
    public var gameEndsAt: Date?
    public var nextPingAt: Date?
    public var winner: GameWinner?
    public var endReason: GameEndReason?
    public var finishedAt: Date?

    public init(
        roomCode: String,
        phase: GamePhase = .lobby,
        settings: GameSettings = .stukTVDefault,
        players: [Player] = [],
        pings: [PingRecord] = [],
        pendingCatch: CatchRequest? = nil,
        activeChallenge: ChallengeRecord? = nil,
        events: [GameEvent] = [],
        startedAt: Date? = nil,
        headStartEndsAt: Date? = nil,
        gameEndsAt: Date? = nil,
        nextPingAt: Date? = nil,
        winner: GameWinner? = nil,
        endReason: GameEndReason? = nil,
        finishedAt: Date? = nil
    ) {
        self.roomCode = roomCode
        self.phase = phase
        self.settings = settings
        self.players = players
        self.pings = pings
        self.pendingCatch = pendingCatch
        self.activeChallenge = activeChallenge
        self.events = events
        self.startedAt = startedAt
        self.headStartEndsAt = headStartEndsAt
        self.gameEndsAt = gameEndsAt
        self.nextPingAt = nextPingAt
        self.winner = winner
        self.endReason = endReason
        self.finishedAt = finishedAt
    }

    public var fugitives: [Player] {
        players.filter { $0.role == .fugitive }
    }

    public var uncaughtFugitives: [Player] {
        players.filter { $0.role == .fugitive && !$0.isCaught }
    }

    public var fugitive: Player? {
        uncaughtFugitives.first ?? fugitives.first
    }

    public var hunters: [Player] {
        players.filter { $0.role == .hunter }
    }

    public var latestPing: PingRecord? {
        pings.last
    }

    public func latestPing(for playerId: String) -> PingRecord? {
        pings.last(where: { $0.playerId == playerId })
    }

    public func remainingHeadStart(at now: Date) -> TimeInterval {
        guard let headStartEndsAt else { return 0 }
        return max(0, headStartEndsAt.timeIntervalSince(now))
    }

    public func remainingGameTime(at now: Date) -> TimeInterval {
        guard let gameEndsAt else { return TimeInterval(settings.gameDurationSeconds) }
        return max(0, gameEndsAt.timeIntervalSince(now))
    }

    public func remainingUntilNextPing(at now: Date) -> TimeInterval {
        guard let nextPingAt else { return 0 }
        return max(0, nextPingAt.timeIntervalSince(now))
    }

    public var totalFugitivePingDistanceMeters: Double {
        let grouped = Dictionary(grouping: pings, by: { $0.playerId ?? "default" })
        var total = 0.0
        for group in grouped.values where group.count >= 2 {
            let sorted = group.sorted { $0.timestamp < $1.timestamp }
            for idx in 1..<sorted.count {
                total += GeoMath.distanceMeters(from: sorted[idx - 1].coordinate, to: sorted[idx].coordinate)
            }
        }
        return total
    }

    /// Expanding tactical search circle around a ping representing possible travel distance.
    public func searchRadiusMeters(for ping: PingRecord, at now: Date) -> Double {
        let elapsed = max(0, now.timeIntervalSince(ping.timestamp))
        let baseRadius = max(35.0, ping.coordinate.accuracyMeters ?? 25.0)
        return min(1500.0, baseRadius + elapsed * 1.4)
    }

    /// Expanding tactical search circle around the latest ping representing possible travel distance.
    public func searchRadiusMeters(at now: Date) -> Double {
        guard let latestPing else { return max(35.0, Double(settings.catchRadiusMeters)) }
        return searchRadiusMeters(for: latestPing, at: now)
    }

    public func elapsedDuration(at now: Date) -> TimeInterval {
        guard let startedAt else { return 0 }
        let end = finishedAt ?? now
        return max(0, end.timeIntervalSince(startedAt))
    }
}
