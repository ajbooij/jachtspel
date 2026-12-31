import Foundation
import JachtseizoenCore
import JachtseizoenNetwork

struct RunnerFailure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw RunnerFailure(description: message)
    }
}

func runCoreChecks() throws {
    let engine = GameEngine()
    let base = Date(timeIntervalSince1970: 1_700_000_000)

    // 1. Single fugitive invariant
    var state = engine.createSession(roomCode: "RUN001", hostId: "h1", hostName: "Bram", now: base)
    engine.join(state: &state, playerId: "p2", playerName: "Lisa", now: base)
    engine.join(state: &state, playerId: "p3", playerName: "Daan", now: base)
    engine.assignRole(state: &state, playerId: "p3", role: .fugitive, now: base)
    try expect(state.players.filter { $0.role == .fugitive }.count == 1, "Precies 1 vluchteling vereist")
    try expect(state.fugitive?.id == "p3", "p3 moet vluchteling zijn")
    print("✓ Single-fugitive invariant")

    // 2. HeadStart -> hunting + automatic ping #1
    var timed = engine.createSession(
        roomCode: "RUN002",
        hostId: "h1",
        hostName: "Jager",
        settings: GameSettings(gameDurationSeconds: 600, headStartSeconds: 30, pingIntervalSeconds: 20),
        now: base
    )
    engine.join(state: &timed, playerId: "f1", playerName: "Vlucht", preferredRole: .fugitive, now: base)
    let loc1 = Coordinate(latitude: 52.0894, longitude: 5.1102, accuracyMeters: 6)
    engine.startGame(state: &timed, at: base, fugitiveLiveLocation: loc1)
    try expect(timed.phase == .headStart && timed.pings.isEmpty, "Geen pings tijdens voorsprong")
    _ = engine.tick(state: &timed, at: base.addingTimeInterval(30), fugitiveLiveLocation: loc1)
    try expect(timed.phase == .hunting && timed.pings.count == 1, "Auto-ping #1 na voorsprong")
    print("✓ HeadStart -> Hunting & auto-ping")

    // 3. Privacy filtering
    let hunterView = engine.filteredState(state: timed, forViewerId: "h1", fugitiveLiveLocation: loc1)
    try expect(hunterView.fugitive?.lastLocation == nil, "Jager mag live locatie vluchteling niet zien")
    print("✓ Strict privacy filtering")

    // 4. SimulationEngine check
    var sim = SimulationEngine(startClock: base)
    var simState = engine.createSession(
        roomCode: "SIM001",
        hostId: "local",
        hostName: "Tester",
        settings: GameSettings(gameDurationSeconds: 300, headStartSeconds: 10, pingIntervalSeconds: 20),
        now: base
    )
    engine.join(state: &simState, playerId: "ai-fug", playerName: "Max", preferredRole: .fugitive, now: base)
    sim.setupPositions(for: simState)
    engine.startGame(state: &simState, at: base, fugitiveLiveLocation: sim.fugitiveLocation)
    _ = sim.advance(state: &simState, deltaSeconds: 15, localPlayerId: "local", engine: engine)
    try expect(simState.phase == .hunting && simState.pings.count == 1, "Simulatie moet ping #1 genereren")
    print("✓ SimulationEngine advancement")

    // 5. GeoMath sanity
    let dist = GeoMath.distanceMeters(
        from: Coordinate(latitude: 52.0894, longitude: 5.1102),
        to: Coordinate(latitude: 52.0907, longitude: 5.1214)
    )
    try expect(dist > 700 && dist < 900, "Haversine Utrecht Centraal -> Domtoren klopt niet: \(dist)")
    print("✓ GeoMath Haversine & formatting")
}

func runLocalTransportCheck() async throws {
    let transport = LocalSimulatedTransport(localRole: .hunter, preset: .demoSneltest)
    try await transport.connect()
    try await transport.send(.createRoom(
        playerName: "Runner",
        settings: GameSettings(gameDurationSeconds: 300, headStartSeconds: 0, pingIntervalSeconds: 30)
    ))

    var iterator = transport.events.makeAsyncIterator()
    var sawWelcome = false
    var sawLobby = false
    while let event = await iterator.next() {
        switch event {
        case .welcome(_, let code):
            sawWelcome = (code == "SIMUL1")
        case .stateUpdated(let state, _):
            if state.phase == .lobby {
                sawLobby = true
            }
        default:
            break
        }
        if sawWelcome && sawLobby { break }
    }
    try expect(sawWelcome && sawLobby, "LocalSimulatedTransport gaf geen welcome + lobby")

    try await transport.send(.startGame(allowSinglePlayer: false))
    var sawHuntingPing = false
    while let event = await iterator.next() {
        if case .stateUpdated(let state, let fugLive) = event, state.phase == .hunting {
            try expect(fugLive == nil, "LocalSimulatedTransport lekte live locatie naar jager")
            sawHuntingPing = !state.pings.isEmpty
            break
        }
    }
    await transport.disconnect()
    try expect(sawHuntingPing, "Geen ping bij directe start in simulatie")
    print("✓ LocalSimulatedTransport lifecycle & privacy")
}

func waitForEvent(
    _ iterator: inout AsyncStream<TransportEvent>.AsyncIterator,
    matching predicate: (TransportEvent) -> Bool,
    timeoutDescription: String
) async throws -> TransportEvent {
    while let event = await iterator.next() {
        if case .error(let msg) = event {
            throw RunnerFailure(description: "Serverfout ontvangen (\(timeoutDescription)): \(msg)")
        }
        if predicate(event) {
            return event
        }
    }
    throw RunnerFailure(description: "Stream gestopt tijdens wachten op: \(timeoutDescription)")
}

