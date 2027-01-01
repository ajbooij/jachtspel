import { randomUUID } from 'node:crypto';

const ROOM_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const EARTH_RADIUS_METERS = 6371000;
const MIN_LOCATION_BROADCAST_MS = 1000;

export const DEFAULT_SETTINGS = {
  gameDurationSeconds: 14400, // 4 uur
  headStartSeconds: 1200, // 20 min
  pingIntervalSeconds: 600, // 10 min
  catchRadiusMeters: 50,
  maxVehicleMinutes: 20,
  showHuntersToFugitive: false,
  randomChallengesEnabled: false,
  preset: 'stukTVKlassiek',
};

export const EVAS_CHALLENGES = [
  '🐔 Doe een haan na — HEEL HARD! (Kukelekuuu!)',
  '🕊️ Doe een duif na — HEEL HARD! (Roekoe! Roekoe!)',
  '🐶 Doe een hond na — HEEL HARD! (Waf! Waf! Waf!)',
  '🐱 Doe een kat na — HEEL HARD! (Miaaaauw!)',
  '🐄 Doe een koe na — HEEL HARD! (Boooeee!)',
  '🐑 Doe een schaap na — HEEL HARD! (Bèèèèh!)',
  '🐴 Doe een paard na — HEEL HARD! (Hinniken!)',
  '🦆 Doe een eend na — HEEL HARD! (Kwak! Kwak! Kwak!)',
  '🦁 Doe een leeuw na — HEEL HARD! (Grrrrr-ROAR!)',
  '🐸 Doe een kikker na — HEEL HARD! (Kwaak! Kwaak!)',
  '🐷 Doe een varken na — HEEL HARD! (Knor! Knor!)',
  '🐒 Doe een aap na — HEEL HARD! (Oe-oe-aa-aa!)',
];

function generateRoomCode(existingRooms) {
  for (let attempt = 0; attempt < 100; attempt += 1) {
    let code = '';
    for (let i = 0; i < 6; i += 1) {
      code += ROOM_ALPHABET[Math.floor(Math.random() * ROOM_ALPHABET.length)];
    }
    if (!existingRooms.has(code)) return code;
  }
  return randomUUID().replaceAll('-', '').slice(0, 6).toUpperCase();
}

export function haversineDistanceMeters(a, b) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(b.latitude - a.latitude);
  const dLon = toRad(b.longitude - a.longitude);
  const lat1 = toRad(a.latitude);
  const lat2 = toRad(b.latitude);

  const sinLat = Math.sin(dLat / 2);
  const sinLon = Math.sin(dLon / 2);
  const h = sinLat * sinLat + Math.cos(lat1) * Math.cos(lat2) * sinLon * sinLon;
  return 2 * EARTH_RADIUS_METERS * Math.asin(Math.min(1, Math.sqrt(h)));
}

const ALLOWED_PRESETS = new Set([
  'stukTVKlassiek',
  'kortAvondspel',
  'snelPotje',
  'evasRegels',
  'demoSneltest',
]);

export function formatDurationDutch(seconds) {
  const total = Math.max(0, Math.round(seconds));
  const hours = Math.floor(total / 3600);
  const minutes = Math.floor((total % 3600) / 60);
  const secs = total % 60;
  const parts = [];
  if (hours > 0) parts.push(`${hours} uur`);
  if (minutes > 0) parts.push(`${minutes} min`);
  if (secs > 0 || parts.length === 0) parts.push(`${secs} sec`);
  return parts.join(' ');
}

function sanitizeSettings(input = {}, fallback = DEFAULT_SETTINGS, allowClearPreset = false) {
  const clampInt = (val, min, max, def) => {
    const n = Number(val);
    if (!Number.isFinite(n)) return def;
    return Math.min(max, Math.max(min, Math.round(n)));
  };

  let preset;
  if (input.preset === null) {
    preset = null;
  } else if (typeof input.preset === 'string') {
    preset = ALLOWED_PRESETS.has(input.preset) ? input.preset : null;
  } else if (allowClearPreset) {
    preset = null;
  } else {
    preset = ALLOWED_PRESETS.has(fallback.preset) ? fallback.preset : null;
  }

  return {
    gameDurationSeconds: clampInt(input.gameDurationSeconds, 10, 86400, fallback.gameDurationSeconds),
    headStartSeconds: clampInt(input.headStartSeconds, 0, 7200, fallback.headStartSeconds),
    pingIntervalSeconds: clampInt(input.pingIntervalSeconds, 1, 3600, fallback.pingIntervalSeconds),
    catchRadiusMeters: clampInt(input.catchRadiusMeters, 0, 500, fallback.catchRadiusMeters),
    maxVehicleMinutes: clampInt(input.maxVehicleMinutes, 1, 120, fallback.maxVehicleMinutes),
    showHuntersToFugitive: typeof input.showHuntersToFugitive === 'boolean'
      ? input.showHuntersToFugitive
      : fallback.showHuntersToFugitive,
    randomChallengesEnabled: typeof input.randomChallengesEnabled === 'boolean'
      ? input.randomChallengesEnabled
      : Boolean(fallback.randomChallengesEnabled),
    preset,
  };
}

function appendEvent(room, kind, message, nowMs) {
  room.events.push({
    id: randomUUID(),
    timestamp: nowMs,
    kind,
    message,
  });
  if (room.events.length > 100) {
    room.events.splice(0, room.events.length - 100);
  }
}

