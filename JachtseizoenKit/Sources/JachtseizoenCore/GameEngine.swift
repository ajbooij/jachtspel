import Foundation

public struct GameEngine: Sendable {
    public static let evasChallenges: [String] = [
        "🐔 Doe een haan na — HEEL HARD! (Kukelekuuu!)",
        "🕊️ Doe een duif na — HEEL HARD! (Roekoe! Roekoe!)",
        "🐶 Doe een hond na — HEEL HARD! (Waf! Waf! Waf!)",
        "🐱 Doe een kat na — HEEL HARD! (Miaaaauw!)",
        "🐄 Doe een koe na — HEEL HARD! (Boooeee!)",
        "🐑 Doe een schaap na — HEEL HARD! (Bèèèèh!)",
        "🐴 Doe een paard na — HEEL HARD! (Hinniken!)",
        "🦆 Doe een eend na — HEEL HARD! (Kwak! Kwak! Kwak!)",
        "🦁 Doe een leeuw na — HEEL HARD! (Grrrrr-ROAR!)",
        "🐸 Doe een kikker na — HEEL HARD! (Kwaak! Kwaak!)",
        "🐷 Doe een varken na — HEEL HARD! (Knor! Knor!)",
        "🐒 Doe een aap na — HEEL HARD! (Oe-oe-aa-aa!)"
    ]

    public init() {}

    public func createSession(
        roomCode: String = "SIMUL1",
        hostId: String,
        hostName: String,
        settings: GameSettings = .stukTVDefault,
        now: Date = Date()
    ) -> GameSessionState {
        let host = Player(id: hostId, name: hostName, role: .hunter, isHost: true, isConnected: true)
        return GameSessionState(
            roomCode: roomCode.uppercased(),
            phase: .lobby,
            settings: settings,
            players: [host],
            events: [
                GameEvent(
                    timestamp: now,
                    kind: .system,
                    message: "\(hostName) heeft spelkamer \(roomCode.uppercased()) aangemaakt."
                )
            ]
        )
    }

    public func join(
        state: inout GameSessionState,
        playerId: String,
        playerName: String,
        preferredRole: PlayerRole? = nil,
        now: Date = Date()
    ) {
        guard !state.players.contains(where: { $0.id == playerId }) else { return }
        let hasFugitive = state.players.contains(where: { $0.role == .fugitive })
        let role: PlayerRole
        if let preferredRole {
            role = (preferredRole == .fugitive && hasFugitive) ? .hunter : preferredRole
        } else {
            role = hasFugitive ? .hunter : .fugitive
        }

        state.players.append(Player(id: playerId, name: playerName, role: role, isHost: false, isConnected: true))
        state.events.append(
            GameEvent(
                timestamp: now,
                kind: .system,
                message: "\(playerName) doet mee als \(role.displayName)."
            )
        )
    }

    public func assignRole(
        state: inout GameSessionState,
        playerId: String,
        role: PlayerRole,
        now: Date = Date()
    ) {
        guard state.phase == .lobby else { return }
        guard let targetIndex = state.players.firstIndex(where: { $0.id == playerId }) else { return }

        if role == .fugitive {
            for idx in state.players.indices where idx != targetIndex && state.players[idx].role == .fugitive {
                state.players[idx].role = .hunter
            }
        }

        state.players[targetIndex].role = role
        let name = state.players[targetIndex].name
        state.events.append(
            GameEvent(
                timestamp: now,
                kind: .system,
                message: "\(name) is nu \(role.displayName)."
            )
        )
    }

    public func updateSettings(state: inout GameSessionState, settings: GameSettings, now: Date = Date()) {
        guard state.phase == .lobby else { return }
        state.settings = settings
        state.events.append(GameEvent(timestamp: now, kind: .system, message: "Spelinstellingen bijgewerkt."))
    }

