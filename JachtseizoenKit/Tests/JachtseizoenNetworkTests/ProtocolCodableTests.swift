import Testing
import Foundation
@testable import JachtseizoenCore
@testable import JachtseizoenNetwork

@Suite("Protocol & LocalSimulatedTransport")
struct ProtocolCodableTests {
    @Test("ClientMessage JSON komt overeen met Node.js serverformaat")
    func clientMessageRoundTrip() throws {
        let messages: [ClientMessage] = [
            .createRoom(playerName: "Bram", settings: GamePreset.demoSneltest.settings),
            .joinRoom(roomCode: "ABC123", playerName: "Lisa", playerId: nil),
            .assignRole(targetPlayerId: "p2", role: .fugitive),
            .startGame(allowSinglePlayer: false),
            .updateLocation(coordinate: Coordinate(latitude: 52.0907, longitude: 5.1214, accuracyMeters: 7)),
            .triggerManualPing,
            .requestCatch(note: "Bij de Dom!", location: Coordinate(latitude: 52.0908, longitude: 5.1215)),
            .respondCatch(accept: true, forceByHost: false),
            .endGame,
            .leaveRoom
        ]

        let decoder = ProtocolCodec.makeDecoder()
        for message in messages {
            let encoded = try ProtocolCodec.encode(message)
            let decoded = try decoder.decode(ClientMessage.self, from: Data(encoded.utf8))
            #expect(decoded == message)
        }
    }

    @Test("ServerMessage decodeert milliseconden-timestamps van Node.js")
    func serverMessageEpochMilliseconds() throws {
        let json = """
        {
          "type": "stateSync",
          "fugitiveLiveLocation": null,
          "state": {
            "roomCode": "JCHT26",
            "phase": "hunting",
            "settings": {
              "gameDurationSeconds": 14400,
              "headStartSeconds": 1200,
              "pingIntervalSeconds": 600,
              "catchRadiusMeters": 50,
              "maxVehicleMinutes": 20,
              "showHuntersToFugitive": false,
              "preset": "stukTVKlassiek"
            },
            "players": [
              {
                "id": "p1",
                "name": "Bram",
                "role": "hunter",
                "isHost": true,
                "isConnected": true,
                "lastLocation": null
              }
            ],
            "pings": [
              {
                "id": "ping-1",
                "index": 1,
                "coordinate": {
                  "latitude": 52.0907,
                  "longitude": 5.1214,
                  "accuracyMeters": 8,
                  "timestamp": 1700000000000
                },
                "timestamp": 1700000000000,
                "isManual": false
              }
            ],
            "pendingCatch": null,
            "events": [
              {
                "id": "e1",
                "timestamp": 1700000000000,
                "kind": "ping",
                "message": "Nieuwe GPS-ping #1 ontvangen!"
              }
            ],
            "startedAt": 1699998800000,
            "headStartEndsAt": 1700000000000,
            "gameEndsAt": 1700013200000,
            "nextPingAt": 1700000600000,
            "winner": null,
            "endReason": null,
            "finishedAt": null
          }
        }
        """

        let decoded = try ProtocolCodec.decodeServerMessage(from: json)
        guard case .stateSync(let state, let fugLive) = decoded else {
            Issue.record("Verwachtte stateSync")
            return
        }
        #expect(fugLive == nil)
        #expect(state.roomCode == "JCHT26")
        #expect(state.phase == .hunting)
        #expect(state.pings.count == 1)
        #expect(Int(state.pings[0].timestamp.timeIntervalSince1970) == 1_700_000_000)
    }