function makeAlert(title, body, severity = 'info', nowMs = Date.now()) {
  return {
    id: randomUUID(),
    title,
    body,
    severity,
    timestamp: nowMs,
  };
}

function sanitizeName(name, fallback = 'Speler') {
  if (typeof name !== 'string') return fallback;
  const trimmed = name.trim();
  return trimmed.length > 0 ? trimmed.slice(0, 24) : fallback;
}

export class GameStore {
  constructor({ nowFn = () => Date.now(), roomIdleTtlMs = 2 * 60 * 60 * 1000 } = {}) {
    this.rooms = new Map();
    this.nowFn = nowFn;
    this.roomIdleTtlMs = roomIdleTtlMs;
  }

  getRoomCount() {
    return this.rooms.size;
  }

  getRoomSummary(code) {
    const room = this.rooms.get(String(code || '').trim().toUpperCase());
    if (!room) return null;
    return {
      exists: true,
      roomCode: room.roomCode,
      phase: room.phase,
      playerCount: room.players.length,
    };
  }

  /**
   * Builds a strictly privacy-filtered session state snapshot for a specific viewer.
   * Hunters NEVER receive the fugitive's live location.
   * The fugitive only receives hunters' live locations if showHuntersToFugitive === true.
   */
  buildClientState(room, viewerPlayerId) {
    const viewer = room.players.find((p) => p.id === viewerPlayerId);
    const viewerIsFugitive = viewer?.role === 'fugitive';
    const fugitivePlayer = room.players.find((p) => p.role === 'fugitive');

    const players = room.players.map((player) => {
      let lastLocation = null;

      if (player.id === viewerPlayerId) {
        lastLocation = player.lastLocation ? { ...player.lastLocation } : null;
      } else if (player.role === 'fugitive') {
        // STRICT PRIVACY: Hunters and other separate fugitives NEVER see this fugitive's live coordinates
        lastLocation = null;
      } else if (player.role === 'hunter') {
        if (!viewerIsFugitive || room.settings.showHuntersToFugitive) {
          lastLocation = player.lastLocation ? { ...player.lastLocation } : null;
        }
      }

      return {
        id: player.id,
        name: player.name,
        role: player.role,
        isHost: player.isHost,
        isConnected: player.isConnected,
        isCaught: Boolean(player.isCaught),
        hasLocation: Boolean(player.lastLocation),
        lastLocation,
      };
    });

    const fugitiveLiveLocation = viewerIsFugitive && viewer?.lastLocation
      ? { ...viewer.lastLocation }
      : null;

    const state = {
      roomCode: room.roomCode,
      phase: room.phase,
      settings: { ...room.settings },
      players,
      pings: room.pings.map((p) => ({
        ...p,
        coordinate: { ...p.coordinate },
      })),
      pendingCatch: room.pendingCatch ? { ...room.pendingCatch } : null,
      activeChallenge: room.activeChallenge ? { ...room.activeChallenge } : null,
      events: room.events.slice(-50).map((e) => ({ ...e })),
      startedAt: room.startedAt,
      headStartEndsAt: room.headStartEndsAt,
      gameEndsAt: room.gameEndsAt,
      nextPingAt: room.nextPingAt,
      winner: room.winner,
      endReason: room.endReason,
      finishedAt: room.finishedAt,
    };

    return {
      state,
      fugitiveLiveLocation,
    };
  }

  sendToClient(conn, payload) {
    if (conn && conn.isOpen) {
      conn.send(JSON.stringify(payload));
    }
  }

  sendError(conn, message) {
    this.sendToClient(conn, {
      type: 'error',
      message,
    });
  }

  broadcastState(room) {
    for (const player of room.players) {
      const conn = room.connections.get(player.id);
      if (!conn || !conn.isOpen) continue;
      const { state, fugitiveLiveLocation } = this.buildClientState(room, player.id);
      this.sendToClient(conn, {
        type: 'stateSync',
        state,
        fugitiveLiveLocation,
      });
    }
  }

  broadcastAlert(room, alert, targetRole = null) {
    for (const player of room.players) {
      if (targetRole && player.role !== targetRole) continue;
      const conn = room.connections.get(player.id);
      if (!conn || !conn.isOpen) continue;
      this.sendToClient(conn, {
        type: 'alert',
        alert,
      });
    }
  }

  emitPingForFugitive(room, fugitive, nowMs, isManual = false, triggerChallenge = false) {
    if (!fugitive || fugitive.role !== 'fugitive' || fugitive.isCaught || !fugitive.lastLocation) {
      return null;
    }

    const totalFugitives = room.players.filter((p) => p.role === 'fugitive').length;
    const index = room.pings.filter((p) => p.playerId === fugitive.id).length + 1;
    const ping = {
      id: randomUUID(),
      index,
      playerId: fugitive.id,
      playerName: fugitive.name,
      coordinate: {
        latitude: fugitive.lastLocation.latitude,
        longitude: fugitive.lastLocation.longitude,
        accuracyMeters: fugitive.lastLocation.accuracyMeters ?? 10,
        timestamp: nowMs,
      },
      timestamp: nowMs,
      isManual,
    };

    room.pings.push(ping);
    const nameSuffix = totalFugitives > 1 ? ` van ${fugitive.name}` : '';
    const label = isManual
      ? `Handmatige GPS-ping #${index}${nameSuffix} verzonden.`
      : `Nieuwe GPS-ping #${index}${nameSuffix} ontvangen!`;
    appendEvent(room, 'ping', label, nowMs);
    if (triggerChallenge && room.settings.randomChallengesEnabled && room.phase === 'hunting') {
      this.issueRandomChallenge(room, nowMs);
    }
    return ping;
  }