    @discardableResult
    public func startGame(
        state: inout GameSessionState,
        at now: Date = Date(),
        fugitiveLiveLocation: Coordinate? = nil,
        allowSinglePlayer: Bool = false
    ) -> [GameAlert] {
        guard state.phase == .lobby else { return [] }
        let hasFugitive = state.players.contains(where: { $0.role == .fugitive })
        let hasHunter = state.players.contains(where: { $0.role == .hunter })
        if !allowSinglePlayer && (!hasFugitive || !hasHunter) {
            return []
        }

        state.pings = []
        state.pendingCatch = nil
        state.activeChallenge = nil
        state.winner = nil
        state.endReason = nil
        state.finishedAt = nil
        state.startedAt = now
        state.gameEndsAt = now.addingTimeInterval(TimeInterval(state.settings.gameDurationSeconds))

        if state.settings.headStartSeconds > 0 {
            let headEnd = now.addingTimeInterval(TimeInterval(state.settings.headStartSeconds))
            state.phase = .headStart
            state.headStartEndsAt = headEnd
            state.nextPingAt = headEnd
            state.events.append(
                GameEvent(timestamp: now, kind: .phaseChanged, message: "Jachtseizoen gestart! De vluchteling heeft voorsprong.")
            )
            let label = GeoMath.formatDuration(TimeInterval(state.settings.headStartSeconds))
            return [
                GameAlert(
                    title: "Jachtseizoen gestart!",
                    body: "De vluchteling heeft \(label) voorsprong.",
                    severity: .info,
                    timestamp: now
                )
            ]
        } else {
            state.phase = .hunting
            state.headStartEndsAt = now
            state.nextPingAt = now.addingTimeInterval(TimeInterval(state.settings.pingIntervalSeconds))
            state.events.append(
                GameEvent(timestamp: now, kind: .phaseChanged, message: "De jacht is direct geopend!")
            )
            let loc = fugitiveLiveLocation ?? state.fugitive?.lastLocation
            if let loc {
                appendPing(state: &state, coordinate: loc, at: now, isManual: false)
            }
            return [
                GameAlert(
                    title: "De jacht is geopend!",
                    body: loc != nil ? "Eerste GPS-ping is direct verzonden." : "Wachten op eerste GPS-signaal.",
                    severity: .warning,
                    timestamp: now
                )
            ]
        }
    }

    public func tick(
        state: inout GameSessionState,
        at now: Date,
        fugitiveLiveLocation: Coordinate? = nil
    ) -> [GameAlert] {
        guard state.phase == .headStart || state.phase == .hunting else { return [] }
        var alerts: [GameAlert] = []
        let resolvedFugitiveLoc = fugitiveLiveLocation ?? state.fugitive?.lastLocation

        if state.phase == .headStart,
           let headStartEndsAt = state.headStartEndsAt,
           now >= headStartEndsAt {
            state.phase = .hunting
            let pinged: Bool
            if let loc = resolvedFugitiveLoc {
                appendPing(state: &state, coordinate: loc, at: now, isManual: false)
                pinged = true
            } else {
                pinged = false
            }

            var next = headStartEndsAt.addingTimeInterval(TimeInterval(state.settings.pingIntervalSeconds))
            while next <= now {
                next = next.addingTimeInterval(TimeInterval(state.settings.pingIntervalSeconds))
            }
            state.nextPingAt = next

            state.events.append(
                GameEvent(timestamp: now, kind: .phaseChanged, message: "De voorsprong is voorbij! De jacht is geopend!")
            )
            alerts.append(
                GameAlert(
                    title: "De jacht is geopend!",
                    body: pinged ? "De voorsprong is voorbij! Eerste GPS-ping staat op de kaart." : "De voorsprong is voorbij!",
                    severity: .warning,
                    timestamp: now
                )
            )
        }

        if state.phase == .hunting,
           let gameEndsAt = state.gameEndsAt,
           now >= gameEndsAt {
            state.phase = .finished
            state.pendingCatch = nil
            state.winner = .fugitive
            state.endReason = .timeExpired
            state.finishedAt = now
            state.events.append(
                GameEvent(timestamp: now, kind: .phaseChanged, message: "De tijd is om! De vluchteling is ontsnapt!")
            )
            alerts.append(
                GameAlert(
                    title: "Tijd is om!",
                    body: "De vluchteling heeft de jagers voor weten te blijven en wint!",
                    severity: .success,
                    timestamp: now
                )
            )
            return alerts
        }

        if state.phase == .hunting,
           let nextPingAt = state.nextPingAt,
           now >= nextPingAt {
            let interval = TimeInterval(max(1, state.settings.pingIntervalSeconds))
            var next = nextPingAt.addingTimeInterval(interval)
            while next <= now {
                next = next.addingTimeInterval(interval)
            }
            state.nextPingAt = next

            if let loc = resolvedFugitiveLoc {
                let record = appendPing(state: &state, coordinate: loc, at: now, isManual: false)
                alerts.append(
                    GameAlert(
                        title: "Nieuwe GPS-ping ontvangen!",
                        body: "Ping #\(record.index) van de vluchteling staat nu op de kaart.",
                        severity: .warning,
                        timestamp: now
                    )
                )
            }
        }

        return alerts
    }

