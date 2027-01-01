import Foundation
import Observation
import JachtseizoenCore
import JachtseizoenNetwork

public enum ConnectionStatus: Equatable, Sendable {
    case idle
    case connecting
    case connected
    case simulating
    case disconnected(String)
}

@Observable
@MainActor
public final class AppViewModel {
    private static let playerNameKey = "jachtseizoen.playerName"
    private static let serverURLKey = "jachtseizoen.serverURL"
    private static let lastRoomCodeKey = "jachtseizoen.lastRoomCode"
    private static let lastPlayerIdKey = "jachtseizoen.lastPlayerId"

    public var playerName: String {
        didSet {
            UserDefaults.standard.set(playerName, forKey: Self.playerNameKey)
        }
    }

    public var serverURLString: String {
        didSet {
            UserDefaults.standard.set(serverURLString, forKey: Self.serverURLKey)
        }
    }

    public var isSimulationMode = false
    public var simulationSpeed: Double = 10.0
    public var localPlayerId: String?
    public var session: GameSessionState?
    public var fugitiveLiveLocation: Coordinate?
    public var activeBanner: GameAlert?
    public var errorMessage: String?
    public var serverHealthMessage: String?
    public var isCheckingHealth = false
    public var connectionStatus: ConnectionStatus = .idle

    /// Current clock used for smooth countdown rendering (matches simulated clock when simulating).
    public var now: Date = Date()

    /// UI Sheet states
    public var showRulesSheet = false
    public var showPingHistorySheet = false
    public var showCatchSheet = false
    public var selectedPingForMap: PingRecord?
    public var centerMapTrigger: Int = 0

    public let locationManager = LocationManager()
    public let notificationManager = NotificationManager()

    private var transport: (any GameTransport)?
    private var simulatedTransport: LocalSimulatedTransport?
    private var eventListenerTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?
    private var lastRoomCode: String?
    private var lastPlayerId: String?
    private var warnedNextPingAt: Date?

    public init() {
        self.playerName = UserDefaults.standard.string(forKey: Self.playerNameKey) ?? "Speler"
        self.serverURLString = UserDefaults.standard.string(forKey: Self.serverURLKey) ?? "wss://jachtspel.onrender.com/ws"
        self.lastRoomCode = UserDefaults.standard.string(forKey: Self.lastRoomCodeKey)
        self.lastPlayerId = UserDefaults.standard.string(forKey: Self.lastPlayerIdKey)

        locationManager.onLocationUpdate = { [weak self] coordinate in
            guard let self, !self.isSimulationMode, self.session != nil else { return }
            Task {
                await self.send(.updateLocation(coordinate: coordinate))
            }
        }
    }

    public var localPlayer: Player? {
        guard let session, let localPlayerId else { return nil }
        return session.players.first(where: { $0.id == localPlayerId })
    }

    public var isLocalHost: Bool {
        localPlayer?.isHost == true
    }

    public var localRole: PlayerRole {
        localPlayer?.role ?? .hunter
    }

    public var viewerCoordinate: Coordinate? {
        if localRole == .fugitive, let live = fugitiveLiveLocation {
            return live
        }
        if let loc = localPlayer?.lastLocation {
            return loc
        }
        return locationManager.latestCoordinate
    }

    public var isConnecting: Bool {
        connectionStatus == .connecting
    }

    public var isDisconnectedOnline: Bool {
        guard !isSimulationMode else { return false }
        if case .disconnected = connectionStatus { return true }
        return false
    }

    public var resumableRoomCode: String? {
        guard session == nil, let code = lastRoomCode, !code.isEmpty, lastPlayerId != nil else {
            return nil
        }
        return code
    }

    public func clearResumableSession() {
        lastRoomCode = nil
        lastPlayerId = nil
        UserDefaults.standard.removeObject(forKey: Self.lastRoomCodeKey)
        UserDefaults.standard.removeObject(forKey: Self.lastPlayerIdKey)
    }