  emitRoundPings(room, nowMs, isManual = false) {
    const activeFugitives = room.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
    const emitted = [];
    for (const fugitive of activeFugitives) {
      if (!fugitive.lastLocation) {
        appendEvent(room, 'system', `⚠️ Geen GPS-signaal van ${fugitive.name} bij deze pingronde.`, nowMs);
        continue;
      }
      const ping = this.emitPingForFugitive(room, fugitive, nowMs, isManual, false);
      if (ping) emitted.push(ping);
    }
    if (emitted.length > 0 && room.settings.randomChallengesEnabled && room.phase === 'hunting') {
      this.issueRandomChallenge(room, nowMs);
    }
    return emitted;
  }

  emitPing(room, nowMs, isManual = false) {
    const emitted = this.emitRoundPings(room, nowMs, isManual);
    return emitted[0] || null;
  }

  issueRandomChallenge(room, nowMs = this.nowFn()) {
    if (!Array.isArray(room.usedChallengeIndices)) {
      room.usedChallengeIndices = [];
    }
    if (room.usedChallengeIndices.length >= EVAS_CHALLENGES.length) {
      room.usedChallengeIndices = [];
    }
    const available = [];
    for (let i = 0; i < EVAS_CHALLENGES.length; i += 1) {
      if (!room.usedChallengeIndices.includes(i)) available.push(i);
    }
    const chosenIndex = available[Math.floor(Math.random() * available.length)];
    room.usedChallengeIndices.push(chosenIndex);
    const text = EVAS_CHALLENGES[chosenIndex];

    room.activeChallenge = {
      id: randomUUID(),
      text,
      issuedAt: nowMs,
      completedByName: null,
      completedAt: null,
    };
    appendEvent(room, 'challenge', `Nieuwe opdracht: ${text}`, nowMs);
    this.broadcastAlert(room, makeAlert("🎭 Eva's opdracht!", text, 'warning', nowMs));
    return room.activeChallenge;
  }

  handleMessage(conn, session, rawMessage) {
    let message;
    try {
      message = JSON.parse(rawMessage);
    } catch {
      this.sendError(conn, 'Ongeldig JSON-bericht ontvangen.');
      return;
    }

    if (!message || typeof message.type !== 'string') {
      this.sendError(conn, 'Bericht mist het veld "type".');
      return;
    }

    const nowMs = this.nowFn();

    switch (message.type) {
      case 'createRoom':
        this._handleCreateRoom(conn, session, message, nowMs);
        break;
      case 'joinRoom':
        this._handleJoinRoom(conn, session, message, nowMs);
        break;
      case 'updateSettings':
        this._handleUpdateSettings(conn, session, message, nowMs);
        break;
      case 'assignRole':
        this._handleAssignRole(conn, session, message, nowMs);
        break;
      case 'startGame':
        this._handleStartGame(conn, session, message, nowMs);
        break;
      case 'updateLocation':
        this._handleUpdateLocation(conn, session, message, nowMs);
        break;
      case 'triggerManualPing':
        this._handleTriggerManualPing(conn, session, nowMs);
        break;
      case 'triggerChallenge':
        this._handleTriggerChallenge(conn, session, nowMs);
        break;
      case 'completeChallenge':
        this._handleCompleteChallenge(conn, session, nowMs);
        break;
      case 'requestCatch':
        this._handleRequestCatch(conn, session, message, nowMs);
        break;
      case 'respondCatch':
        this._handleRespondCatch(conn, session, message, nowMs);
        break;
      case 'endGame':
        this._handleEndGame(conn, session, nowMs);
        break;
      case 'leaveRoom':
        this._handleLeaveRoom(session, nowMs);
        break;
      case 'ping':
        this.sendToClient(conn, { type: 'pong', timestamp: nowMs });
        break;
      default:
        this.sendError(conn, `Onbekend berichttype: ${message.type}`);
    }
  }

  _requireRoom(conn, session) {
    if (!session.roomCode || !session.playerId) {
      this.sendError(conn, 'Je zit nog niet in een spelkamer.');
      return null;
    }
    const room = this.rooms.get(session.roomCode);
    if (!room) {
      this.sendError(conn, 'Spelkamer niet gevonden.');
      return null;
    }
    const player = room.players.find((p) => p.id === session.playerId);
    if (!player) {
      this.sendError(conn, 'Speler niet gevonden in deze kamer.');
      return null;
    }
    return { room, player };
  }