    @discardableResult
    public func triggerManualPing(
        state: inout GameSessionState,
        at now: Date,
        fugitiveLiveLocation: Coordinate? = nil
    ) -> GameAlert? {
        guard state.phase == .hunting else { return nil }
        guard let loc = fugitiveLiveLocation ?? state.fugitive?.lastLocation else { return nil }
        let record = appendPing(state: &state, coordinate: loc, at: now, isManual: true)
        return GameAlert(
            title: "Handmatige GPS-ping!",
            body: "Ping #\(record.index) is direct op de kaart geplaatst.",
            severity: .warning,
            timestamp: now
        )
    }

    @discardableResult
    public func requestCatch(
        state: inout GameSessionState,
        hunterId: String,
        hunterLocation: Coordinate? = nil,
        fugitiveLiveLocation: Coordinate? = nil,
        note: String? = nil,
        at now: Date = Date()
    ) -> GameAlert? {
        guard state.phase == .hunting, state.pendingCatch == nil else { return nil }
        guard let hunter = state.players.first(where: { $0.id == hunterId && $0.role == .hunter }) else { return nil }

        let hLoc = hunterLocation ?? hunter.lastLocation
        let fLoc = fugitiveLiveLocation ?? state.fugitive?.lastLocation
        let distance: Double?
        if let hLoc, let fLoc {
            distance = GeoMath.distanceMeters(from: hLoc, to: fLoc).rounded()
        } else {
            distance = nil
        }

        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        state.pendingCatch = CatchRequest(
            hunterId: hunter.id,
            hunterName: hunter.name,
            requestedAt: now,
            distanceMeters: distance,
            note: (trimmedNote?.isEmpty == false) ? trimmedNote : nil
        )
        state.events.append(
            GameEvent(timestamp: now, kind: .catchRequested, message: "\(hunter.name) meldt een vangst! Wachten op bevestiging.")
        )
        return GameAlert(
            title: "Vangst gemeld!",
            body: "\(hunter.name) zegt je gepakt te hebben. Bevestig of wijs af.",
            severity: .urgent,
            timestamp: now
        )
    }

    @discardableResult
    public func respondCatch(
        state: inout GameSessionState,
        accept: Bool,
        byPlayerId: String,
        forceByHost: Bool = false,
        at now: Date = Date()
    ) -> GameAlert? {
        guard let pending = state.pendingCatch else { return nil }
        guard let actor = state.players.first(where: { $0.id == byPlayerId }) else { return nil }
        let authorized = actor.role == .fugitive || (forceByHost && actor.isHost)
        guard authorized else { return nil }

        state.pendingCatch = nil
        if accept {
            state.phase = .finished
            state.winner = .hunters
            state.endReason = .caught
            state.finishedAt = now
            let message = (forceByHost && actor.isHost && actor.role != .fugitive)
                ? "Vangst geforceerd bevestigd door spelleider (\(pending.hunterName))."
                : "Vluchteling is gepakt door \(pending.hunterName)!"
            state.events.append(GameEvent(timestamp: now, kind: .caught, message: message))
            return GameAlert(
                title: "GEPAKT!",
                body: "De jagers winnen! \(pending.hunterName) heeft de vluchteling gepakt.",
                severity: .success,
                timestamp: now
            )
        } else {
            state.events.append(
                GameEvent(timestamp: now, kind: .catchRejected, message: "Vangstmelding afgewezen. De jacht gaat door!")
            )
            return GameAlert(
                title: "Niet gepakt!",
                body: "De vangstmelding is afgewezen. De jacht gaat door!",
                severity: .info,
                timestamp: now
            )
        }
    }

