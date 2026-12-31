import Foundation

public struct SimulationEngine: Sendable {
    /// Utrecht Centrum route: Centraal Station -> Vredenburg -> Neude -> Domplein -> Oudegracht -> Ledig Erf -> Wilhelminapark -> Griftpark
    public static let utrechtRoute: [Coordinate] = [
        Coordinate(latitude: 52.0894, longitude: 5.1102, accuracyMeters: 6), // Utrecht Centraal
        Coordinate(latitude: 52.0920, longitude: 5.1145, accuracyMeters: 8), // Vredenburg
        Coordinate(latitude: 52.0933, longitude: 5.1183, accuracyMeters: 7), // Neude
        Coordinate(latitude: 52.0907, longitude: 5.1214, accuracyMeters: 6), // Domplein
        Coordinate(latitude: 52.0858, longitude: 5.1219, accuracyMeters: 8), // Oudegracht Zuid
        Coordinate(latitude: 52.0819, longitude: 5.1243, accuracyMeters: 7), // Ledig Erf
        Coordinate(latitude: 52.0850, longitude: 5.1342, accuracyMeters: 9), // Oosterspoorbaan
        Coordinate(latitude: 52.0891, longitude: 5.1379, accuracyMeters: 8), // Wilhelminapark
        Coordinate(latitude: 52.0954, longitude: 5.1332, accuracyMeters: 7), // Wittevrouwen
        Coordinate(latitude: 52.0972, longitude: 5.1258, accuracyMeters: 6), // Griftpark
        Coordinate(latitude: 52.0947, longitude: 5.1165, accuracyMeters: 8)  // Janskerkhof / Drift (wraps smoothly back to Centraal)
    ]

    public private(set) var fugitiveRouteIndex: Int = 0
    public private(set) var fugitiveSegmentProgress: Double = 0.0
    public private(set) var fugitiveSpeedMetersPerSecond: Double = 2.6
    public private(set) var hunterSpeedMetersPerSecond: Double = 3.1
    public private(set) var fugitiveLocation: Coordinate
    public private(set) var hunterLocations: [String: Coordinate] = [:]
    public var simulatedClock: Date

    public init(startClock: Date = Date()) {
        self.simulatedClock = startClock
        self.fugitiveLocation = Self.utrechtRoute[0]
        self.fugitiveLocation.timestamp = startClock
    }

    public mutating func setupPositions(for state: GameSessionState) {
        fugitiveRouteIndex = 0
        fugitiveSegmentProgress = 0.0
        fugitiveLocation = Self.utrechtRoute[0]
        fugitiveLocation.timestamp = simulatedClock
        hunterLocations = [:]

        let startBase = Self.utrechtRoute[0]
        let offsets: [(Double, Double)] = [(-0.0005, -0.0006), (0.0004, -0.0008), (-0.0003, 0.0005)]
        for (idx, hunter) in state.hunters.enumerated() {
            let offset = offsets[idx % offsets.count]
            hunterLocations[hunter.id] = Coordinate(
                latitude: startBase.latitude + offset.0,
                longitude: startBase.longitude + offset.1,
                accuracyMeters: 6,
                timestamp: simulatedClock
            )
        }
    }

    /// Advances simulation by `deltaSeconds` of simulated game time.
    /// Returns updated coordinates without leaking fugitive location to hunters in filtered state.
    public mutating func advance(
        state: inout GameSessionState,
        deltaSeconds: TimeInterval,
        localPlayerId: String,
        engine: GameEngine = GameEngine()
    ) -> [GameAlert] {
        guard state.phase == .headStart || state.phase == .hunting else { return [] }
        let safeDelta = max(0, deltaSeconds)
        simulatedClock = simulatedClock.addingTimeInterval(safeDelta)

        // Move fugitive smoothly along Utrecht loop
        advanceFugitive(deltaSeconds: safeDelta)

        if let fugIdx = state.players.firstIndex(where: { $0.role == .fugitive }) {
            state.players[fugIdx].lastLocation = fugitiveLocation
        }

        // Only move AI hunters once headStart is over
        if state.phase == .hunting {
            advanceHunters(state: &state, deltaSeconds: safeDelta, localPlayerId: localPlayerId)
        } else {
            for idx in state.players.indices where state.players[idx].role == .hunter {
                if let loc = hunterLocations[state.players[idx].id] {
                    state.players[idx].lastLocation = loc
                }
            }
        }

        return engine.tick(state: &state, at: simulatedClock, fugitiveLiveLocation: fugitiveLocation)
    }