  _handleCreateRoom(conn, session, msg, nowMs) {
    if (session.roomCode) {
      this._handleLeaveRoom(session, nowMs);
    }

    const roomCode = generateRoomCode(this.rooms);
    const playerId = randomUUID();
    const playerName = sanitizeName(msg.playerName, 'Spelleider');
    const settings = sanitizeSettings(msg.settings, DEFAULT_SETTINGS);

    const hostPlayer = {
      id: playerId,
      name: playerName,
      role: 'hunter',
      isHost: true,
      isConnected: true,
      isCaught: false,
      lastLocation: null,
    };

    const room = {
      roomCode,
      phase: 'lobby',
      settings,
      players: [hostPlayer],
      connections: new Map([[playerId, conn]]),
      pings: [],
      pendingCatch: null,
      activeChallenge: null,
      usedChallengeIndices: [],
      events: [],
      startedAt: null,
      headStartEndsAt: null,
      gameEndsAt: null,
      nextPingAt: null,
      winner: null,
      endReason: null,
      finishedAt: null,
      lastHunterBroadcastAt: 0,
      lastActivityAt: nowMs,
    };

    appendEvent(room, 'system', `${playerName} heeft spelkamer ${roomCode} aangemaakt.`, nowMs);
    this.rooms.set(roomCode, room);

    session.roomCode = roomCode;
    session.playerId = playerId;

    this.sendToClient(conn, {
      type: 'welcome',
      playerId,
      roomCode,
    });
    this.broadcastState(room);
  }

  _handleJoinRoom(conn, session, msg, nowMs) {
    const code = String(msg.roomCode || '').trim().toUpperCase();
    const room = this.rooms.get(code);
    if (!room) {
      this.sendError(conn, `Spelkamer "${code}" bestaat niet.`);
      return;
    }

    // Reconnect existing player if matching playerId is sent
    if (typeof msg.playerId === 'string') {
      const existing = room.players.find((p) => p.id === msg.playerId);
      if (existing) {
        existing.isConnected = true;
        room.lastActivityAt = nowMs;
        room.connections.set(existing.id, conn);
        session.roomCode = room.roomCode;
        session.playerId = existing.id;
        this.sendToClient(conn, {
          type: 'welcome',
          playerId: existing.id,
          roomCode: room.roomCode,
        });
        this.broadcastState(room);
        return;
      }
    }

    if (room.phase !== 'lobby') {
      this.sendError(conn, 'Dit spel is al gestart. Deelnemen is niet meer mogelijk.');
      return;
    }

    if (session.roomCode) {
      this._handleLeaveRoom(session, nowMs);
    }

    const playerId = randomUUID();
    const playerName = sanitizeName(msg.playerName, 'Speler');
    const hasFugitive = room.players.some((p) => p.role === 'fugitive');
    const newPlayer = {
      id: playerId,
      name: playerName,
      role: hasFugitive ? 'hunter' : 'fugitive',
      isHost: false,
      isConnected: true,
      isCaught: false,
      lastLocation: null,
    };

    room.players.push(newPlayer);
    room.connections.set(playerId, conn);
    room.lastActivityAt = nowMs;
    session.roomCode = room.roomCode;
    session.playerId = playerId;

    appendEvent(room, 'system', `${playerName} doet mee als ${newPlayer.role === 'fugitive' ? 'Vluchteling' : 'Jager'}.`, nowMs);

    this.sendToClient(conn, {
      type: 'welcome',
      playerId,
      roomCode: room.roomCode,
    });
    this.broadcastState(room);
  }

  _handleUpdateSettings(conn, session, msg, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (!player.isHost) {
      this.sendError(conn, 'Alleen de spelleider kan instellingen aanpassen.');
      return;
    }
    if (room.phase !== 'lobby') {
      this.sendError(conn, 'Instellingen kunnen alleen in de lobby worden gewijzigd.');
      return;
    }

    room.settings = sanitizeSettings(msg.settings, room.settings, true);
    room.lastActivityAt = nowMs;
    appendEvent(room, 'system', 'Spelinstellingen bijgewerkt.', nowMs);
    this.broadcastState(room);
  }

  _handleAssignRole(conn, session, msg, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (room.phase !== 'lobby') {
      this.sendError(conn, 'Rollen kunnen alleen in de lobby worden gewijzigd.');
      return;
    }

    const targetId = msg.targetPlayerId || player.id;
    const role = msg.role;
    if (role !== 'fugitive' && role !== 'hunter') {
      this.sendError(conn, 'Ongeldige rol.');
      return;
    }

    const target = room.players.find((p) => p.id === targetId);
    if (!target) {
      this.sendError(conn, 'Doelspeler niet gevonden.');
      return;
    }

    if (!player.isHost && target.id !== player.id) {
      this.sendError(conn, 'Je kunt alleen je eigen rol of (als spelleider) die van anderen wijzigen.');
      return;
    }

    target.role = role;
    target.isCaught = false;
    room.lastActivityAt = nowMs;
    appendEvent(
      room,
      'system',
      `${target.name} is nu ${role === 'fugitive' ? 'Vluchteling' : 'Jager'}.`,
      nowMs,
    );
    this.broadcastState(room);
  }