    @Test("LocalSimulatedTransport doorloopt lobby -> start -> handmatige ping")
    func localSimulatedTransportLifecycle() async throws {
        let transport = LocalSimulatedTransport(localRole: .hunter, preset: .demoSneltest)
        try await transport.connect()
        try await transport.send(.createRoom(playerName: "Tester", settings: GameSettings(gameDurationSeconds: 300, headStartSeconds: 0, pingIntervalSeconds: 60)))

        var iterator = transport.events.makeAsyncIterator()
        var sawWelcome = false
        var sawLobby = false
        var sawHuntingWithPing = false

        // Expect connected + welcome + lobby state
        for _ in 0..<6 {
            guard let event = await iterator.next() else { break }
            switch event {
            case .welcome(let playerId, let roomCode):
                sawWelcome = true
                #expect(!playerId.isEmpty)
                #expect(roomCode == "SIMUL1")
            case .stateUpdated(let state, _):
                if state.phase == .lobby {
                    sawLobby = true
                    break
                }
            default:
                continue
            }
            if sawWelcome && sawLobby { break }
        }

        #expect(sawWelcome)
        #expect(sawLobby)

        try await transport.send(.startGame(allowSinglePlayer: false))
        for _ in 0..<6 {
            guard let event = await iterator.next() else { break }
            if case .stateUpdated(let state, let fugLive) = event, state.phase == .hunting {
                sawHuntingWithPing = !state.pings.isEmpty
                // Strict privacy: hunter MUST NOT receive fugitiveLiveLocation
                #expect(fugLive == nil)
                #expect(state.fugitive?.lastLocation == nil)
                break
            }
        }
        #expect(sawHuntingWithPing)

        await transport.disconnect()
    }

    @Test("Custom GameSettings met preset: nil en ServerMessage preset: null decoderen foutloos")
    func customSettingsNilPresetCodable() throws {
        let custom = GameSettings(
            gameDurationSeconds: 2400,
            headStartSeconds: 180,
            pingIntervalSeconds: 90,
            catchRadiusMeters: 40,
            maxVehicleMinutes: 15,
            showHuntersToFugitive: true,
            preset: nil
        )
        let encoded = try ProtocolCodec.encode(.updateSettings(settings: custom))
        let decoded = try ProtocolCodec.makeDecoder().decode(ClientMessage.self, from: Data(encoded.utf8))
        #expect(decoded == .updateSettings(settings: custom))

        let serverJSON = """
        {
          "type": "stateSync",
          "fugitiveLiveLocation": null,
          "state": {
            "roomCode": "CUST01",
            "phase": "lobby",
            "settings": {
              "gameDurationSeconds": 2400,
              "headStartSeconds": 180,
              "pingIntervalSeconds": 90,
              "catchRadiusMeters": 40,
              "maxVehicleMinutes": 15,
              "showHuntersToFugitive": true,
              "preset": null
            },
            "players": [],
            "pings": [],
            "pendingCatch": null,
            "events": [],
            "startedAt": null,
            "headStartEndsAt": null,
            "gameEndsAt": null,
            "nextPingAt": null,
            "winner": null,
            "endReason": null,
            "finishedAt": null
          }
        }
        """
        let serverMsg = try ProtocolCodec.decodeServerMessage(from: serverJSON)
        guard case .stateSync(let state, _) = serverMsg else {
            Issue.record("Verwachtte stateSync")
            return
        }
        #expect(state.settings.preset == nil)
        #expect(state.settings.showHuntersToFugitive == true)
    }

    @Test("catchRadiusMeters 0 (Tikken) codeert/decodeert en past spelregels aan")
    func tagOnlyCatchSettingsAndRules() throws {
        let tagOnly = GameSettings(catchRadiusMeters: 0, preset: nil)
        #expect(tagOnly.isTagOnlyCatch)
        #expect(tagOnly.catchRadiusDisplayText == "Tikken")

        let encoded = try ProtocolCodec.encode(.updateSettings(settings: tagOnly))
        let decoded = try ProtocolCodec.makeDecoder().decode(ClientMessage.self, from: Data(encoded.utf8))
        #expect(decoded == .updateSettings(settings: tagOnly))

        let sections = RulesCatalog.sections(for: tagOnly)
        let catchSection = sections.first { $0.id == "vangst" }
        #expect(catchSection?.summary.contains("fysiek aantikt") == true)

        let session = GameSessionState(roomCode: "TAG001", settings: tagOnly)
        #expect(session.searchRadiusMeters(at: Date()) >= 35.0)
    }
}
