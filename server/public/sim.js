export const EARTH_RADIUS_METERS = 6371000;

export const UTRECHT_ROUTE = [
  { latitude: 52.0894, longitude: 5.1102, accuracyMeters: 6 }, // Utrecht Centraal
  { latitude: 52.0920, longitude: 5.1145, accuracyMeters: 8 }, // Vredenburg
  { latitude: 52.0933, longitude: 5.1183, accuracyMeters: 7 }, // Neude
  { latitude: 52.0907, longitude: 5.1214, accuracyMeters: 6 }, // Domplein
  { latitude: 52.0858, longitude: 5.1219, accuracyMeters: 8 }, // Oudegracht Zuid
  { latitude: 52.0819, longitude: 5.1243, accuracyMeters: 7 }, // Ledig Erf
  { latitude: 52.0850, longitude: 5.1342, accuracyMeters: 9 }, // Oosterspoorbaan
  { latitude: 52.0891, longitude: 5.1379, accuracyMeters: 8 }, // Wilhelminapark
  { latitude: 52.0954, longitude: 5.1332, accuracyMeters: 7 }, // Wittevrouwen
  { latitude: 52.0972, longitude: 5.1258, accuracyMeters: 6 }, // Griftpark
  { latitude: 52.0947, longitude: 5.1165, accuracyMeters: 8 }, // Janskerkhof / Drift
];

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

export const PRESETS = [
  {
    id: 'stukTVKlassiek',
    name: 'StukTV Klassiek',
    subtitle: '4u • 20m voorsprong • ping 10m',
    settings: {
      gameDurationSeconds: 14400,
      headStartSeconds: 1200,
      pingIntervalSeconds: 600,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      randomChallengesEnabled: false,
      preset: 'stukTVKlassiek',
    },
  },
  {
    id: 'kortAvondspel',
    name: 'Kort Avondspel',
    subtitle: '2u • 15m voorsprong • ping 7m',
    settings: {
      gameDurationSeconds: 7200,
      headStartSeconds: 900,
      pingIntervalSeconds: 420,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      randomChallengesEnabled: false,
      preset: 'kortAvondspel',
    },
  },
  {
    id: 'snelPotje',
    name: 'Snel Potje',
    subtitle: '1u • 10m voorsprong • ping 5m',
    settings: {
      gameDurationSeconds: 3600,
      headStartSeconds: 600,
      pingIntervalSeconds: 300,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 15,
      showHuntersToFugitive: false,
      randomChallengesEnabled: false,
      preset: 'snelPotje',
    },
  },
  {
    id: 'evasRegels',
    name: "Eva's regels",
    subtitle: '2u • 2m voorsprong • ping 5m • 🐔 opdrachten',
    settings: {
      gameDurationSeconds: 7200,
      headStartSeconds: 120,
      pingIntervalSeconds: 300,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      randomChallengesEnabled: true,
      preset: 'evasRegels',
    },
  },
  {
    id: 'demoSneltest',
    name: 'Demo / Sneltest',
    subtitle: '10m • 30s voorsprong • ping 20s',
    settings: {
      gameDurationSeconds: 600,
      headStartSeconds: 30,
      pingIntervalSeconds: 20,
      catchRadiusMeters: 60,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      randomChallengesEnabled: false,
      preset: 'demoSneltest',
    },
  },
];

export function getPresetSettings(presetId) {
  const found = PRESETS.find((p) => p.id === presetId) || PRESETS[0];
  return { ...found.settings };
}

export function geoDistanceMeters(a, b) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const dLat = toRad(b.latitude - a.latitude);
  const dLon = toRad(b.longitude - a.longitude);
  const lat1 = toRad(a.latitude);
  const lat2 = toRad(b.latitude);
  const sLat = Math.sin(dLat / 2);
  const sLon = Math.sin(dLon / 2);
  const h = sLat * sLat + Math.cos(lat1) * Math.cos(lat2) * sLon * sLon;
  return 2 * EARTH_RADIUS_METERS * Math.asin(Math.min(1, Math.sqrt(h)));
}