  _handleStartGame(conn, session, msg, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (!player.isHost) {
      this.sendError(conn, 'Alleen de spelleider kan het spel starten.');
      return;
    }
    if (room.phase !== 'lobby') {
      this.sendError(conn, 'Het spel is al gestart.');
      return;
    }

    const fugitives = room.players.filter((p) => p.role === 'fugitive');
    const hunters = room.players.filter((p) => p.role === 'hunter');
    const allowSinglePlayer = msg.allowSinglePlayer === true;

    if (!allowSinglePlayer && (fugitives.length < 1 || hunters.length < 1)) {
      this.sendError(conn, 'Kies minimaal 1 Vluchteling en 1 Jager om te starten.');
      return;
    }

    for (const p of room.players) {
      p.isCaught = false;
    }
    room.pings = [];
    room.pendingCatch = null;
    room.activeChallenge = null;
    room.usedChallengeIndices = [];
    room.winner = null;
    room.endReason = null;
    room.finishedAt = null;
    room.startedAt = nowMs;
    room.lastActivityAt = nowMs;
    room.gameEndsAt = nowMs + room.settings.gameDurationSeconds * 1000;

    if (room.settings.headStartSeconds > 0) {
      room.phase = 'headStart';
      room.headStartEndsAt = nowMs + room.settings.headStartSeconds * 1000;
      room.nextPingAt = room.headStartEndsAt;
      const headMsg = fugitives.length > 1
        ? 'Jachtseizoen gestart! De vluchtelingen hebben voorsprong.'
        : 'Jachtseizoen gestart! De vluchteling heeft voorsprong.';
      appendEvent(room, 'phaseChanged', headMsg, nowMs);
      this.broadcastAlert(
        room,
        makeAlert(
          'Jachtseizoen gestart!',
          fugitives.length > 1
            ? `De vluchtelingen hebben ${formatDurationDutch(room.settings.headStartSeconds)} voorsprong.`
            : `De vluchteling heeft ${formatDurationDutch(room.settings.headStartSeconds)} voorsprong.`,
          'info',
          nowMs,
        ),
      );
    } else {
      room.phase = 'hunting';
      room.headStartEndsAt = nowMs;
      const emitted = this.emitRoundPings(room, nowMs, false);
      room.nextPingAt = nowMs + room.settings.pingIntervalSeconds * 1000;
      appendEvent(room, 'phaseChanged', 'De jacht is direct geopend!', nowMs);
      this.broadcastAlert(
        room,
        makeAlert(
          'De jacht is geopend!',
          emitted.length > 0
            ? (emitted.length > 1 ? `${emitted.length} eerste GPS-pings zijn direct verzonden.` : 'Eerste GPS-ping is direct verzonden.')
            : 'Wachten op GPS-locatie van de vluchteling.',
          'warning',
          nowMs,
        ),
      );
    }

    this.broadcastState(room);
  }

  _handleUpdateLocation(conn, session, msg, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    const lat = Number(msg.latitude);
    const lon = Number(msg.longitude);
    if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) {
      this.sendError(conn, 'Ongeldige GPS-coördinaten.');
      return;
    }

    const accuracy = Number.isFinite(Number(msg.accuracyMeters)) ? Number(msg.accuracyMeters) : 10;
    const hadLocation = Boolean(player.lastLocation);
    room.lastActivityAt = nowMs;
    player.lastLocation = {
      latitude: lat,
      longitude: lon,
      accuracyMeters: accuracy,
      timestamp: nowMs,
    };

    if (player.role === 'fugitive') {
      // Late GPS fix recovery: if hunting started without any ping for THIS fugitive yet, emit Ping #1 immediately.
      if (room.phase === 'hunting' && !player.isCaught && !room.pings.some((p) => p.playerId === player.id)) {
        const firstPing = this.emitPingForFugitive(room, player, nowMs, false, true);
        if (firstPing) {
          const totalFugitives = room.players.filter((p) => p.role === 'fugitive').length;
          const pingLabel = totalFugitives > 1 ? `Ping #${firstPing.index} van ${player.name}` : `Ping #${firstPing.index} van de vluchteling`;
          this.broadcastAlert(
            room,
            makeAlert('Eerste GPS-ping ontvangen!', `${pingLabel} staat nu op de kaart.`, 'warning', nowMs),
          );
          this.broadcastState(room);
          return;
        }
      }

      // First GPS lock in lobby/headStart: broadcast privacy-safe hasLocation flip (lastLocation stays null!)
      if (!hadLocation) {
        this.broadcastState(room);
        return;
      }

      // STRICT PRIVACY: Never broadcast fugitive live coordinates to hunters!
      // Only send updated state back to the fugitive themselves.
      const fugConn = room.connections.get(player.id);
      if (fugConn && fugConn.isOpen) {
        const { state, fugitiveLiveLocation } = this.buildClientState(room, player.id);
        this.sendToClient(fugConn, {
          type: 'stateSync',
          state,
          fugitiveLiveLocation,
        });
      }
      return;
    }