    public var canStartGame: Bool {
        guard let session, isLocalHost, session.phase == .lobby else { return false }
        let hasFugitive = session.players.contains(where: { $0.role == .fugitive })
        let hasHunter = session.players.contains(where: { $0.role == .hunter })
        return hasFugitive && hasHunter
    }

    public func cleanPlayerName() -> String {
        let trimmed = playerName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Speler" : trimmed
    }

    // MARK: - Session entry

    public func startSimulation(asRole role: PlayerRole, preset: GamePreset = .demoSneltest) async {
        await leaveSession()
        errorMessage = nil
        isSimulationMode = true
        simulationSpeed = (preset == .demoSneltest) ? 5.0 : 10.0
        connectionStatus = .simulating

        let sim = LocalSimulatedTransport(localRole: role, preset: preset)
        await sim.setSimulationSpeed(simulationSpeed)
        self.simulatedTransport = sim
        self.transport = sim
        self.now = await sim.currentSimulatedClock()

        startEventListener(for: sim)
        startClockLoop()

        do {
            try await sim.connect()
            try await sim.send(.createRoom(playerName: cleanPlayerName(), settings: preset.settings))
        } catch {
            errorMessage = "Kon simulatie niet starten: \(error.localizedDescription)"
        }
    }

    public func createOnlineRoom() async {
        await connectOnline {
            .createRoom(playerName: self.cleanPlayerName(), settings: GamePreset.stukTVKlassiek.settings)
        }
    }

    public func joinOnlineRoom(code: String) async {
        let cleanedCode = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard cleanedCode.count >= 4 else {
            errorMessage = "Voer een geldige spelcode van 6 tekens in."
            return
        }
        await connectOnline {
            .joinRoom(roomCode: cleanedCode, playerName: self.cleanPlayerName(), playerId: nil)
        }
    }