export function geoBearingDegrees(a, b) {
  const toRad = (deg) => (deg * Math.PI) / 180;
  const lat1 = toRad(a.latitude);
  const lat2 = toRad(b.latitude);
  const dLon = toRad(b.longitude - a.longitude);
  const y = Math.sin(dLon) * Math.cos(lat2);
  const x = Math.cos(lat1) * Math.sin(lat2) - Math.sin(lat1) * Math.cos(lat2) * Math.cos(dLon);
  return ((Math.atan2(y, x) * 180) / Math.PI + 360) % 360;
}

export function compassDirectionDutch(degrees) {
  const norm = ((degrees % 360) + 360) % 360;
  const dirs = ['N', 'NO', 'O', 'ZO', 'Z', 'ZW', 'W', 'NW'];
  return dirs[Math.floor((norm + 22.5) / 45) % dirs.length];
}

export function geoInterpolate(a, b, t) {
  const f = Math.max(0, Math.min(1, t));
  return {
    latitude: a.latitude + (b.latitude - a.latitude) * f,
    longitude: a.longitude + (b.longitude - a.longitude) * f,
    accuracyMeters: a.accuracyMeters ?? 8,
  };
}

export function geoMove(start, bearingDegrees, distanceMeters) {
  const ang = distanceMeters / EARTH_RADIUS_METERS;
  const brng = (bearingDegrees * Math.PI) / 180;
  const lat1 = (start.latitude * Math.PI) / 180;
  const lon1 = (start.longitude * Math.PI) / 180;
  const lat2 = Math.asin(
    Math.sin(lat1) * Math.cos(ang) + Math.cos(lat1) * Math.sin(ang) * Math.cos(brng),
  );
  const lon2 = lon1 + Math.atan2(
    Math.sin(brng) * Math.sin(ang) * Math.cos(lat1),
    Math.cos(ang) - Math.sin(lat1) * Math.sin(lat2),
  );
  return {
    latitude: (lat2 * 180) / Math.PI,
    longitude: (lon2 * 180) / Math.PI,
    accuracyMeters: start.accuracyMeters ?? 6,
  };
}

export function formatDistanceDutch(meters) {
  if (meters < 1000) return `${Math.round(meters)} m`;
  return `${(meters / 1000).toFixed(1).replace('.', ',')} km`;
}