    // Throttle hunter live broadcasts to at most ~1/sec
    if (nowMs - room.lastHunterBroadcastAt >= MIN_LOCATION_BROADCAST_MS) {
      room.lastHunterBroadcastAt = nowMs;
      this.broadcastState(room);
    }
  }

  _handleTriggerManualPing(conn, session, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (room.phase !== 'hunting') {
      this.sendError(conn, 'Handmatige ping kan alleen tijdens de jachtfase.');
      return;
    }
    if (player.role !== 'fugitive' && !player.isHost) {
      this.sendError(conn, 'Alleen de vluchteling of spelleider kan een handmatige ping sturen.');
      return;
    }

    if (player.role === 'fugitive') {
      if (player.isCaught) {
        this.sendError(conn, 'Je bent al gepakt.');
        return;
      }
      const ping = this.emitPingForFugitive(room, player, nowMs, true, true);
      if (!ping) {
        this.sendError(conn, 'Nog geen GPS-locatie bekend.');
        return;
      }
      room.lastActivityAt = nowMs;
      const totalFugitives = room.players.filter((p) => p.role === 'fugitive').length;
      const label = totalFugitives > 1 ? `Ping #${ping.index} van ${player.name}` : `Ping #${ping.index}`;
      this.broadcastAlert(
        room,
        makeAlert('Handmatige GPS-ping!', `${label} staat nu op de kaart.`, 'warning', nowMs),
      );
      this.broadcastState(room);
      return;
    }

    const emitted = this.emitRoundPings(room, nowMs, true);
    if (emitted.length === 0) {
      this.sendError(conn, 'Nog geen GPS-locatie van de vluchteling(en) bekend.');
      return;
    }
    room.lastActivityAt = nowMs;

    this.broadcastAlert(
      room,
      makeAlert(
        'Handmatige GPS-ping!',
        emitted.length > 1 ? `${emitted.length} GPS-pings staan nu op de kaart.` : `Ping #${emitted[0].index} staat nu op de kaart.`,
        'warning',
        nowMs,
      ),
    );
    this.broadcastState(room);
  }

  _handleTriggerChallenge(conn, session, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room } = ctx;

    if (room.phase !== 'hunting') {
      this.sendError(conn, 'Opdrachten kunnen alleen tijdens de jachtfase.');
      return;
    }
    if (!room.settings.randomChallengesEnabled) {
      this.sendError(conn, "Random opdrachten staan uit in dit spel.");
      return;
    }

    room.lastActivityAt = nowMs;
    this.issueRandomChallenge(room, nowMs);
    this.broadcastState(room);
  }

  _handleCompleteChallenge(conn, session, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (room.phase !== 'hunting' || !room.activeChallenge) {
      this.sendError(conn, 'Er is geen actieve opdracht.');
      return;
    }
    if (room.activeChallenge.completedAt !== null) {
      return;
    }

    room.lastActivityAt = nowMs;
    room.activeChallenge.completedByName = player.name;
    room.activeChallenge.completedAt = nowMs;
    appendEvent(room, 'challenge', `${player.name} heeft de opdracht uitgevoerd: ${room.activeChallenge.text}`, nowMs);
    this.broadcastAlert(
      room,
      makeAlert('Opdracht uitgevoerd!', `${player.name} heeft hem keihard gedaan!`, 'success', nowMs),
    );
    this.broadcastState(room);
  }

  _handleRequestCatch(conn, session, msg, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (room.phase !== 'hunting') {
      this.sendError(conn, 'Een vangst kan alleen tijdens de jachtfase worden gemeld.');
      return;
    }
    if (player.role !== 'hunter') {
      this.sendError(conn, 'Alleen jagers kunnen een vangst melden.');
      return;
    }
    if (room.pendingCatch) {
      this.sendError(conn, 'Er staat al een vangstmelding open.');
      return;
    }

    const hunterLoc = Number.isFinite(Number(msg.latitude)) && Number.isFinite(Number(msg.longitude))
      ? { latitude: Number(msg.latitude), longitude: Number(msg.longitude) }
      : player.lastLocation;

    const activeFugitives = room.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
    if (activeFugitives.length === 0) {
      this.sendError(conn, 'Alle vluchtelingen zijn al gepakt.');
      return;
    }

    let targetFugitive = null;
    if (typeof msg.targetFugitiveId === 'string' && msg.targetFugitiveId.length > 0) {
      targetFugitive = activeFugitives.find((p) => p.id === msg.targetFugitiveId) || null;
      if (!targetFugitive) {
        this.sendError(conn, 'Deze vluchteling is niet actief of al gepakt.');
        return;
      }
    } else if (activeFugitives.length === 1) {
      targetFugitive = activeFugitives[0];
    } else if (hunterLoc) {
      let bestDist = Infinity;
      for (const f of activeFugitives) {
        if (!f.lastLocation) continue;
        const d = haversineDistanceMeters(hunterLoc, f.lastLocation);
        if (d < bestDist) {
          bestDist = d;
          targetFugitive = f;
        }
      }
      if (!targetFugitive) targetFugitive = activeFugitives[0];
    } else {
      targetFugitive = activeFugitives[0];
    }

    const distanceMeters = hunterLoc && targetFugitive?.lastLocation
      ? Math.round(haversineDistanceMeters(hunterLoc, targetFugitive.lastLocation))
      : null;

    const note = typeof msg.note === 'string' && msg.note.trim().length > 0
      ? msg.note.trim().slice(0, 140)
      : null;

    room.pendingCatch = {
      id: randomUUID(),
      hunterId: player.id,
      hunterName: player.name,
      targetFugitiveId: targetFugitive.id,
      targetFugitiveName: targetFugitive.name,
      requestedAt: nowMs,
      distanceMeters,
      note,
    };
    room.lastActivityAt = nowMs;

    const totalFugitives = room.players.filter((p) => p.role === 'fugitive').length;
    const targetLabel = totalFugitives > 1 ? ` op ${targetFugitive.name}` : '';
    appendEvent(room, 'catchRequested', `${player.name} meldt een vangst${targetLabel}! Wachten op bevestiging.`, nowMs);
    this.broadcastAlert(
      room,
      makeAlert(
        'Vangst gemeld!',
        totalFugitives > 1
          ? `${player.name} zegt ${targetFugitive.name} gepakt te hebben. Bevestig of wijs af.`
          : `${player.name} zegt je gepakt te hebben. Bevestig of wijs af.`,
        'urgent',
        nowMs,
      ),
    );
    this.broadcastState(room);
  }

  _handleRespondCatch(conn, session, msg, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (!room.pendingCatch) {
      this.sendError(conn, 'Er is geen openstaande vangstmelding.');
      return;
    }

    const forceByHost = msg.forceByHost === true && player.isHost;
    const isTargetFugitive = player.role === 'fugitive'
      && (!room.pendingCatch.targetFugitiveId || player.id === room.pendingCatch.targetFugitiveId);
    if (!isTargetFugitive && !forceByHost) {
      this.sendError(conn, 'Alleen de getargete vluchteling (of de spelleider) kan de vangst beantwoorden.');
      return;
    }

    const accept = msg.accept === true;
    const hunterName = room.pendingCatch.hunterName;
    const targetId = room.pendingCatch.targetFugitiveId;
    const targetPlayer = targetId
      ? room.players.find((p) => p.id === targetId)
      : room.players.find((p) => p.role === 'fugitive' && !p.isCaught);
    const targetName = room.pendingCatch.targetFugitiveName || targetPlayer?.name || 'Vluchteling';
    const totalFugitives = room.players.filter((p) => p.role === 'fugitive').length;
    room.lastActivityAt = nowMs;

    if (accept) {
      if (targetPlayer) targetPlayer.isCaught = true;
      room.pendingCatch = null;
      const remaining = room.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
      if (remaining.length === 0) {
        room.phase = 'finished';
        room.winner = 'hunters';
        room.endReason = 'caught';
        room.finishedAt = nowMs;
        appendEvent(
          room,
          'caught',
          forceByHost
            ? `Vangst geforceerd bevestigd door spelleider (${hunterName} → ${targetName}).`
            : (totalFugitives > 1 ? `Laatste vluchteling ${targetName} is gepakt door ${hunterName}!` : `Vluchteling is gepakt door ${hunterName}!`),
          nowMs,
        );
        this.broadcastAlert(
          room,
          makeAlert(
            'GEPAKT!',
            totalFugitives > 1
              ? `De jagers winnen! Alle vluchtelingen zijn gepakt (laatste: ${targetName}).`
              : `De jagers winnen! ${hunterName} heeft de vluchteling gepakt.`,
            'success',
            nowMs,
          ),
        );
      } else {
        appendEvent(
          room,
          'caught',
          forceByHost
            ? `${targetName} geforceerd gepakt door spelleider (${hunterName}). Nog ${remaining.length} over.`
            : `${targetName} is gepakt door ${hunterName}! Nog ${remaining.length} vluchteling${remaining.length === 1 ? '' : 'en'} over.`,
          nowMs,
        );
        this.broadcastAlert(
          room,
          makeAlert(
            'GEPAKT!',
            `${targetName} is gepakt door ${hunterName}! Nog ${remaining.length} vluchteling${remaining.length === 1 ? '' : 'en'} over.`,
            'warning',
            nowMs,
          ),
        );
      }
    } else {
      room.pendingCatch = null;
      appendEvent(room, 'catchRejected', `Vangstmelding op ${targetName} afgewezen. De jacht gaat door!`, nowMs);
      this.broadcastAlert(
        room,
        makeAlert('Niet gepakt!', 'De vangstmelding is afgewezen. De jacht gaat door!', 'info', nowMs),
      );
    }

    this.broadcastState(room);
  }

  _handleEndGame(conn, session, nowMs) {
    const ctx = this._requireRoom(conn, session);
    if (!ctx) return;
    const { room, player } = ctx;

    if (!player.isHost) {
      this.sendError(conn, 'Alleen de spelleider kan het spel stoppen.');
      return;
    }

    room.phase = 'finished';
    room.pendingCatch = null;
    room.winner = 'none';
    room.endReason = 'cancelled';
    room.finishedAt = nowMs;
    room.lastActivityAt = nowMs;
    appendEvent(room, 'phaseChanged', 'Spel voortijdig beëindigd door de spelleider.', nowMs);
    this.broadcastAlert(
      room,
      makeAlert('Spel beëindigd', 'De spelleider heeft de jacht gestopt.', 'info', nowMs),
    );
    this.broadcastState(room);
  }

  _handleLeaveRoom(session, nowMs) {
    if (!session.roomCode || !session.playerId) return;
    const room = this.rooms.get(session.roomCode);
    const playerId = session.playerId;

    session.roomCode = null;
    session.playerId = null;

    if (!room) return;

    const index = room.players.findIndex((p) => p.id === playerId);
    if (index === -1) return;

    const [removed] = room.players.splice(index, 1);
    room.connections.delete(playerId);

    if (room.players.length === 0) {
      this.rooms.delete(room.roomCode);
      return;
    }

    if (room.pendingCatch && (room.pendingCatch.hunterId === playerId || room.pendingCatch.targetFugitiveId === playerId)) {
      room.pendingCatch = null;
      appendEvent(room, 'catchRejected', `Openstaande vangstmelding geannuleerd omdat ${removed.name} de kamer verliet.`, nowMs);
    }

    if (removed.isHost) {
      room.players[0].isHost = true;
      appendEvent(room, 'system', `${room.players[0].name} is nu de nieuwe spelleider.`, nowMs);
    }

    appendEvent(room, 'system', `${removed.name} heeft de kamer verlaten.`, nowMs);

    if ((room.phase === 'headStart' || room.phase === 'hunting') && removed.role === 'fugitive') {
      const remaining = room.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
      if (remaining.length === 0) {
        room.phase = 'finished';
        room.pendingCatch = null;
        room.winner = 'hunters';
        room.endReason = 'caught';
        room.finishedAt = nowMs;
        appendEvent(room, 'phaseChanged', `${removed.name} heeft het spel verlaten — alle vluchtelingen zijn uit het spel.`, nowMs);
        this.broadcastAlert(
          room,
          makeAlert('Spel afgelopen!', `${removed.name} heeft het spel verlaten — alle vluchtelingen zijn uit het spel.`, 'info', nowMs),
        );
      }
    }

    this.broadcastState(room);
  }

  handleDisconnect(session, conn = null) {
    if (!session.roomCode || !session.playerId) return;
    const room = this.rooms.get(session.roomCode);
    if (!room) return;

    // Ignore stale-socket close/error events when the player has already reconnected on a newer socket
    const currentConn = room.connections.get(session.playerId);
    if (conn && currentConn && currentConn !== conn) return;

    const player = room.players.find((p) => p.id === session.playerId);
    if (!player) return;

    // Keep player slot and room alive across temporary disconnects (including in lobby
    // when mobile browsers suspend the WebSocket while sharing the invite link via WhatsApp).
    // Explicit `leaveRoom` removes the player immediately; abandoned rooms expire via roomIdleTtlMs.
    player.isConnected = false;
    room.lastActivityAt = this.nowFn();
    room.connections.delete(player.id);
    this.broadcastState(room);
  }

  tickAll(nowMs = this.nowFn()) {
    for (const [roomCode, room] of [...this.rooms.entries()]) {
      this.tickRoom(room, nowMs);
      if (room.connections.size === 0 && (nowMs - room.lastActivityAt >= this.roomIdleTtlMs)) {
        this.rooms.delete(roomCode);
      }
    }
  }

  tickRoom(room, nowMs = this.nowFn()) {
    if (room.phase !== 'headStart' && room.phase !== 'hunting') return false;
    let changed = false;

    if (room.phase === 'headStart' && room.headStartEndsAt !== null && nowMs >= room.headStartEndsAt) {
      room.phase = 'hunting';
      changed = true;
      const emitted = this.emitRoundPings(room, nowMs, false);
      room.nextPingAt = room.headStartEndsAt + room.settings.pingIntervalSeconds * 1000;
      while (room.nextPingAt <= nowMs) {
        room.nextPingAt += room.settings.pingIntervalSeconds * 1000;
      }
      appendEvent(room, 'phaseChanged', 'De voorsprong is voorbij! De jacht is geopend!', nowMs);
      this.broadcastAlert(
        room,
        makeAlert(
          'De jacht is geopend!',
          emitted.length > 0
            ? (emitted.length > 1 ? `De voorsprong is voorbij! ${emitted.length} GPS-pings zijn zichtbaar.` : 'De voorsprong is voorbij! Eerste GPS-ping is zichtbaar.')
            : 'De voorsprong is voorbij! Wachten op GPS-signaal.',
          'warning',
          nowMs,
        ),
      );
    }

    if (room.phase === 'hunting' && room.gameEndsAt !== null && nowMs >= room.gameEndsAt) {
      room.phase = 'finished';
      room.pendingCatch = null;
      room.winner = 'fugitive';
      room.endReason = 'timeExpired';
      room.finishedAt = nowMs;
      changed = true;
      const remaining = room.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
      const multipleLeft = remaining.length > 1;
      appendEvent(
        room,
        'phaseChanged',
        multipleLeft ? 'De tijd is om! De vluchtelingen zijn ontsnapt!' : 'De tijd is om! De vluchteling is ontsnapt!',
        nowMs,
      );
      this.broadcastAlert(
        room,
        makeAlert(
          'Tijd is om!',
          multipleLeft
            ? `${remaining.length} vluchtelingen zijn uit handen gebleven en winnen!`
            : 'De vluchteling heeft de jagers voor weten te blijven en wint!',
          'success',
          nowMs,
        ),
      );
    }

    if (room.phase === 'hunting' && room.nextPingAt !== null && nowMs >= room.nextPingAt) {
      const intervalMs = room.settings.pingIntervalSeconds * 1000;
      const emitted = this.emitRoundPings(room, nowMs, false);
      room.nextPingAt += intervalMs;
      while (room.nextPingAt <= nowMs) {
        room.nextPingAt += intervalMs;
      }
      changed = true;
      if (emitted.length > 0) {
        this.broadcastAlert(
          room,
          makeAlert(
            'Nieuwe GPS-ping ontvangen!',
            emitted.length > 1
              ? `${emitted.length} nieuwe GPS-pings staan op de kaart.`
              : `Ping #${emitted[0].index} van ${emitted[0].playerName || 'de vluchteling'} staat op de kaart.`,
            'warning',
            nowMs,
          ),
        );
      }
    }

    if (changed) {
      room.lastActivityAt = nowMs;
      this.broadcastState(room);
    }
    return changed;
  }
}
