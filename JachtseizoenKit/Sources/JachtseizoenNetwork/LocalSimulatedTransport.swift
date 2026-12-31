import Foundation
import JachtseizoenCore

public actor LocalSimulatedTransport: GameTransport {
    public nonisolated let events: AsyncStream<TransportEvent>

    private let continuation: AsyncStream<TransportEvent>.Continuation
    private let engine = GameEngine()
    private var simulation = SimulationEngine()
    private var state: GameSessionState?
    private var localPlayerId: String = "sim-local"
    private var simulationSpeed: Double = 10.0
    private var loopTask: Task<Void, Never>?
    private var isConnected = false
    private let preferredLocalRole: PlayerRole
    private let initialPreset: GamePreset

    public init(localRole: PlayerRole = .hunter, preset: GamePreset = .demoSneltest) {
        self.preferredLocalRole = localRole
        self.initialPreset = preset
        let (stream, cont) = AsyncStream.makeStream(of: TransportEvent.self)
        self.events = stream
        self.continuation = cont
    }

    public func currentSimulatedClock() -> Date {
        simulation.simulatedClock
    }

    public func setSimulationSpeed(_ speed: Double) {
        simulationSpeed = max(1.0, min(60.0, speed))
    }

    public func simulateCatchProximity() {
        guard var current = state, current.phase == .hunting else { return }
        if let localHunter = current.players.first(where: { $0.id == localPlayerId && $0.role == .hunter }) {
            simulation.pullHunterNearFugitive(state: &current, hunterId: localHunter.id)
            state = current
            continuation.yield(.alert(GameAlert(
                title: "In vangstbereik!",
                body: "Je staat nu op 18 m van de vluchteling — tik op 'Vangst' om de vangst te melden.",
                severity: .warning,
                timestamp: simulation.simulatedClock
            )))
            emitState()
        } else if let aiHunter = current.hunters.first {
            simulation.pullHunterNearFugitive(state: &current, hunterId: aiHunter.id)
            let alert = engine.requestCatch(
                state: &current,
                hunterId: aiHunter.id,
                hunterLocation: simulation.hunterLocations[aiHunter.id],
                fugitiveLiveLocation: simulation.fugitiveLocation,
                note: "Gepakt op de Gracht!",
                at: simulation.simulatedClock
            )
            state = current
            if let alert {
                continuation.yield(.alert(alert))
            }
            emitState()
        }
    }

    public func connect() async throws {
        isConnected = true
        continuation.yield(.connected)
    }

    public func disconnect() async {
        isConnected = false
        loopTask?.cancel()
        loopTask = nil
        continuation.yield(.disconnected(nil))
    }

    public func send(_ message: ClientMessage) async throws {
        let now = simulation.simulatedClock

        switch message {
        case .createRoom(let playerName, let customSettings):
            let settings = customSettings ?? initialPreset.settings
            var session = engine.createSession(
                roomCode: "SIMUL1",
                hostId: localPlayerId,
                hostName: playerName,
                settings: settings,
                now: now
            )

            // Add realistic Dutch AI players for instant solo testing
            if preferredLocalRole == .hunter {
                engine.join(state: &session, playerId: "ai-fugitive", playerName: "Max (Vluchteling)", preferredRole: .fugitive, now: now)
                engine.join(state: &session, playerId: "ai-hunter-1", playerName: "Sanne (AI)", preferredRole: .hunter, now: now)
            } else {
                engine.assignRole(state: &session, playerId: localPlayerId, role: .fugitive, now: now)
                engine.join(state: &session, playerId: "ai-hunter-1", playerName: "Sanne (AI)", preferredRole: .hunter, now: now)
                engine.join(state: &session, playerId: "ai-hunter-2", playerName: "Daan (AI)", preferredRole: .hunter, now: now)
            }

            simulation.setupPositions(for: session)
            state = session
            continuation.yield(.welcome(playerId: localPlayerId, roomCode: session.roomCode))
            emitState()

        case .joinRoom(_, let playerName, _):
            try await send(.createRoom(playerName: playerName, settings: initialPreset.settings))

        case .updateSettings(let settings):
            guard var current = state else { return }
            engine.updateSettings(state: &current, settings: settings, now: now)
            state = current
            emitState()

        case .assignRole(let targetPlayerId, let role):
            guard var current = state else { return }
            engine.assignRole(state: &current, playerId: targetPlayerId, role: role, now: now)
            simulation.setupPositions(for: current)
            state = current
            emitState()

        case .startGame:
            guard var current = state else { return }
            simulation.setupPositions(for: current)
            let alerts = engine.startGame(
                state: &current,
                at: simulation.simulatedClock,
                fugitiveLiveLocation: simulation.fugitiveLocation
            )
            state = current
            for alert in alerts {
                continuation.yield(.alert(alert))
            }
            emitState()
            startLoop()

        case .updateLocation(let coordinate):
            guard var current = state else { return }
            simulation.moveLocalPlayer(state: &current, playerId: localPlayerId, to: coordinate)
            state = current
            emitState()

        case .triggerManualPing:
            guard var current = state else { return }
            if let alert = engine.triggerManualPing(
                state: &current,
                at: simulation.simulatedClock,
                fugitiveLiveLocation: simulation.fugitiveLocation
            ) {
                state = current
                continuation.yield(.alert(alert))
                emitState()
            } else {
                continuation.yield(.error("Handmatige ping kan alleen tijdens de jachtfase."))
            }

        case .triggerChallenge:
            guard var current = state else { return }
            if let alert = engine.triggerChallenge(state: &current, at: simulation.simulatedClock) {
                state = current
                continuation.yield(.alert(alert))
                emitState()
            }

        case .completeChallenge:
            guard var current = state else { return }
            if let alert = engine.completeChallenge(state: &current, byPlayerId: localPlayerId, at: simulation.simulatedClock) {
                state = current
                continuation.yield(.alert(alert))
                emitState()
            }

        case .requestCatch(let note, let location, let targetFugitiveId):
            guard var current = state else { return }
            guard let alert = engine.requestCatch(
                state: &current,
                hunterId: localPlayerId,
                hunterLocation: location ?? simulation.hunterLocations[localPlayerId],
                fugitiveLiveLocation: simulation.fugitiveLocation,
                targetFugitiveId: targetFugitiveId,
                note: note,
                at: simulation.simulatedClock
            ) else {
                continuation.yield(.error("Kan nu geen vangst melden."))
                return
            }
            state = current
            continuation.yield(.alert(alert))
            emitState()

            // In simulation mode, if the fugitive is an AI bot, auto-respond realistically after 1.5s
            if let fug = current.fugitive, fug.id.hasPrefix("ai-") {
                let fugId = fug.id
                let distance = current.pendingCatch?.distanceMeters ?? 0
                let radius = Double(current.settings.catchRadiusMeters)
                Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(1500))
                    await self?.autoRespondAICatch(fugitiveId: fugId, shouldAccept: distance <= max(radius, 300) || note?.isEmpty == false)
                }
            }

        case .respondCatch(let accept, let forceByHost):
            guard var current = state else { return }
            if let alert = engine.respondCatch(
                state: &current,
                accept: accept,
                byPlayerId: localPlayerId,
                forceByHost: forceByHost,
                at: simulation.simulatedClock
            ) {
                state = current
                continuation.yield(.alert(alert))
                emitState()
                if current.phase == .finished {
                    stopLoop()
                }
            }

        case .endGame:
            guard var current = state else { return }
            let alert = engine.endGame(state: &current, at: simulation.simulatedClock)
            state = current
            stopLoop()
            continuation.yield(.alert(alert))
            emitState()

        case .leaveRoom:
            stopLoop()
            state = nil
        }
    }

    private func autoRespondAICatch(fugitiveId: String, shouldAccept: Bool) {
        guard var current = state, current.pendingCatch != nil else { return }
        if let alert = engine.respondCatch(
            state: &current,
            accept: shouldAccept,
            byPlayerId: fugitiveId,
            at: simulation.simulatedClock
        ) {
            state = current
            continuation.yield(.alert(alert))
            emitState()
            if current.phase == .finished {
                stopLoop()
            }
        }
    }

    private func startLoop() {
        stopLoop()
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                if Task.isCancelled { break }
                await self?.stepSimulation(realSeconds: 0.25)
            }
        }
    }

    private func stopLoop() {
        loopTask?.cancel()
        loopTask = nil
    }

    private func stepSimulation(realSeconds: TimeInterval) {
        guard isConnected, var current = state else { return }
        guard current.phase == .headStart || current.phase == .hunting else {
            stopLoop()
            return
        }

        let alerts = simulation.advance(
            state: &current,
            deltaSeconds: realSeconds * simulationSpeed,
            localPlayerId: localPlayerId,
            engine: engine
        )
        state = current
        for alert in alerts {
            continuation.yield(.alert(alert))
        }
        emitState()

        if current.phase == .finished {
            stopLoop()
        }
    }

    private func emitState() {
        guard let current = state else { return }
        let viewerIsFugitive = current.players.first(where: { $0.id == localPlayerId })?.role == .fugitive
        let filtered = engine.filteredState(
            state: current,
            forViewerId: localPlayerId,
            fugitiveLiveLocation: viewerIsFugitive ? simulation.fugitiveLocation : nil
        )
        let fugitiveLive: Coordinate? = viewerIsFugitive ? simulation.fugitiveLocation : nil
        continuation.yield(.stateUpdated(filtered, fugitiveLiveLocation: fugitiveLive))
    }
}
