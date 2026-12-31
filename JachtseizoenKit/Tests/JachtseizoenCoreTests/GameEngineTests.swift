import Testing
import Foundation
@testable import JachtseizoenCore

@Suite("GameEngine & GeoMath")
struct GameEngineTests {
    let engine = GameEngine()
    let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Meerdere losse vluchtelingen met eigen pings en pas voorbij als iedereen gepakt is")
    func multipleSeparateFugitives() {
        var state = engine.createSession(
            roomCode: "MULTI1",
            hostId: "h1",
            hostName: "Bram",
            settings: GameSettings(gameDurationSeconds: 600, headStartSeconds: 0, pingIntervalSeconds: 60),
            now: baseDate
        )
        engine.join(state: &state, playerId: "p2", playerName: "Lisa", now: baseDate)
        engine.join(state: &state, playerId: "p3", playerName: "Daan", now: baseDate)

        // First joiner becomes fugitive automatically; assigning p3 keeps p2 as fugitive too
        #expect(state.players.first(where: { $0.id == "p2" })?.role == .fugitive)
        engine.assignRole(state: &state, playerId: "p3", role: .fugitive, now: baseDate)
        #expect(state.fugitives.count == 2)

        state.players[1].lastLocation = Coordinate(latitude: 52.090, longitude: 5.120)
        state.players[2].lastLocation = Coordinate(latitude: 52.095, longitude: 5.130)
        engine.startGame(state: &state, at: baseDate)
        #expect(state.pings.count == 2)

        // Catch p2 -> game continues until p3 is also caught
        engine.requestCatch(state: &state, hunterId: "h1", targetFugitiveId: "p2", at: baseDate.addingTimeInterval(10))
        engine.respondCatch(state: &state, accept: true, byPlayerId: "p3", at: baseDate.addingTimeInterval(11))
        #expect(state.pendingCatch != nil) // wrong fugitive ignored
        engine.respondCatch(state: &state, accept: true, byPlayerId: "p2", at: baseDate.addingTimeInterval(12))
        #expect(state.phase == .hunting)
        #expect(state.uncaughtFugitives.count == 1)

        engine.requestCatch(state: &state, hunterId: "h1", targetFugitiveId: "p3", at: baseDate.addingTimeInterval(20))
        engine.respondCatch(state: &state, accept: true, byPlayerId: "p3", at: baseDate.addingTimeInterval(22))
        #expect(state.phase == .finished)
        #expect(state.winner == .hunters)
    }

    @Test("Overgang van voorsprong naar jacht stuurt automatisch ping #1")
    func headStartTransitionAndPeriodicPings() {
        var state = engine.createSession(
            roomCode: "TEST01",
            hostId: "hunter1",
            hostName: "Jager",
            settings: GameSettings(gameDurationSeconds: 600, headStartSeconds: 30, pingIntervalSeconds: 20),
            now: baseDate
        )
        engine.join(state: &state, playerId: "fug1", playerName: "Vlucht", preferredRole: .fugitive, now: baseDate)

        let loc1 = Coordinate(latitude: 52.0894, longitude: 5.1102, accuracyMeters: 6)
        let loc2 = Coordinate(latitude: 52.0920, longitude: 5.1145, accuracyMeters: 6)

        engine.startGame(state: &state, at: baseDate, fugitiveLiveLocation: loc1)
        #expect(state.phase == .headStart)
        #expect(state.pings.isEmpty)

        // Halfway through headStart: still no pings
        let midAlerts = engine.tick(state: &state, at: baseDate.addingTimeInterval(15), fugitiveLiveLocation: loc1)
        #expect(midAlerts.isEmpty)
        #expect(state.phase == .headStart)
        #expect(state.pings.isEmpty)

        // End of headStart -> transitions to hunting and emits ping #1
        let startHuntAlerts = engine.tick(state: &state, at: baseDate.addingTimeInterval(30), fugitiveLiveLocation: loc1)
        #expect(state.phase == .hunting)
        #expect(state.pings.count == 1)
        #expect(state.pings[0].index == 1)
        #expect(state.pings[0].coordinate.latitude == loc1.latitude)
        #expect(!startHuntAlerts.isEmpty)

        // Next ping after 20s
        let ping2Alerts = engine.tick(state: &state, at: baseDate.addingTimeInterval(50), fugitiveLiveLocation: loc2)
        #expect(state.pings.count == 2)
        #expect(state.pings[1].index == 2)
        #expect(state.pings[1].coordinate.latitude == loc2.latitude)
        #expect(!ping2Alerts.isEmpty)
    }

    @Test("Privacyfilter verbergt live locatie van vluchteling voor jagers")
    func strictPrivacyFilter() {
        var state = engine.createSession(
            roomCode: "PRIV01",
            hostId: "h1",
            hostName: "Jager",
            settings: GameSettings(showHuntersToFugitive: false),
            now: baseDate
        )
        engine.join(state: &state, playerId: "f1", playerName: "Vlucht", preferredRole: .fugitive, now: baseDate)

        let fugLoc = Coordinate(latitude: 52.0907, longitude: 5.1214)
        let hunterLoc = Coordinate(latitude: 52.0894, longitude: 5.1102)
        state.players[0].lastLocation = hunterLoc
        state.players[1].lastLocation = fugLoc

        // Hunter MUST NOT see fugitive live location
        let hunterView = engine.filteredState(state: state, forViewerId: "h1", fugitiveLiveLocation: fugLoc)
        #expect(hunterView.fugitive?.lastLocation == nil)
        #expect(hunterView.players.first(where: { $0.id == "h1" })?.lastLocation == hunterLoc)

        // Fugitive sees self, NOT hunters when showHuntersToFugitive == false
        let fugView = engine.filteredState(state: state, forViewerId: "f1", fugitiveLiveLocation: fugLoc)
        #expect(fugView.fugitive?.lastLocation == fugLoc)
        #expect(fugView.players.first(where: { $0.id == "h1" })?.lastLocation == nil)

        // When showHuntersToFugitive == true, fugitive DOES see hunters
        state.settings.showHuntersToFugitive = true
        let fugViewVisible = engine.filteredState(state: state, forViewerId: "f1", fugitiveLiveLocation: fugLoc)
        #expect(fugViewVisible.players.first(where: { $0.id == "h1" })?.lastLocation == hunterLoc)
    }