    public func reconnectOnline() async {
        guard !isSimulationMode,
              let roomCode = session?.roomCode ?? lastRoomCode,
              let playerId = localPlayerId ?? lastPlayerId else {
            errorMessage = "Geen actieve spelkamer om opnieuw mee te verbinden."
            return
        }
        guard let url = URL(string: serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "ws" || url.scheme == "wss" else {
            errorMessage = "Ongeldig serveradres. Gebruik bijv. ws://192.168.1.10:8765/ws"
            return
        }

        eventListenerTask?.cancel()
        eventListenerTask = nil
        if let transport {
            await transport.disconnect()
        }

        errorMessage = nil
        connectionStatus = .connecting

        let ws = WebSocketGameTransport(url: url)
        self.transport = ws
        self.simulatedTransport = nil

        startEventListener(for: ws)
        if clockTask == nil {
            startClockLoop()
        }
        notificationManager.requestPermission()
        locationManager.requestPermission()

        do {
            try await ws.connect()
            try await ws.send(.joinRoom(roomCode: roomCode, playerName: cleanPlayerName(), playerId: playerId))
        } catch {
            eventListenerTask?.cancel()
            eventListenerTask = nil
            connectionStatus = .disconnected(error.localizedDescription)
            errorMessage = "Opnieuw verbinden mislukt: \(error.localizedDescription)"
        }
    }

    private func connectOnline(initialMessage: () -> ClientMessage) async {
        guard let url = URL(string: serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "ws" || url.scheme == "wss" else {
            errorMessage = "Ongeldig serveradres. Gebruik bijv. ws://192.168.1.10:8765/ws"
            return
        }

        await leaveSession()
        errorMessage = nil
        isSimulationMode = false
        connectionStatus = .connecting

        let ws = WebSocketGameTransport(url: url)
        self.transport = ws
        self.simulatedTransport = nil

        startEventListener(for: ws)
        startClockLoop()
        notificationManager.requestPermission()
        locationManager.requestPermission()

        do {
            try await ws.connect()
            try await ws.send(initialMessage())
        } catch {
            clockTask?.cancel()
            clockTask = nil
            eventListenerTask?.cancel()
            eventListenerTask = nil
            self.transport = nil
            connectionStatus = .disconnected(error.localizedDescription)
            errorMessage = "Verbinding mislukt: \(error.localizedDescription)"
        }
    }

    public func checkServerHealth() async {
        guard let wsURL = URL(string: serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let healthURL = WebSocketGameTransport.healthCheckURL(from: wsURL) else {
            serverHealthMessage = "Ongeldig serveradres."
            return
        }
        isCheckingHealth = true
        serverHealthMessage = nil
        defer { isCheckingHealth = false }

        do {
            var request = URLRequest(url: healthURL)
            request.timeoutInterval = 4
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let rooms = obj["rooms"] as? Int {
                    serverHealthMessage = "Server online (\(rooms) actieve kamer\(rooms == 1 ? "" : "s"))."
                } else {
                    serverHealthMessage = "Server online en bereikbaar."
                }
            } else {
                serverHealthMessage = "Server reageert niet zoals verwacht."
            }
        } catch {
            serverHealthMessage = "Kan server niet bereiken: \(error.localizedDescription)"
        }
    }

    public func leaveSession() async {
        clockTask?.cancel()
        clockTask = nil
        eventListenerTask?.cancel()
        eventListenerTask = nil
        locationManager.stopTracking()

        if let transport {
            try? await transport.send(.leaveRoom)
            await transport.disconnect()
        }
        self.transport = nil
        self.simulatedTransport = nil
        self.session = nil
        self.localPlayerId = nil
        self.lastRoomCode = nil
        self.lastPlayerId = nil
        self.warnedNextPingAt = nil
        UserDefaults.standard.removeObject(forKey: Self.lastRoomCodeKey)
        UserDefaults.standard.removeObject(forKey: Self.lastPlayerIdKey)
        self.fugitiveLiveLocation = nil
        self.isSimulationMode = false
        self.connectionStatus = .idle
        self.showCatchSheet = false
        self.showPingHistorySheet = false
        self.selectedPingForMap = nil
    }

    // MARK: - In-game actions

    public func updateSettings(_ settings: GameSettings) {
        Task { await send(.updateSettings(settings: settings)) }
    }

    public func applyPreset(_ preset: GamePreset) {
        updateSettings(preset.settings)
    }

    public func assignRole(playerId: String, role: PlayerRole) {
        Task { await send(.assignRole(targetPlayerId: playerId, role: role)) }
    }

    public func startGame() {
        Task {
            await send(.startGame(allowSinglePlayer: false))
            if !isSimulationMode {
                locationManager.startTracking(backgroundEnabled: localRole == .fugitive)
            }
        }
    }

    public func triggerManualPing() {
        Task { await send(.triggerManualPing) }
    }

    public func triggerChallenge() {
        Task { await send(.triggerChallenge) }
    }

    public func completeChallenge() {
        Task { await send(.completeChallenge) }
    }

    public func requestCatch(note: String, targetFugitiveId: String? = nil) {
        let loc = viewerCoordinate
        Task { await send(.requestCatch(note: note, location: loc, targetFugitiveId: targetFugitiveId)) }
    }

    public func respondCatch(accept: Bool, forceByHost: Bool = false) {
        Task { await send(.respondCatch(accept: accept, forceByHost: forceByHost)) }
    }

    public func endGameEarly() {
        Task { await send(.endGame) }
    }

    public func setSimulationSpeed(_ speed: Double) {
        simulationSpeed = speed
        guard let sim = simulatedTransport else { return }
        Task { await sim.setSimulationSpeed(speed) }
    }

    public func simulateCatchProximity() {
        guard let sim = simulatedTransport else { return }
        Task { await sim.simulateCatchProximity() }
    }

    public func focusPingOnMap(_ ping: PingRecord) {
        selectedPingForMap = ping
        showPingHistorySheet = false
    }

    public func triggerCenterMap() {
        selectedPingForMap = nil
        centerMapTrigger += 1
    }

    public func showBanner(_ alert: GameAlert) {
        activeBanner = alert
        bannerDismissTask?.cancel()
        bannerDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            if !Task.isCancelled {
                self?.activeBanner = nil
            }
        }
    }

    public func dismissError() {
        errorMessage = nil
    }

    // MARK: - Internal loops

    private func send(_ message: ClientMessage) async {
        guard let transport else { return }
        do {
            try await transport.send(message)
        } catch {
            errorMessage = "Kon actie niet versturen: \(error.localizedDescription)"
        }
    }

    private func startEventListener(for transport: any GameTransport) {
        eventListenerTask?.cancel()
        eventListenerTask = Task { [weak self] in
            for await event in transport.events {
                guard let self, !Task.isCancelled else { break }
                self.handleTransportEvent(event)
            }
        }
    }

    private func handleTransportEvent(_ event: TransportEvent) {
        switch event {
        case .connected:
            connectionStatus = isSimulationMode ? .simulating : .connected

        case .disconnected(let reason):
            if let reason, !reason.isEmpty {
                connectionStatus = .disconnected(reason)
                if session != nil {
                    errorMessage = "Verbinding verbroken: \(reason)"
                }
            } else {
                connectionStatus = .idle
            }

        case .welcome(let playerId, let roomCode):
            self.localPlayerId = playerId
            if !isSimulationMode {
                self.lastPlayerId = playerId
                self.lastRoomCode = roomCode
                UserDefaults.standard.set(roomCode, forKey: Self.lastRoomCodeKey)
                UserDefaults.standard.set(playerId, forKey: Self.lastPlayerIdKey)
            }

        case .stateUpdated(let newState, let liveFugitive):
            let previousPendingId = session?.pendingCatch?.id
            self.session = newState
            if let liveFugitive {
                self.fugitiveLiveLocation = liveFugitive
            } else if localRole != .fugitive {
                self.fugitiveLiveLocation = nil
            }

            if !isSimulationMode && (newState.phase == .headStart || newState.phase == .hunting) && !locationManager.isTracking {
                locationManager.startTracking(backgroundEnabled: localRole == .fugitive)
                if let latest = locationManager.latestCoordinate {
                    Task {
                        await self.send(.updateLocation(coordinate: latest))
                    }
                }
            }

            if newState.phase == .finished {
                locationManager.stopTracking()
                showCatchSheet = false
                warnedNextPingAt = nil
            }

            if let pending = newState.pendingCatch, pending.id != previousPendingId {
                let isTarget = pending.targetFugitiveId.map { $0 == localPlayerId } ?? (localRole == .fugitive)
                if isTarget {
                    showCatchSheet = true
                }
            }

        case .alert(let alert):
            showBanner(alert)
            notificationManager.postLocalAlert(alert)

        case .error(let message):
            errorMessage = message
            if session == nil {
                if message.contains("bestaat niet") {
                    clearResumableSession()
                }
                clockTask?.cancel()
                clockTask = nil
                eventListenerTask?.cancel()
                eventListenerTask = nil
                if let currentTransport = transport {
                    self.transport = nil
                    self.simulatedTransport = nil
                    Task { await currentTransport.disconnect() }
                }
                connectionStatus = .idle
            }
        }
    }

    private func startClockLoop() {
        clockTask?.cancel()
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if let sim = self.simulatedTransport {
                    self.now = await sim.currentSimulatedClock()
                } else {
                    self.now = Date()
                }
                self.checkFugitivePrePingWarning()
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
    }

    private func checkFugitivePrePingWarning() {
        guard let session,
              localRole == .fugitive,
              localPlayer?.isCaught != true,
              session.phase == .hunting,
              session.settings.pingIntervalSeconds >= 60,
              let nextPingAt = session.nextPingAt else {
            return
        }
        let remaining = session.remainingUntilNextPing(at: now)
        if remaining > 0 && remaining <= 30 && warnedNextPingAt != nextPingAt {
            warnedNextPingAt = nextPingAt
            let alert = GameAlert(
                title: "Ping over 30 seconden!",
                body: "Bereid je voor om na de ping van richting te veranderen.",
                severity: .warning,
                timestamp: now
            )
            showBanner(alert)
            notificationManager.postLocalAlert(alert)
        }
    }
}