    public func endGame(state: inout GameSessionState, at now: Date = Date()) -> GameAlert {
        state.phase = .finished
        state.pendingCatch = nil
        state.winner = GameWinner.none
        state.endReason = .cancelled
        state.finishedAt = now
        state.events.append(GameEvent(timestamp: now, kind: .phaseChanged, message: "Spel voortijdig beëindigd."))
        return GameAlert(
            title: "Spel beëindigd",
            body: "De spelleider heeft de jacht gestopt.",
            severity: .info,
            timestamp: now
        )
    }

    /// Returns a strictly privacy-filtered view of the session state for a given player.
    /// Hunters NEVER receive the fugitive's live coordinate.
    /// Fugitives only see hunters if `showHuntersToFugitive` is enabled.
    public func filteredState(
        state: GameSessionState,
        forViewerId viewerId: String,
        fugitiveLiveLocation: Coordinate? = nil
    ) -> GameSessionState {
        var copy = state
        let viewerIsFugitive = state.players.first(where: { $0.id == viewerId })?.role == .fugitive

        copy.players = state.players.map { player in
            var filtered = player
            if player.id == viewerId {
                if player.role == .fugitive, let fugitiveLiveLocation {
                    filtered.lastLocation = fugitiveLiveLocation
                }
            } else if player.role == .fugitive {
                filtered.lastLocation = nil
            } else if player.role == .hunter {
                if viewerIsFugitive && !state.settings.showHuntersToFugitive {
                    filtered.lastLocation = nil
                }
            }
            return filtered
        }

        return copy
    }

    @discardableResult
    private func appendPing(
        state: inout GameSessionState,
        coordinate: Coordinate,
        at now: Date,
        isManual: Bool
    ) -> PingRecord {
        let index = state.pings.count + 1
        let pingCoord = Coordinate(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            accuracyMeters: coordinate.accuracyMeters ?? 10.0,
            timestamp: now
        )
        let record = PingRecord(
            index: index,
            coordinate: pingCoord,
            timestamp: now,
            isManual: isManual
        )
        state.pings.append(record)
        let msg = isManual
            ? "Handmatige GPS-ping #\(index) verzonden."
            : "Nieuwe GPS-ping #\(index) ontvangen!"
        state.events.append(GameEvent(timestamp: now, kind: .ping, message: msg))
        if state.settings.randomChallengesEnabled && state.phase == .hunting {
            _ = triggerChallenge(state: &state, at: now)
        }
        return record
    }

    @discardableResult
    public func triggerChallenge(state: inout GameSessionState, at now: Date = Date()) -> GameAlert? {
        guard state.phase == .hunting, state.settings.randomChallengesEnabled else { return nil }
        let currentText = state.activeChallenge?.text
        let candidates = Self.evasChallenges.filter { $0 != currentText }
        let text = candidates.randomElement() ?? Self.evasChallenges[0]
        state.activeChallenge = ChallengeRecord(text: text, issuedAt: now)
        state.events.append(GameEvent(timestamp: now, kind: .challenge, message: "Nieuwe opdracht: \(text)"))
        return GameAlert(title: "🎭 Eva's opdracht!", body: text, severity: .warning, timestamp: now)
    }

    @discardableResult
    public func completeChallenge(
        state: inout GameSessionState,
        byPlayerId playerId: String,
        at now: Date = Date()
    ) -> GameAlert? {
        guard state.phase == .hunting,
              var challenge = state.activeChallenge,
              challenge.completedAt == nil,
              let player = state.players.first(where: { $0.id == playerId }) else {
            return nil
        }
        challenge.completedByName = player.name
        challenge.completedAt = now
        state.activeChallenge = challenge
        state.events.append(
            GameEvent(timestamp: now, kind: .challenge, message: "\(player.name) heeft de opdracht uitgevoerd: \(challenge.text)")
        )
        return GameAlert(
            title: "Opdracht uitgevoerd!",
            body: "\(player.name) heeft hem keihard gedaan!",
            severity: .success,
            timestamp: now
        )
    }
}