    @Test("Vangst afwijzen gaat door, bevestigen laat jagers winnen")
    func catchVerificationFlow() {
        var state = engine.createSession(
            roomCode: "CATCH1",
            hostId: "h1",
            hostName: "Jager",
            settings: GameSettings(gameDurationSeconds: 600, headStartSeconds: 0, pingIntervalSeconds: 60),
            now: baseDate
        )
        engine.join(state: &state, playerId: "f1", playerName: "Vlucht", preferredRole: .fugitive, now: baseDate)
        engine.startGame(state: &state, at: baseDate, fugitiveLiveLocation: Coordinate(latitude: 52.0907, longitude: 5.1214))

        // Request catch -> reject
        engine.requestCatch(state: &state, hunterId: "h1", note: "Bij de Dom!", at: baseDate.addingTimeInterval(10))
        #expect(state.pendingCatch != nil)
        engine.respondCatch(state: &state, accept: false, byPlayerId: "f1", at: baseDate.addingTimeInterval(12))
        #expect(state.pendingCatch == nil)
        #expect(state.phase == .hunting)

        // Request catch -> confirm
        engine.requestCatch(state: &state, hunterId: "h1", note: "Gepakt!", at: baseDate.addingTimeInterval(20))
        engine.respondCatch(state: &state, accept: true, byPlayerId: "f1", at: baseDate.addingTimeInterval(22))
        #expect(state.phase == .finished)
        #expect(state.winner == .hunters)
        #expect(state.endReason == .caught)
    }

    @Test("Tijd om laat vluchteling winnen")
    func timeExpirationFugitiveWins() {
        var state = engine.createSession(
            roomCode: "TIME01",
            hostId: "h1",
            hostName: "Jager",
            settings: GameSettings(gameDurationSeconds: 120, headStartSeconds: 0, pingIntervalSeconds: 60),
            now: baseDate
        )
        engine.join(state: &state, playerId: "f1", playerName: "Vlucht", preferredRole: .fugitive, now: baseDate)
        engine.startGame(state: &state, at: baseDate)

        _ = engine.tick(state: &state, at: baseDate.addingTimeInterval(121))
        #expect(state.phase == .finished)
        #expect(state.winner == .fugitive)
        #expect(state.endReason == .timeExpired)
    }

    @Test("GeoMath afstanden, kompas en tijdweergave")
    func geoMathHelpers() {
        let centraal = Coordinate(latitude: 52.0894, longitude: 5.1102)
        let domtoren = Coordinate(latitude: 52.0907, longitude: 5.1214)

        let distance = GeoMath.distanceMeters(from: centraal, to: domtoren)
        #expect(distance > 700 && distance < 900)

        let bearing = GeoMath.bearingDegrees(from: centraal, to: domtoren)
        let dir = GeoMath.compassDirectionDutch(degrees: bearing)
        #expect(dir == "O" || dir == "NO")

        #expect(GeoMath.formatDistanceDutch(320) == "320 m")
        #expect(GeoMath.formatDistanceDutch(2430) == "2,4 km")
        #expect(GeoMath.formatDuration(65) == "01:05")
        #expect(GeoMath.formatDuration(3665) == "01:01:05")
    }

    @Test("Eva's regels preset zet 2u, 2m voorsprong, 5m ping en random opdrachten aan")
    func evasRegelsPresetAndChallenges() {
        let evas = GamePreset.evasRegels.settings
        #expect(evas.gameDurationSeconds == 7200)
        #expect(evas.headStartSeconds == 120)
        #expect(evas.pingIntervalSeconds == 300)
        #expect(evas.randomChallengesEnabled == true)

        var state = engine.createSession(
            roomCode: "EVA001",
            hostId: "h1",
            hostName: "Eva",
            settings: evas,
            now: baseDate
        )
        engine.join(state: &state, playerId: "f1", playerName: "Vlucht", preferredRole: .fugitive, now: baseDate)
        engine.startGame(state: &state, at: baseDate, fugitiveLiveLocation: Coordinate(latitude: 52.0907, longitude: 5.1214))
        #expect(state.phase == .headStart)
        #expect(state.activeChallenge == nil)

        // End of 2m headStart -> emits Ping #1 AND automatic random challenge
        _ = engine.tick(state: &state, at: baseDate.addingTimeInterval(120), fugitiveLiveLocation: Coordinate(latitude: 52.0907, longitude: 5.1214))
        #expect(state.phase == .hunting)
        #expect(state.pings.count == 1)
        #expect(state.activeChallenge != nil)
        #expect(state.activeChallenge?.text.contains("HEEL HARD") == true)

        _ = engine.completeChallenge(state: &state, byPlayerId: "f1", at: baseDate.addingTimeInterval(130))
        #expect(state.activeChallenge?.completedByName == "Vlucht")
        #expect(state.activeChallenge?.completedAt != nil)
    }
}