export function formatDuration(seconds) {
  const total = Math.max(0, Math.ceil(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const pad = (n) => String(n).padStart(2, '0');
  return h > 0 ? `${pad(h)}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}

export function formatDurationDutch(seconds) {
  const total = Math.max(0, Math.round(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const parts = [];
  if (h > 0) parts.push(`${h} uur`);
  if (m > 0) parts.push(`${m} min`);
  if (s > 0 || parts.length === 0) parts.push(`${s} sec`);
  return parts.join(' ');
}

export function getRuleSections(settings) {
  const total = formatDuration(settings.gameDurationSeconds);
  const head = formatDuration(settings.headStartSeconds);
  const interval = formatDuration(settings.pingIntervalSeconds);
  const hunterVisibility = settings.showHuntersToFugitive
    ? 'In dit spel ziet de vluchteling wél de live posities van de jagers.'
    : 'Klassieke StukTV-regel: de vluchteling ziet de jagers NIET op de kaart.';

  const sections = [
    {
      title: '1. Doel van het spel',
      summary: `Eén of meerdere vluchtelingen/teams proberen uit handen te blijven van de jagers gedurende ${total}.`,
      bullets: [
        'De vluchtelingen winnen als de klok afloopt terwijl minstens één speler/team nog vrij is.',
        settings.catchRadiusMeters === 0
          ? 'De jagers winnen zodra alle vluchtelingen fysiek zijn aangetikt en bevestigd.'
          : 'De jagers winnen zodra alle vluchtelingen binnen de vangststraal zijn getikt en bevestigd.',
        'Elke vluchteling/team krijgt een eigen gekleurde GPS-ping met naam op de kaart.',
      ],
    },
    {
      title: '2. Voorsprong',
      summary: `Na het startsignaal krijgt de vluchteling ${head} voorsprong.`,
      bullets: [
        'Tijdens de voorsprong worden er nog geen GPS-pings verzonden.',
        'Jagers wachten op het startpunt tot de voorsprong voorbij is.',
        'Zodra de voorsprong afloopt, verschijnt direct GPS-ping #1.',
      ],
    },
    {
      title: '3. GPS-locatiepings',
      summary: `Tijdens de jacht ontvangen jagers elke ${interval} een GPS-ping van de vluchteling.`,
      bullets: [
        'De live locatie van de vluchteling blijft altijd verborgen voor jagers.',
        'De oranje cirkel rond de laatste ping groeit mee met de verstreken tijd.',
        hunterVisibility,
      ],
    },
    {
      title: '4. Vervoermiddelen',
      summary: `De vluchteling mag maximaal ${settings.maxVehicleMinutes} minuten achter elkaar hetzelfde voertuig gebruiken.`,
      bullets: [
        "Geen vooraf klaargezette eigen auto's of handlangers.",
        'Liften, fietsen en OV zijn toegestaan binnen de tijdslimiet.',
        'Wissel na afloop van voertuigtype.',
      ],
    },
    {
      title: '5. Vangst & Verificatie',
      summary: settings.catchRadiusMeters === 0
        ? 'Een vangst telt alleen wanneer een jager de vluchteling fysiek aantikt.'
        : `Een vangst telt wanneer een jager de vluchteling aantikt of binnen ${settings.catchRadiusMeters} m staat.`,
      bullets: [
        "De jager tikt op 'Vangst' in de app.",
        'De vluchteling bevestigt of wijst de vangst direct af.',
        'Bij geen reactie kan de spelleider geforceerd bevestigen.',
      ],
    },
    {
      title: '6. Veiligheid & Fair Play',
      summary: 'Jachtseizoen speel je met gezond verstand en respect voor anderen.',
      bullets: [
        'Houd je altijd aan de verkeersregels — niet op je telefoon kijken tijdens het rijden.',
        'Betreed geen verboden of privéterreinen.',
        'Start met een volle batterij of powerbank.',
      ],
    },
  ];

  if (settings.randomChallengesEnabled) {
    sections.push({
      title: "7. Eva's random opdrachten 🐔",
      summary: 'Bij elke GPS-ping krijgen jullie een keiharde random dierenopdracht!',
      bullets: [
        'Voorbeelden: doe een haan, duif, hond of kat na — allemaal HEEL HARD!',
        "Tik op 'Uitgevoerd' zodra je hem hebt gedaan, of op 'Nieuwe' voor een andere opdracht.",
        'Hoe harder je hem doet, hoe groter de kans dat de anderen je horen!',
      ],
    });
  }

  return sections;
}

function uid() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return `id-${Math.random().toString(36).slice(2)}-${Date.now()}`;
}

export class LocalSimulatedClient {
  constructor({ localRole = 'hunter', presetId = 'demoSneltest', playerName = 'Speler', onEvent }) {
    this.localPlayerId = 'sim-local';
    this.localRole = localRole;
    this.playerName = playerName;
    this.onEvent = onEvent;
    this.speed = presetId === 'demoSneltest' ? 5 : 10;
    this.clockMs = Date.now();
    this.routeIndex = 0;
    this.segmentProgress = 0;
    this.fugitiveLoc = { ...UTRECHT_ROUTE[0], timestamp: this.clockMs };
    this.fugitiveRoutes = new Map();
    this.fugitiveLocs = new Map();
    this.hunterLocs = new Map();
    this.timerId = null;
    this.aiCatchTimer = null;

    const settings = getPresetSettings(presetId);
    const players = [
      { id: this.localPlayerId, name: playerName, role: localRole, isHost: true, isConnected: true, isCaught: false, lastLocation: null },
    ];
    if (localRole === 'hunter') {
      players.push({ id: 'ai-fugitive', name: 'Max (Vluchteling)', role: 'fugitive', isHost: false, isConnected: true, isCaught: false, lastLocation: null });
      players.push({ id: 'ai-hunter-1', name: 'Sanne (AI)', role: 'hunter', isHost: false, isConnected: true, isCaught: false, lastLocation: null });
    } else {
      players.push({ id: 'ai-hunter-1', name: 'Sanne (AI)', role: 'hunter', isHost: false, isConnected: true, isCaught: false, lastLocation: null });
      players.push({ id: 'ai-hunter-2', name: 'Daan (AI)', role: 'hunter', isHost: false, isConnected: true, isCaught: false, lastLocation: null });
    }

    this.usedChallengeIndices = [];

    this.state = {
      roomCode: 'SIMUL1',
      phase: 'lobby',
      settings,
      players,
      pings: [],
      pendingCatch: null,
      activeChallenge: null,
      events: [{ id: uid(), timestamp: this.clockMs, kind: 'system', message: `${playerName} startte de simulatiemodus.` }],
      startedAt: null,
      headStartEndsAt: null,
      gameEndsAt: null,
      nextPingAt: null,
      winner: null,
      endReason: null,
      finishedAt: null,
    };

    this._setupPositions();
  }

  start() {
    this.onEvent({ type: 'welcome', playerId: this.localPlayerId, roomCode: this.state.roomCode });
    this._emitState();
  }

  stop() {
    if (this.timerId !== null) {
      clearInterval(this.timerId);
      this.timerId = null;
    }
    if (this.aiCatchTimer !== null) {
      clearTimeout(this.aiCatchTimer);
      this.aiCatchTimer = null;
    }
  }

  setSpeed(speed) {
    this.speed = Math.max(1, Math.min(60, Number(speed) || 5));
  }

  getClockMs() {
    return this.clockMs;
  }

  send(msg) {
    switch (msg.type) {
      case 'updateSettings':
        if (this.state.phase === 'lobby') {
          this.state.settings = { ...this.state.settings, ...msg.settings };
          this._emitEvent('system', 'Spelinstellingen bijgewerkt.');
          this._emitState();
        }
        break;
      case 'assignRole': {
        if (this.state.phase !== 'lobby') return;
        const target = this.state.players.find((p) => p.id === msg.targetPlayerId);
        if (!target) return;
        target.role = msg.role;
        target.isCaught = false;
        this.localRole = this.state.players.find((p) => p.id === this.localPlayerId)?.role || 'hunter';
        this._setupPositions();
        this._emitEvent('system', `${target.name} is nu ${msg.role === 'fugitive' ? 'Vluchteling' : 'Jager'}.`);
        this._emitState();
        break;
      }
      case 'startGame': {
        const hasFug = this.state.players.some((p) => p.role === 'fugitive');
        const hasHunt = this.state.players.some((p) => p.role === 'hunter');
        if (!hasFug || !hasHunt) return;
        for (const p of this.state.players) p.isCaught = false;
        this._setupPositions();
        this.state.pings = [];
        this.state.pendingCatch = null;
        this.state.activeChallenge = null;
        this.usedChallengeIndices = [];
        this.state.winner = null;
        this.state.endReason = null;
        this.state.finishedAt = null;
        this.state.startedAt = this.clockMs;
        this.state.gameEndsAt = this.clockMs + this.state.settings.gameDurationSeconds * 1000;

        if (this.state.settings.headStartSeconds > 0) {
          this.state.phase = 'headStart';
          this.state.headStartEndsAt = this.clockMs + this.state.settings.headStartSeconds * 1000;
          this.state.nextPingAt = this.state.headStartEndsAt;
          this._emitEvent('phaseChanged', 'Jachtseizoen gestart! De vluchteling heeft voorsprong.');
          this._emitAlert('Jachtseizoen gestart!', `Voorsprong van ${formatDurationDutch(this.state.settings.headStartSeconds)}.`, 'info');
        } else {
          this.state.phase = 'hunting';
          this.state.headStartEndsAt = this.clockMs;
          this._appendPing(false);
          this.state.nextPingAt = this.clockMs + this.state.settings.pingIntervalSeconds * 1000;
          this._emitEvent('phaseChanged', 'De jacht is direct geopend!');
          this._emitAlert('De jacht is geopend!', 'Eerste GPS-ping is direct verzonden.', 'warning');
        }

        this._emitState();
        this._startLoop();
        break;
      }
      case 'triggerManualPing':
        if (this.state.phase === 'hunting') {
          const ping = this._appendPing(true);
          this._emitAlert('Handmatige GPS-ping!', `Ping #${ping.index} staat nu op de kaart.`, 'warning');
          this._emitState();
        }
        break;
      case 'triggerChallenge':
        if (this.state.phase === 'hunting' && this.state.settings.randomChallengesEnabled) {
          this._issueChallenge();
          this._emitState();
        }
        break;
      case 'completeChallenge':
        if (this.state.phase === 'hunting' && this.state.activeChallenge && !this.state.activeChallenge.completedAt) {
          const local = this.state.players.find((p) => p.id === this.localPlayerId);
          this.state.activeChallenge.completedByName = local?.name || 'Speler';
          this.state.activeChallenge.completedAt = this.clockMs;
          this._emitEvent('challenge', `${this.state.activeChallenge.completedByName} voerde de opdracht uit!`);
          this._emitAlert('Opdracht uitgevoerd!', 'Lekker bezig — keihard gedaan!', 'success');
          this._emitState();
        }
        break;
      case 'requestCatch': {
        if (this.state.phase !== 'hunting' || this.state.pendingCatch) return;
        const local = this.state.players.find((p) => p.id === this.localPlayerId);
        if (!local || local.role !== 'hunter') return;
        const activeFugs = this.state.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
        if (activeFugs.length === 0) return;
        const target = (msg.targetFugitiveId && activeFugs.find((p) => p.id === msg.targetFugitiveId)) || activeFugs[0];
        const fLoc = this.fugitiveLocs.get(target.id) || this.fugitiveLoc;
        const hLoc = this.hunterLocs.get(local.id) || local.lastLocation;
        const dist = hLoc ? Math.round(geoDistanceMeters(hLoc, fLoc)) : null;
        this.state.pendingCatch = {
          id: uid(),
          hunterId: local.id,
          hunterName: local.name,
          targetFugitiveId: target.id,
          targetFugitiveName: target.name,
          requestedAt: this.clockMs,
          distanceMeters: dist,
          note: (msg.note || '').trim() || null,
        };
        this._emitEvent('catchRequested', `${local.name} meldt een vangst op ${target.name}!`);
        this._emitAlert('Vangst gemeld!', `${local.name} wacht op bevestiging van ${target.name}.`, 'urgent');
        this._emitState();

        if (target.id.startsWith('ai-')) {
          const accept = dist === null || dist <= Math.max(this.state.settings.catchRadiusMeters, 300) || Boolean(msg.note);
          this.aiCatchTimer = setTimeout(() => {
            if (!this.state.pendingCatch) return;
            this._resolveCatch(accept, target.id, false);
          }, 1500);
        }
        break;
      }
      case 'respondCatch':
        if (this.state.pendingCatch) {
          this._resolveCatch(Boolean(msg.accept), this.localPlayerId, Boolean(msg.forceByHost));
        }
        break;
      case 'endGame':
        this.stop();
        this.state.phase = 'finished';
        this.state.pendingCatch = null;
        this.state.winner = 'none';
        this.state.endReason = 'cancelled';
        this.state.finishedAt = this.clockMs;
        this._emitEvent('phaseChanged', 'Simulatie gestopt.');
        this._emitAlert('Spel beëindigd', 'De simulatie is gestopt.', 'info');
        this._emitState();
        break;
      case 'leaveRoom':
        this.stop();
        break;
      default:
        break;
    }
  }

  simulateCatchProximity() {
    if (this.state.phase !== 'hunting') return;
    const local = this.state.players.find((p) => p.id === this.localPlayerId);
    if (local && local.role === 'hunter') {
      const near = { ...geoMove(this.fugitiveLoc, 45, 18), timestamp: this.clockMs };
      this.hunterLocs.set(local.id, near);
      local.lastLocation = near;
      this._emitAlert('In vangstbereik!', "Je staat nu op 18 m van de vluchteling — tik op 'Vangst' om te melden.", 'warning');
      this._emitState();
      return;
    }

    const aiHunter = this.state.players.find((p) => p.role === 'hunter');
    const target = this.state.players.find((p) => p.id === this.localPlayerId && p.role === 'fugitive' && !p.isCaught);
    if (aiHunter && target && !this.state.pendingCatch) {
      const fLoc = this.fugitiveLocs.get(target.id) || this.fugitiveLoc;
      const near = { ...geoMove(fLoc, 45, 18), timestamp: this.clockMs };
      this.hunterLocs.set(aiHunter.id, near);
      aiHunter.lastLocation = near;
      this.state.pendingCatch = {
        id: uid(),
        hunterId: aiHunter.id,
        hunterName: aiHunter.name,
        targetFugitiveId: target.id,
        targetFugitiveName: target.name,
        requestedAt: this.clockMs,
        distanceMeters: 18,
        note: 'Gepakt op de Gracht!',
      };
      this._emitEvent('catchRequested', `${aiHunter.name} meldt een vangst!`);
      this._emitAlert('Vangst gemeld!', `${aiHunter.name} zegt je gepakt te hebben!`, 'urgent');
      this._emitState();
    }
  }

  _setupPositions() {
    this.routeIndex = 0;
    this.segmentProgress = 0;
    this.fugitiveLoc = { ...UTRECHT_ROUTE[0], timestamp: this.clockMs };
    this.fugitiveRoutes.clear();
    this.fugitiveLocs.clear();
    this.hunterLocs.clear();
    const offsets = [[-0.0005, -0.0006], [0.0004, -0.0008], [-0.0003, 0.0005]];
    let hunterIdx = 0;
    let fugIdx = 0;
    for (const p of this.state.players) {
      if (p.role === 'fugitive') {
        const startRouteIdx = (fugIdx * 4) % UTRECHT_ROUTE.length;
        this.fugitiveRoutes.set(p.id, { routeIndex: startRouteIdx, segmentProgress: 0 });
        const fLoc = { ...UTRECHT_ROUTE[startRouteIdx], timestamp: this.clockMs };
        this.fugitiveLocs.set(p.id, fLoc);
        p.lastLocation = { ...fLoc };
        if (fugIdx === 0) {
          this.routeIndex = startRouteIdx;
          this.fugitiveLoc = { ...fLoc };
        }
        fugIdx += 1;
      } else {
        const off = offsets[hunterIdx % offsets.length];
        const loc = {
          latitude: UTRECHT_ROUTE[0].latitude + off[0],
          longitude: UTRECHT_ROUTE[0].longitude + off[1],
          accuracyMeters: 6,
          timestamp: this.clockMs,
        };
        this.hunterLocs.set(p.id, loc);
        p.lastLocation = loc;
        hunterIdx += 1;
      }
    }
  }

  _startLoop() {
    if (this.timerId !== null) clearInterval(this.timerId);
    this.timerId = setInterval(() => this._step(0.25), 250);
  }

  _step(realSeconds) {
    if (this.state.phase !== 'headStart' && this.state.phase !== 'hunting') {
      this.stop();
      return;
    }
    const delta = realSeconds * this.speed;
    this.clockMs += delta * 1000;

    this._advanceFugitive(delta);
    for (const p of this.state.players) {
      if (p.role === 'fugitive') {
        const loc = this.fugitiveLocs.get(p.id);
        if (loc) p.lastLocation = { ...loc };
      }
    }

    if (this.state.phase === 'hunting') {
      this._advanceHunters(delta);
    }

    if (this.state.phase === 'headStart' && this.clockMs >= this.state.headStartEndsAt) {
      this.state.phase = 'hunting';
      const first = this._appendPing(false);
      let next = this.state.headStartEndsAt + this.state.settings.pingIntervalSeconds * 1000;
      while (next <= this.clockMs) next += this.state.settings.pingIntervalSeconds * 1000;
      this.state.nextPingAt = next;
      this._emitEvent('phaseChanged', 'De voorsprong is voorbij! De jacht is geopend!');
      this._emitAlert('De jacht is geopend!', `Eerste GPS-ping #${first.index} staat op de kaart.`, 'warning');
    }

    if (this.state.phase === 'hunting' && this.clockMs >= this.state.gameEndsAt) {
      this.state.phase = 'finished';
      this.state.pendingCatch = null;
      this.state.winner = 'fugitive';
      this.state.endReason = 'timeExpired';
      this.state.finishedAt = this.clockMs;
      this._emitEvent('phaseChanged', 'De tijd is om! De vluchteling is ontsnapt!');
      this._emitAlert('Tijd is om!', 'De vluchteling heeft de jagers voor weten te blijven!', 'success');
      this._emitState();
      this.stop();
      return;
    }

    if (this.state.phase === 'hunting' && this.clockMs >= this.state.nextPingAt) {
      const intervalMs = this.state.settings.pingIntervalSeconds * 1000;
      const ping = this._appendPing(false);
      let next = this.state.nextPingAt + intervalMs;
      while (next <= this.clockMs) next += intervalMs;
      this.state.nextPingAt = next;
      this._emitAlert('Nieuwe GPS-ping ontvangen!', `Ping #${ping.index} staat nu op de kaart.`, 'warning');
    }

    this._emitState();
  }

  _advanceFugitive(deltaSeconds) {
    const route = UTRECHT_ROUTE;
    let first = true;
    for (const p of this.state.players) {
      if (p.role !== 'fugitive' || p.isCaught) continue;
      let progress = this.fugitiveRoutes.get(p.id) || { routeIndex: 0, segmentProgress: 0 };
      let remaining = 2.6 * deltaSeconds;
      while (remaining > 0) {
        const cur = route[progress.routeIndex];
        const nextIdx = (progress.routeIndex + 1) % route.length;
        const nxt = route[nextIdx];
        const segLen = Math.max(1, geoDistanceMeters(cur, nxt));
        const leftInSeg = segLen * (1 - progress.segmentProgress);
        if (remaining < leftInSeg) {
          progress.segmentProgress += remaining / segLen;
          remaining = 0;
        } else {
          remaining -= leftInSeg;
          progress.routeIndex = nextIdx;
          progress.segmentProgress = 0;
        }
      }
      this.fugitiveRoutes.set(p.id, progress);
      const start = route[progress.routeIndex];
      const end = route[(progress.routeIndex + 1) % route.length];
      const loc = { ...geoInterpolate(start, end, progress.segmentProgress), timestamp: this.clockMs };
      this.fugitiveLocs.set(p.id, loc);
      if (first) {
        this.routeIndex = progress.routeIndex;
        this.segmentProgress = progress.segmentProgress;
        this.fugitiveLoc = loc;
        first = false;
      }
    }
  }

  _advanceHunters(deltaSeconds) {
    const latestPing = this.state.pings[this.state.pings.length - 1];
    if (!latestPing) return;
    let idx = 0;
    for (const p of this.state.players) {
      if (p.role !== 'hunter') {
        idx += 1;
        continue;
      }
      const cur = this.hunterLocs.get(p.id) || UTRECHT_ROUTE[0];
      const target = p.id === this.localPlayerId
        ? latestPing.coordinate
        : geoMove(latestPing.coordinate, (idx * 135) % 360, 45);
      const dist = geoDistanceMeters(cur, target);
      const step = 3.1 * deltaSeconds;
      const next = dist <= Math.max(10, step)
        ? geoMove(target, ((this.clockMs / 1000) * 12 + idx * 120) % 360, 28)
        : geoMove(cur, geoBearingDegrees(cur, target), step);
      const dated = { ...next, accuracyMeters: 6, timestamp: this.clockMs };
      this.hunterLocs.set(p.id, dated);
      p.lastLocation = dated;
      idx += 1;
    }
  }

  _appendPing(isManual) {
    const activeFugs = this.state.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
    const totalFugs = this.state.players.filter((p) => p.role === 'fugitive').length;
    let firstPing = null;
    for (const fug of activeFugs) {
      const loc = this.fugitiveLocs.get(fug.id) || this.fugitiveLoc;
      const index = this.state.pings.filter((p) => p.playerId === fug.id).length + 1;
      const ping = {
        id: uid(),
        index,
        playerId: fug.id,
        playerName: fug.name,
        coordinate: {
          latitude: loc.latitude,
          longitude: loc.longitude,
          accuracyMeters: loc.accuracyMeters ?? 8,
          timestamp: this.clockMs,
        },
        timestamp: this.clockMs,
        isManual,
      };
      this.state.pings.push(ping);
      if (!firstPing) firstPing = ping;
      const nameSuffix = totalFugs > 1 ? ` van ${fug.name}` : '';
      this._emitEvent('ping', isManual ? `Handmatige GPS-ping #${index}${nameSuffix} verzonden.` : `Nieuwe GPS-ping #${index}${nameSuffix} ontvangen!`);
    }
    if (firstPing && this.state.settings.randomChallengesEnabled && this.state.phase === 'hunting') {
      this._issueChallenge();
    }
    return firstPing || this.state.pings[this.state.pings.length - 1];
  }

  _issueChallenge() {
    if (this.usedChallengeIndices.length >= EVAS_CHALLENGES.length) {
      this.usedChallengeIndices = [];
    }
    const available = [];
    for (let i = 0; i < EVAS_CHALLENGES.length; i += 1) {
      if (!this.usedChallengeIndices.includes(i)) available.push(i);
    }
    const chosen = available[Math.floor(Math.random() * available.length)];
    this.usedChallengeIndices.push(chosen);
    const text = EVAS_CHALLENGES[chosen];
    this.state.activeChallenge = {
      id: uid(),
      text,
      issuedAt: this.clockMs,
      completedByName: null,
      completedAt: null,
    };
    this._emitEvent('challenge', `Nieuwe opdracht: ${text}`);
    this._emitAlert("🎭 Eva's opdracht!", text, 'warning');
    return this.state.activeChallenge;
  }

  _resolveCatch(accept, byId, forceByHost) {
    const pending = this.state.pendingCatch;
    if (!pending) return;
    const actor = this.state.players.find((p) => p.id === byId);
    const isTarget = actor && actor.role === 'fugitive' && (!pending.targetFugitiveId || actor.id === pending.targetFugitiveId);
    if (!actor || (!isTarget && !(forceByHost && actor.isHost))) return;

    const target = this.state.players.find((p) => p.id === pending.targetFugitiveId)
      || this.state.players.find((p) => p.role === 'fugitive' && !p.isCaught);
    const targetName = pending.targetFugitiveName || target?.name || 'Vluchteling';
    this.state.pendingCatch = null;
    if (accept) {
      if (target) target.isCaught = true;
      const remaining = this.state.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
      if (remaining.length === 0) {
        this.state.phase = 'finished';
        this.state.winner = 'hunters';
        this.state.endReason = 'caught';
        this.state.finishedAt = this.clockMs;
        this._emitEvent('caught', `Alle vluchtelingen zijn gepakt! Laatste: ${targetName} (${pending.hunterName}).`);
        this._emitAlert('GEPAKT!', `De jagers winnen! ${pending.hunterName} heeft ${targetName} gepakt.`, 'success');
        this.stop();
      } else {
        this._emitEvent('caught', `${targetName} is gepakt door ${pending.hunterName}! Nog ${remaining.length} over.`);
        this._emitAlert('GEPAKT!', `${targetName} is gepakt door ${pending.hunterName}! Nog ${remaining.length} over.`, 'warning');
      }
    } else {
      this._emitEvent('catchRejected', `Vangstmelding op ${targetName} afgewezen. De jacht gaat door!`);
      this._emitAlert('Niet gepakt!', 'De vangstmelding is afgewezen. De jacht gaat door!', 'info');
    }
    this._emitState();
  }

  _emitEvent(kind, message) {
    this.state.events.push({ id: uid(), timestamp: this.clockMs, kind, message });
    if (this.state.events.length > 80) this.state.events.splice(0, this.state.events.length - 80);
  }

  _emitAlert(title, body, severity = 'info') {
    this.onEvent({ type: 'alert', alert: { id: uid(), title, body, severity, timestamp: this.clockMs } });
  }

  _emitState() {
    const viewerIsFug = this.state.players.find((p) => p.id === this.localPlayerId)?.role === 'fugitive';
    const players = this.state.players.map((p) => {
      let lastLocation = null;
      if (p.id === this.localPlayerId) {
        lastLocation = p.lastLocation ? { ...p.lastLocation } : null;
      } else if (p.role === 'fugitive') {
        lastLocation = null;
      } else if (!viewerIsFug || this.state.settings.showHuntersToFugitive) {
        lastLocation = p.lastLocation ? { ...p.lastLocation } : null;
      }
      return { ...p, lastLocation };
    });

    const localObj = this.state.players.find((p) => p.id === this.localPlayerId);
    const localLive = localObj?.role === 'fugitive' ? (this.fugitiveLocs.get(localObj.id) || this.fugitiveLoc) : null;
    this.onEvent({
      type: 'stateSync',
      fugitiveLiveLocation: localLive ? { ...localLive } : null,
      state: {
        ...this.state,
        settings: { ...this.state.settings },
        players,
        pings: this.state.pings.map((p) => ({ ...p, coordinate: { ...p.coordinate } })),
        pendingCatch: this.state.pendingCatch ? { ...this.state.pendingCatch } : null,
        activeChallenge: this.state.activeChallenge ? { ...this.state.activeChallenge } : null,
        events: this.state.events.slice(-50).map((e) => ({ ...e })),
      },
    });
  }
}