func runLiveServerInteropCheck(urlString: String) async throws {
    guard let url = URL(string: urlString) else {
        throw RunnerFailure(description: "Ongeldige server-URL: \(urlString)")
    }

    let host = WebSocketGameTransport(url: url)
    let guest = WebSocketGameTransport(url: url)

    let timeoutTask = Task {
        try? await Task.sleep(for: .seconds(8))
        await host.disconnect()
        await guest.disconnect()
    }
    defer { timeoutTask.cancel() }

    var hostIt = host.events.makeAsyncIterator()
    var guestIt = guest.events.makeAsyncIterator()

    // 1. Host creates room (assigned hunter by default)
    try await host.connect()
    try await host.send(.createRoom(
        playerName: "SwiftHost",
        settings: GameSettings(
            gameDurationSeconds: 600,
            headStartSeconds: 0,
            pingIntervalSeconds: 60,
            catchRadiusMeters: 50,
            maxVehicleMinutes: 20,
            showHuntersToFugitive: false,
            preset: .demoSneltest
        )
    ))

    let welcomeEvent = try await waitForEvent(&hostIt, matching: {
        if case .welcome = $0 { return true }
        return false
    }, timeoutDescription: "host welcome")
    guard case .welcome(let hostId, let roomCode) = welcomeEvent else {
        throw RunnerFailure(description: "Ongeldig welcome-bericht van server")
    }
    try expect(!hostId.isEmpty && roomCode.count == 6, "Ongeldig roomCode/hostId")

    // 2. Guest joins room (auto-assigned fugitive)
    try await guest.connect()
    try await guest.send(.joinRoom(roomCode: roomCode, playerName: "SwiftGuest", playerId: nil))

    let guestWelcome = try await waitForEvent(&guestIt, matching: {
        if case .welcome = $0 { return true }
        return false
    }, timeoutDescription: "guest welcome")
    guard case .welcome(let guestId, let guestRoom) = guestWelcome else {
        throw RunnerFailure(description: "Ongeldig guest welcome-bericht")
    }
    try expect(guestRoom == roomCode && !guestId.isEmpty, "Guest room mismatch")

    _ = try await waitForEvent(&hostIt, matching: {
        if case .stateUpdated(let state, _) = $0 {
            return state.players.count == 2
        }
        return false
    }, timeoutDescription: "host sees 2 players")

    // 3. Host starts game with headStart=0 and NO fugitive location yet
    try await host.send(.startGame(allowSinglePlayer: false))
    _ = try await waitForEvent(&hostIt, matching: {
        if case .stateUpdated(let state, _) = $0 {
            return state.phase == .hunting
        }
        return false
    }, timeoutDescription: "host hunting start")
    _ = try await waitForEvent(&guestIt, matching: {
        if case .stateUpdated(let state, _) = $0 {
            return state.phase == .hunting
        }
        return false
    }, timeoutDescription: "guest hunting start")

    // 4. Fugitive sends late GPS fix -> hunter must receive Ping #1 immediately & NO fugitiveLiveLocation
    try await guest.send(.updateLocation(coordinate: Coordinate(latitude: 52.0907, longitude: 5.1214, accuracyMeters: 5)))
    let pingEvent = try await waitForEvent(&hostIt, matching: {
        if case .stateUpdated(let state, _) = $0 {
            return state.pings.count == 1
        }
        return false
    }, timeoutDescription: "host receives late-fix Ping #1")
    guard case .stateUpdated(let hunterState, let fugLiveForHunter) = pingEvent else {
        throw RunnerFailure(description: "Verwachtte stateUpdated bij Ping #1")
    }
    try expect(fugLiveForHunter == nil, "Privacy-lek: jager ontving fugitiveLiveLocation!")
    try expect(hunterState.fugitive?.lastLocation == nil, "Privacy-lek: jager zag lastLocation van vluchteling!")

    // 5. Hunter requests catch -> fugitive confirms -> game finishes with hunters winning
    try await host.send(.requestCatch(note: "Interop vangst!", location: Coordinate(latitude: 52.0908, longitude: 5.1215)))
    _ = try await waitForEvent(&guestIt, matching: {
        if case .stateUpdated(let state, _) = $0 {
            return state.pendingCatch != nil
        }
        return false
    }, timeoutDescription: "guest receives pendingCatch")

    try await guest.send(.respondCatch(accept: true, forceByHost: false))
    let finishEvent = try await waitForEvent(&hostIt, matching: {
        if case .stateUpdated(let state, _) = $0 {
            return state.phase == .finished
        }
        return false
    }, timeoutDescription: "host receives finished state")
    guard case .stateUpdated(let finalState, _) = finishEvent else {
        throw RunnerFailure(description: "Verwachtte finished state")
    }
    try expect(finalState.winner == .hunters && finalState.endReason == .caught, "Verkeerde winnaar/endReason")

    try await host.send(.leaveRoom)
    try await guest.send(.leaveRoom)
    await host.disconnect()
    await guest.disconnect()

    print("✓ Live 2-client Swift <-> Node.js WebSocket interop (kamer \(roomCode): lobby -> hunting -> auto-ping -> privacy -> vangst -> finished)")
}

@main
struct JachtseizoenTestRunnerMain {
    static func main() async {
        do {
            try runCoreChecks()
            try await runLocalTransportCheck()

            let args = CommandLine.arguments
            if let idx = args.firstIndex(of: "--server-url"), idx + 1 < args.count {
                try await runLiveServerInteropCheck(urlString: args[idx + 1])
            }

            print("\nAlle JachtseizoenTestRunner checks geslaagd!")
        } catch {
            fputs("✗ Test gefaald: \(error)\n", stderr)
            exit(1)
        }
    }
}
