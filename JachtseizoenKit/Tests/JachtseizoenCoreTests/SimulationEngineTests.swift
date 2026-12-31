import Testing
import Foundation
@testable import JachtseizoenCore

@Suite("SimulationEngine")
struct SimulationEngineTests {
    @Test("Simulatie verplaatst vluchteling, maakt pings en stuurt jagers")
    func simulationAdvancesCorrectly() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let engine = GameEngine()
        var sim = SimulationEngine(startClock: start)

        var state = engine.createSession(
            roomCode: "SIM001",
            hostId: "local",
            hostName: "Jij",
            settings: GameSettings(gameDurationSeconds: 600, headStartSeconds: 20, pingIntervalSeconds: 20),
            now: start
        )
        engine.join(state: &state, playerId: "ai-fug", playerName: "Max", preferredRole: .fugitive, now: start)
        sim.setupPositions(for: state)

        let initialFugPos = sim.fugitiveLocation
        engine.startGame(state: &state, at: start, fugitiveLiveLocation: initialFugPos)
        #expect(state.phase == .headStart)

        // Advance past headStart
        _ = sim.advance(state: &state, deltaSeconds: 25, localPlayerId: "local", engine: engine)
        #expect(state.phase == .hunting)
        #expect(state.pings.count == 1)
        #expect(GeoMath.distanceMeters(from: initialFugPos, to: sim.fugitiveLocation) > 30)

        let initialHunterPos = sim.hunterLocations["local"]!
        // Advance another 25s -> should emit ping #2 and move hunter closer to ping #1
        _ = sim.advance(state: &state, deltaSeconds: 25, localPlayerId: "local", engine: engine)
        #expect(state.pings.count == 2)
        let movedHunterPos = sim.hunterLocations["local"]!
        #expect(GeoMath.distanceMeters(from: initialHunterPos, to: movedHunterPos) > 10)
    }
}