    public mutating func moveLocalPlayer(
        state: inout GameSessionState,
        playerId: String,
        to coordinate: Coordinate
    ) {
        var dated = coordinate
        dated.timestamp = simulatedClock
        if let idx = state.players.firstIndex(where: { $0.id == playerId }) {
            state.players[idx].lastLocation = dated
            if state.players[idx].role == .fugitive {
                fugitiveLocation = dated
            } else {
                hunterLocations[playerId] = dated
            }
        }
    }

    public mutating func pullHunterNearFugitive(state: inout GameSessionState, hunterId: String) {
        let near = GeoMath.move(from: fugitiveLocation, bearingDegrees: 45, distanceMeters: 18)
        var dated = near
        dated.timestamp = simulatedClock
        hunterLocations[hunterId] = dated
        if let idx = state.players.firstIndex(where: { $0.id == hunterId }) {
            state.players[idx].lastLocation = dated
        }
    }

    private mutating func advanceFugitive(deltaSeconds: TimeInterval) {
        var distanceLeft = fugitiveSpeedMetersPerSecond * deltaSeconds
        let route = Self.utrechtRoute
        guard route.count >= 2 else { return }

        while distanceLeft > 0 {
            let current = route[fugitiveRouteIndex]
            let nextIndex = (fugitiveRouteIndex + 1) % route.count
            let next = route[nextIndex]
            let segmentLength = max(1.0, GeoMath.distanceMeters(from: current, to: next))
            let remainingInSegment = segmentLength * (1.0 - fugitiveSegmentProgress)

            if distanceLeft < remainingInSegment {
                fugitiveSegmentProgress += distanceLeft / segmentLength
                distanceLeft = 0
            } else {
                distanceLeft -= remainingInSegment
                fugitiveRouteIndex = nextIndex
                fugitiveSegmentProgress = 0.0
            }
        }

        let start = route[fugitiveRouteIndex]
        let end = route[(fugitiveRouteIndex + 1) % route.count]
        var pos = GeoMath.interpolate(from: start, to: end, fraction: fugitiveSegmentProgress)
        pos.timestamp = simulatedClock
        fugitiveLocation = pos
    }

    private mutating func advanceHunters(
        state: inout GameSessionState,
        deltaSeconds: TimeInterval,
        localPlayerId: String
    ) {
        guard let targetPing = state.latestPing?.coordinate else {
            return
        }

        for idx in state.players.indices where state.players[idx].role == .hunter {
            let player = state.players[idx]
            let current = hunterLocations[player.id] ?? player.lastLocation ?? Self.utrechtRoute[0]

            // Give co-hunters slightly different target offset so they flank around the ping
            let flankBearing = Double((idx * 135) % 360)
            let flankTarget = player.id == localPlayerId
                ? targetPing
                : GeoMath.move(from: targetPing, bearingDegrees: flankBearing, distanceMeters: 45)

            let distance = GeoMath.distanceMeters(from: current, to: flankTarget)
            let maxStep = hunterSpeedMetersPerSecond * deltaSeconds

            let updated: Coordinate
            if distance <= max(10.0, maxStep) {
                // Patrol gently near ping
                let patrolBearing = (simulatedClock.timeIntervalSince1970 * 12 + Double(idx * 120))
                    .truncatingRemainder(dividingBy: 360.0)
                updated = GeoMath.move(from: flankTarget, bearingDegrees: patrolBearing, distanceMeters: 28)
            } else {
                let bearing = GeoMath.bearingDegrees(from: current, to: flankTarget)
                updated = GeoMath.move(from: current, bearingDegrees: bearing, distanceMeters: maxStep)
            }

            var dated = updated
            dated.timestamp = simulatedClock
            dated.accuracyMeters = 6
            hunterLocations[player.id] = dated
            state.players[idx].lastLocation = dated
        }
    }
}
