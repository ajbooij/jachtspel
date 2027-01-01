import {
  PRESETS,
  geoDistanceMeters,
  geoBearingDegrees,
  compassDirectionDutch,
  formatDistanceDutch,
  formatDuration,
  getRuleSections,
  LocalSimulatedClient,
} from '/sim.js?v=11';

const FUGITIVE_COLORS = ['#FF5A1F', '#BF5AF2', '#FFD60A', '#30D158', '#FF2D55', '#64D2FF'];

function fugitiveColor(session, playerId) {
  const fugitives = (session?.players || []).filter((p) => p.role === 'fugitive');
  const idx = fugitives.findIndex((p) => p.id === playerId);
  return FUGITIVE_COLORS[(idx >= 0 ? idx : 0) % FUGITIVE_COLORS.length];
}

function groupPingsByFugitive(pings) {
  const groups = new Map();
  for (const ping of (pings || [])) {
    const key = ping.playerId || 'default';
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(ping);
  }
  return groups;
}

function isTargetOfPendingCatch(s) {
  const pending = s?.pendingCatch;
  if (!pending) return false;
  if (pending.targetFugitiveId) return appState.localPlayerId === pending.targetFugitiveId;
  return localRole() === 'fugitive';
}

const STORAGE_KEYS = {
  playerName: 'jachtseizoen.playerName',
  lastRoomCode: 'jachtseizoen.lastRoomCode',
  lastPlayerId: 'jachtseizoen.lastPlayerId',
};

const appState = {
  playerName: localStorage.getItem(STORAGE_KEYS.playerName) || 'Speler',
  lastRoomCode: localStorage.getItem(STORAGE_KEYS.lastRoomCode) || null,
  lastPlayerId: localStorage.getItem(STORAGE_KEYS.lastPlayerId) || null,
  localPlayerId: null,
  session: null,
  fugitiveLiveLocation: null,
  isSimulation: false,
  simRole: 'hunter',
  simPreset: 'demoSneltest',
  simSpeed: 5,
  simClient: null,
  ws: null,
  connectionStatus: 'idle', // idle | connecting | connected | disconnected
  manualClose: false,
  watchId: null,
  latestGps: null,
  gpsStatusText: '',
  wakeLock: null,
  warnedNextPingAt: null,
  selectedPingId: null,
  hasCenteredGameMap: false,
  toastTimer: null,
  uiTimer: null,
  audioCtx: null,
  historyTab: 'pings',
  heartbeatTimer: null,
  reconnectTimer: null,
  reconnectAttempt: 0,
  lastInitialPayload: null,
  wakeRetryDone: false,
  renderedCatchKey: null,
  lastRadiusUpdateMs: 0,
  selectedCatchTargetId: null,
  lastGpsFixAt: 0,
  lastGpsSentAt: 0,
  gpsError: null,
  gpsRefreshTimer: null,
  focusedFugitiveId: null,
  lastFugitivesStripKey: null,
};

// DOM references
const $ = (id) => document.getElementById(id);
const views = {
  home: $('view-home'),
  lobby: $('view-lobby'),
  game: $('view-game'),
  gameover: $('view-gameover'),
};

let gameMap = null;
let gameMapLayers = null;
let searchCircleLayers = [];
let gameoverMap = null;
let gameoverLayers = null;

function escapeHtml(str) {
  return String(str ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function nowMs() {
  return appState.isSimulation && appState.simClient ? appState.simClient.getClockMs() : Date.now();
}

function localPlayer() {
  if (!appState.session || !appState.localPlayerId) return null;
  return appState.session.players.find((p) => p.id === appState.localPlayerId) || null;
}

function localRole() {
  return localPlayer()?.role || 'hunter';
}

function isLocalHost() {
  return Boolean(localPlayer()?.isHost);
}

function viewerCoordinate() {
  if (localRole() === 'fugitive' && appState.fugitiveLiveLocation) {
    return appState.fugitiveLiveLocation;
  }
  const me = localPlayer();
  if (me?.lastLocation) return me.lastLocation;
  return appState.latestGps;
}

function cleanName() {
  const val = ($('input-player-name').value || '').trim();
  return val.length > 0 ? val.slice(0, 24) : 'Speler';
}

function isSecureForGps() {
  return window.isSecureContext
    || location.hostname === 'localhost'
    || location.hostname === '127.0.0.1';
}

function showView(name) {
  for (const [key, el] of Object.entries(views)) {
    el.classList.toggle('hidden', key !== name);
  }
  const banner = $('toast-banner');
  banner.classList.toggle('toast-bottom', name === 'game');
  if (name === 'gameover') {
    banner.classList.add('hidden');
    if (appState.toastTimer) {
      clearTimeout(appState.toastTimer);
      appState.toastTimer = null;
    }
  }
}

function playFeedback(severity = 'info') {
  try {
    if (navigator.vibrate) {
      if (severity === 'urgent') navigator.vibrate([180, 90, 180, 90, 220]);
      else if (severity === 'warning') navigator.vibrate([120, 60, 120]);
      else navigator.vibrate(60);
    }
  } catch { /* ignore */ }

  try {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return;
    if (!appState.audioCtx) appState.audioCtx = new AudioCtx();
    const ctx = appState.audioCtx;
    if (ctx.state === 'suspended') ctx.resume().catch(() => {});
    const osc = ctx.createOscillator();
    const gain = ctx.createGain();
    osc.type = severity === 'urgent' ? 'square' : 'sine';
    osc.frequency.value = severity === 'urgent' ? 880 : (severity === 'warning' ? 660 : 520);
    gain.gain.setValueAtTime(0.06, ctx.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.18);
    osc.connect(gain);
    gain.connect(ctx.destination);
    osc.start();
    osc.stop(ctx.currentTime + 0.19);
  } catch { /* ignore */ }
}

function showToast(title, body, severity = 'info') {
  const banner = $('toast-banner');
  const iconMap = { info: 'ℹ️', warning: '📡', urgent: '🚨', success: '✅' };
  const colorMap = { info: '#00D4FF', warning: '#FF5A1F', urgent: '#FF2D55', success: '#30D158' };
  $('toast-icon').textContent = iconMap[severity] || 'ℹ️';
  $('toast-title').textContent = title;
  $('toast-text').textContent = body;
  banner.style.borderColor = colorMap[severity] || '#FF5A1F';
  banner.classList.remove('hidden');

  if (appState.toastTimer) clearTimeout(appState.toastTimer);
  appState.toastTimer = setTimeout(() => banner.classList.add('hidden'), 4500);
}

// Wake Lock keeps screen & GPS active on iPhone/Android during play
async function acquireWakeLock() {
  if (!('wakeLock' in navigator) || appState.wakeLock) return;
  try {
    appState.wakeLock = await navigator.wakeLock.request('screen');
    appState.wakeLock.addEventListener('release', () => {
      appState.wakeLock = null;
    });
  } catch { /* unsupported or low battery */ }
}

function releaseWakeLock() {
  if (appState.wakeLock) {
    appState.wakeLock.release().catch(() => {});
    appState.wakeLock = null;
  }
}

document.addEventListener('visibilitychange', () => {
  if (document.visibilityState !== 'visible') return;
  if (appState.session && (appState.session.phase === 'headStart' || appState.session.phase === 'hunting')) {
    acquireWakeLock();
  }
  if (!appState.isSimulation && appState.session) {
    if (!appState.ws || appState.ws.readyState !== WebSocket.OPEN) {
      attemptAutoReconnect(true);
    } else {
      try {
        appState.ws.send(JSON.stringify({ type: 'ping' }));
      } catch {
        attemptAutoReconnect(true);
      }
    }
    requestOneShotGps({ highAccuracy: true });
    flushLatestGpsToServer(true);
  }
});

window.addEventListener('online', () => {
  if (!appState.isSimulation && appState.session && appState.connectionStatus === 'disconnected') {
    attemptAutoReconnect(true);
  }
});

// Resilient GPS tracking (starts in lobby, auto-falls back on timeout, retries periodically)
function onGpsSuccess(pos) {
  const coord = {
    latitude: pos.coords.latitude,
    longitude: pos.coords.longitude,
    accuracyMeters: Math.max(0, Math.round(pos.coords.accuracy || 10)),
    timestamp: pos.timestamp || Date.now(),
  };
  appState.latestGps = coord;
  appState.lastGpsFixAt = Date.now();
  appState.gpsError = null;
  appState.gpsStatusText = `GPS actief (±${coord.accuracyMeters} m)`;
  flushLatestGpsToServer(false);
  if (appState.session?.phase === 'lobby') {
    renderLobby(appState.session);
  } else {
    renderGameHudOnly();
  }
}

function flushLatestGpsToServer(force = false) {
  if (!appState.session || appState.isSimulation || !appState.latestGps) return;
  if (!appState.ws || appState.ws.readyState !== WebSocket.OPEN) return;
  const now = Date.now();
  const me = localPlayer();
  const needsFirst = Boolean(me && !me.hasLocation);
  if (!force && !needsFirst && now - appState.lastGpsSentAt < 2000) return;
  appState.lastGpsSentAt = now;
  sendMessage({
    type: 'updateLocation',
    latitude: appState.latestGps.latitude,
    longitude: appState.latestGps.longitude,
    accuracyMeters: appState.latestGps.accuracyMeters,
  });
}

function onGpsError(err, allowFallback = false) {
  if (allowFallback && (err.code === 2 || err.code === 3)) {
    requestOneShotGps({ highAccuracy: false });
    return;
  }
  const msg = err.code === 1
    ? 'Locatietoegang geweigerd — sta GPS toe in browserinstellingen'
    : (err.code === 3 ? 'GPS timeout — loop even naar buiten of probeer opnieuw' : `GPS-fout: ${err.message}`);
  appState.gpsError = msg;
  appState.gpsStatusText = `⚠️ ${msg}`;
  if (appState.session?.phase === 'lobby') {
    renderLobby(appState.session);
  } else {
    renderGameHudOnly();
  }
}

function requestOneShotGps({ highAccuracy = true } = {}) {
  if (appState.isSimulation || !isSecureForGps() || !('geolocation' in navigator)) return;
  navigator.geolocation.getCurrentPosition(
    (pos) => onGpsSuccess(pos),
    (err) => onGpsError(err, highAccuracy),
    highAccuracy
      ? { enableHighAccuracy: true, maximumAge: 5000, timeout: 10000 }
      : { enableHighAccuracy: false, maximumAge: 30000, timeout: 12000 },
  );
}

function startGpsTracking({ forceRestart = false } = {}) {
  if (appState.isSimulation) return;
  if (forceRestart && appState.watchId !== null) {
    navigator.geolocation.clearWatch(appState.watchId);
    appState.watchId = null;
  }
  if (!isSecureForGps()) {
    appState.gpsError = 'Echte GPS vereist HTTPS (of localhost)';
    appState.gpsStatusText = `⚠️ ${appState.gpsError}`;
    return;
  }
  if (!('geolocation' in navigator)) {
    appState.gpsError = 'GPS niet beschikbaar op dit apparaat';
    appState.gpsStatusText = `⚠️ ${appState.gpsError}`;
    return;
  }

  if (appState.watchId === null) {
    appState.gpsStatusText = appState.latestGps
      ? `GPS actief (±${appState.latestGps.accuracyMeters} m)`
      : 'GPS signaal zoeken...';
    appState.watchId = navigator.geolocation.watchPosition(
      (pos) => onGpsSuccess(pos),
      (err) => onGpsError(err, true),
      { enableHighAccuracy: true, maximumAge: 3000, timeout: 15000 },
    );
    requestOneShotGps({ highAccuracy: true });
  } else if (forceRestart) {
    requestOneShotGps({ highAccuracy: true });
  }

  if (!appState.gpsRefreshTimer) {
    appState.gpsRefreshTimer = setInterval(() => {
      if (!appState.session || appState.isSimulation) return;
      if (Date.now() - appState.lastGpsFixAt > 15000) {
        requestOneShotGps({ highAccuracy: true });
      }
      const me = localPlayer();
      if (me && !me.hasLocation && appState.latestGps) {
        flushLatestGpsToServer(true);
      }
    }, 15000);
  }
}

function stopGpsTracking() {
  if (appState.watchId !== null) {
    navigator.geolocation.clearWatch(appState.watchId);
    appState.watchId = null;
  }
  if (appState.gpsRefreshTimer) {
    clearInterval(appState.gpsRefreshTimer);
    appState.gpsRefreshTimer = null;
  }
  appState.gpsError = null;
  appState.gpsStatusText = '';
}

// Networking
function getWebSocketUrl() {
  const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
  return `${proto}//${location.host}/ws`;
}

function sendMessage(payload) {
  if (appState.isSimulation && appState.simClient) {
    appState.simClient.send(payload);
    return true;
  }
  if (appState.ws && appState.ws.readyState === WebSocket.OPEN) {
    appState.ws.send(JSON.stringify(payload));
    return true;
  }
  return false;
}

function saveResumeCredentials(roomCode, playerId) {
  appState.lastRoomCode = roomCode;
  appState.lastPlayerId = playerId;
  localStorage.setItem(STORAGE_KEYS.lastRoomCode, roomCode);
  localStorage.setItem(STORAGE_KEYS.lastPlayerId, playerId);
}

function clearResumeCredentials() {
  appState.lastRoomCode = null;
  appState.lastPlayerId = null;
  localStorage.removeItem(STORAGE_KEYS.lastRoomCode);
  localStorage.removeItem(STORAGE_KEYS.lastPlayerId);
}

function startHeartbeat(ws) {
  stopHeartbeat();
  appState.heartbeatTimer = setInterval(() => {
    if (appState.ws === ws && ws.readyState === WebSocket.OPEN) {
      ws.send(JSON.stringify({ type: 'ping' }));
    }
  }, 25000);
}

function stopHeartbeat() {
  if (appState.heartbeatTimer) {
    clearInterval(appState.heartbeatTimer);
    appState.heartbeatTimer = null;
  }
}

function cancelAutoReconnect() {
  if (appState.reconnectTimer) {
    clearTimeout(appState.reconnectTimer);
    appState.reconnectTimer = null;
  }
  appState.reconnectAttempt = 0;
}

function attemptAutoReconnect(immediate = false) {
  if (appState.isSimulation || appState.manualClose || !appState.session) return;
  const code = appState.session.roomCode || appState.lastRoomCode;
  const pid = appState.localPlayerId || appState.lastPlayerId;
  if (!code || !pid) return;
  if (appState.connectionStatus === 'connecting') return;

  if (appState.reconnectTimer) {
    if (!immediate) return;
    clearTimeout(appState.reconnectTimer);
    appState.reconnectTimer = null;
  }

  const delays = [1500, 3000, 5000, 8000];
  const delay = immediate ? 0 : delays[Math.min(appState.reconnectAttempt, delays.length - 1)];
  appState.reconnectAttempt += 1;
  appState.reconnectTimer = setTimeout(() => {
    appState.reconnectTimer = null;
    if (appState.isSimulation || appState.manualClose || !appState.session) return;
    connectOnline(
      { type: 'joinRoom', roomCode: code, playerName: cleanName(), playerId: pid },
      { preserveSession: true },
    );
  }, delay);
}

function connectOnline(initialPayload, { preserveSession = false, isWakeRetry = false } = {}) {
  if (!preserveSession) {
    leaveSession(false);
    appState.wakeRetryDone = false;
  } else {
    stopHeartbeat();
    if (appState.ws) {
      appState.manualClose = true;
      try { appState.ws.close(); } catch { /* ignore */ }
      appState.ws = null;
    }
  }

  appState.lastInitialPayload = initialPayload;
  appState.isSimulation = false;
  appState.manualClose = false;
  appState.connectionStatus = 'connecting';
  updateHomeControls();

  const ws = new WebSocket(getWebSocketUrl());
  appState.ws = ws;

  ws.addEventListener('open', () => {
    if (appState.ws !== ws) return;
    appState.connectionStatus = 'connected';
    appState.reconnectAttempt = 0;
    appState.wakeRetryDone = false;
    cancelAutoReconnect();
    startHeartbeat(ws);
    ws.send(JSON.stringify(initialPayload));
    updateHomeControls();
    if (preserveSession && appState.session) {
      renderGameHudOnly();
    }
  });

  ws.addEventListener('message', (event) => {
    let msg;
    try {
      msg = JSON.parse(String(event.data));
    } catch {
      return;
    }
    handleServerMessage(msg);
  });

  ws.addEventListener('close', () => {
    if (appState.ws !== ws) return;
    stopHeartbeat();
    if (!appState.manualClose) {
      appState.connectionStatus = 'disconnected';
      if (appState.session) {
        renderGameHudOnly();
        attemptAutoReconnect(false);
      } else if (!appState.wakeRetryDone && !isWakeRetry) {
        appState.wakeRetryDone = true;
        showToast('Server wordt wakker gemaakt...', 'Een moment geduld (eerste start kan 30s duren).', 'info');
        fetch('/health', { cache: 'no-store' })
          .then((res) => {
            if (res.ok && !appState.session && !appState.manualClose) {
              connectOnline(initialPayload, { preserveSession: false, isWakeRetry: true });
            }
          })
          .catch(() => {
            showToast('Verbinding verbroken', 'Controleer je internetverbinding.', 'warning');
          });
      } else {
        showToast('Verbinding verbroken', 'Controleer je internetverbinding.', 'warning');
      }
    } else {
      appState.connectionStatus = 'idle';
    }
    updateHomeControls();
  });

  ws.addEventListener('error', () => {
    if (appState.ws !== ws) return;
    if (!appState.session && appState.wakeRetryDone) {
      showToast('Verbinding mislukt', 'Kan geen verbinding maken met de Jachtseizoen-server.', 'urgent');
    }
  });
}

function startSimulation() {
  leaveSession(false);
  appState.isSimulation = true;
  appState.connectionStatus = 'connected';
  appState.simSpeed = appState.simPreset === 'demoSneltest' ? 5 : 10;

  const client = new LocalSimulatedClient({
    localRole: appState.simRole,
    presetId: appState.simPreset,
    playerName: cleanName(),
    onEvent: (msg) => handleServerMessage(msg),
  });
  appState.simClient = client;
  client.start();
  startUiTicker();
}

function leaveSession(sendLeave = true) {
  stopGpsTracking();
  releaseWakeLock();
  stopHeartbeat();
  cancelAutoReconnect();

  if (appState.simClient) {
    if (sendLeave) appState.simClient.send({ type: 'leaveRoom' });
    appState.simClient.stop();
    appState.simClient = null;
  }

  if (appState.ws) {
    appState.manualClose = true;
    if (sendLeave && appState.ws.readyState === WebSocket.OPEN) {
      appState.ws.send(JSON.stringify({ type: 'leaveRoom' }));
    }
    try { appState.ws.close(); } catch { /* ignore */ }
    appState.ws = null;
  }

  if (sendLeave) {
    clearResumeCredentials();
  }

  appState.session = null;
  appState.localPlayerId = null;
  appState.fugitiveLiveLocation = null;
  appState.isSimulation = false;
  appState.connectionStatus = 'idle';
  appState.warnedNextPingAt = null;
  appState.selectedPingId = null;
  appState.hasCenteredGameMap = false;
  appState.renderedCatchKey = null;
  appState.selectedCatchTargetId = null;
  appState.focusedFugitiveId = null;
  appState.lastFugitivesStripKey = null;
  searchCircleLayers = [];

  closeModal('modal-catch');
  closeModal('modal-pings');
  renderActiveScreen();
}

function handleServerMessage(msg) {
  switch (msg.type) {
    case 'pong':
      break;

    case 'welcome':
      appState.localPlayerId = msg.playerId;
      if (!appState.isSimulation) {
        saveResumeCredentials(msg.roomCode, msg.playerId);
        startGpsTracking();
        flushLatestGpsToServer(true);
      }
      startUiTicker();
      break;

    case 'stateSync': {
      const prevPendingId = appState.session?.pendingCatch?.id || null;
      const prevPingedFugitives = new Set((appState.session?.pings || []).map((p) => p.playerId || 'default')).size;
      appState.session = msg.state;
      appState.fugitiveLiveLocation = msg.fugitiveLiveLocation || null;

      if (!appState.isSimulation && (msg.state.phase === 'lobby' || msg.state.phase === 'headStart' || msg.state.phase === 'hunting')) {
        startGpsTracking();
        if (msg.state.phase === 'headStart' || msg.state.phase === 'hunting') {
          acquireWakeLock();
        }
        const me = localPlayer();
        if (me && !me.hasLocation && appState.latestGps) {
          flushLatestGpsToServer(true);
        }
      }

      if (msg.state.phase === 'finished') {
        stopGpsTracking();
        releaseWakeLock();
        closeModal('modal-catch');
        appState.warnedNextPingAt = null;
      }

      renderActiveScreen();

      const nextPingedFugitives = new Set((msg.state.pings || []).map((p) => p.playerId || 'default')).size;
      if (nextPingedFugitives > prevPingedFugitives && appState.session.phase === 'hunting') {
        centerGameMap();
      }

      if (msg.state.pendingCatch && msg.state.pendingCatch.id !== prevPendingId && isTargetOfPendingCatch(msg.state)) {
        openCatchModal();
      } else if (!$('modal-catch').classList.contains('hidden')) {
        const nextCatchKey = msg.state.pendingCatch ? msg.state.pendingCatch.id : 'report';
        if (nextCatchKey !== appState.renderedCatchKey) {
          renderCatchModal();
        }
      }
      break;
    }

    case 'alert':
      showToast(msg.alert.title, msg.alert.body, msg.alert.severity);
      playFeedback(msg.alert.severity);
      break;

    case 'error':
      showToast('Melding', msg.message, 'warning');
      if (!appState.session) {
        if (String(msg.message).includes('bestaat niet')) {
          clearResumeCredentials();
        }
        if (appState.ws) {
          appState.manualClose = true;
          try { appState.ws.close(); } catch { /* ignore */ }
          appState.ws = null;
        }
        appState.connectionStatus = 'idle';
        renderActiveScreen();
      }
      break;

    default:
      break;
  }
}

function startUiTicker() {
  if (appState.uiTimer) clearInterval(appState.uiTimer);
  appState.uiTimer = setInterval(() => {
    if (!appState.session) return;
    if (appState.session.phase === 'headStart' || appState.session.phase === 'hunting') {
      renderGameHudOnly();
      checkPrePingWarning();
      const now = nowMs();
      if (searchCircleLayers.length > 0 && appState.session.phase === 'hunting' && now - appState.lastRadiusUpdateMs >= 1000) {
        appState.lastRadiusUpdateMs = now;
        for (const entry of searchCircleLayers) {
          entry.layer.setRadius(searchRadiusMetersForPing(appState.session, entry.latestPing));
        }
      }
    }
  }, 300);
}

function checkPrePingWarning() {
  const s = appState.session;
  if (!s || localRole() !== 'fugitive' || s.phase !== 'hunting') return;
  if (s.settings.pingIntervalSeconds < 60 || !s.nextPingAt) return;
  const remainingSec = (s.nextPingAt - nowMs()) / 1000;
  if (remainingSec > 0 && remainingSec <= 30 && appState.warnedNextPingAt !== s.nextPingAt) {
    appState.warnedNextPingAt = s.nextPingAt;
    showToast('Ping over 30 seconden!', 'Bereid je voor om na de ping van richting te veranderen.', 'warning');
    playFeedback('warning');
  }
}

// Rendering
function updateHomeControls() {
  const connecting = appState.connectionStatus === 'connecting';
  $('btn-create-room').disabled = connecting;
  $('btn-create-room').textContent = connecting ? 'Verbinden...' : '+ Nieuw Live Spel Maken';
  const code = ($('input-room-code').value || '').trim();
  $('btn-join-room').disabled = connecting || code.length < 4;

  const hasResume = Boolean(!appState.session && appState.lastRoomCode && appState.lastPlayerId);
  $('resume-card').classList.toggle('hidden', !hasResume);
  if (hasResume) {
    $('resume-code').textContent = `Kamer ${appState.lastRoomCode}`;
  }

  $('https-warning').classList.toggle('hidden', isSecureForGps());
}

function renderActiveScreen() {
  const s = appState.session;
  if (!s) {
    showView('home');
    updateHomeControls();
    return;
  }

  if (s.phase === 'lobby') {
    showView('lobby');
    renderLobby(s);
    return;
  }

  if (s.phase === 'headStart' || s.phase === 'hunting') {
    showView('game');
    renderGame(s);
    return;
  }

  showView('gameover');
  renderGameOver(s);
}

function renderLobby(s) {
  const host = isLocalHost();
  const modeBadge = $('lobby-mode-badge');
  modeBadge.textContent = appState.isSimulation ? 'SIMULATIE' : 'LIVE LOBBY';
  modeBadge.className = `badge ${appState.isSimulation ? 'badge-orange' : 'badge-cyan'}`;

  $('lobby-room-code').textContent = s.roomCode;
  $('btn-share-link').classList.toggle('hidden', appState.isSimulation);

  const fugCount = s.players.filter((p) => p.role === 'fugitive').length;
  const huntCount = s.players.filter((p) => p.role === 'hunter').length;
  $('lobby-player-count').textContent = `SPELERS (${s.players.length})`;
  $('lobby-fug-count').textContent = `${fugCount} VLUCHT.`;
  $('lobby-hunt-count').textContent = `${huntCount} JAGER${huntCount === 1 ? '' : 'S'}`;

  const playersEl = $('lobby-players-list');
  playersEl.innerHTML = s.players.map((p) => {
    const isSelf = p.id === appState.localPlayerId;
    const isFug = p.role === 'fugitive';
    const canEdit = host || isSelf;
    const avatarBg = isFug ? 'rgba(255,90,31,0.20)' : 'rgba(0,212,255,0.18)';
    const dotClass = p.isConnected ? 'dot-online' : 'dot-offline';
    return `
      <div class="player-row">
        <div class="player-avatar" style="background:${avatarBg}">${isFug ? '🏃' : '🎯'}</div>
        <div class="player-meta">
          <div class="player-name-line">
            <span>${escapeHtml(p.name)}</span>
            <span class="status-dot ${dotClass}"></span>
            ${isSelf ? '<span class="muted-small">(jij)</span>' : ''}
            ${p.isHost ? '<span title="Spelleider">👑</span>' : ''}
          </div>
          <div class="${isFug ? 'text-orange' : 'text-cyan'}" style="font-size:12px;font-weight:700;">
            ${isFug ? 'Vluchteling' : 'Jager'}
            ${!appState.isSimulation ? ` · <span class="${p.hasLocation ? 'gps-chip-ok' : 'gps-chip-missing'}">${p.hasLocation ? '📍 GPS' : '⏳ Geen GPS'}</span>` : ''}
          </div>
        </div>
        ${canEdit ? `<button class="pill-btn ${isFug ? 'pill-cyan' : 'pill-orange'}" data-role-player="${escapeHtml(p.id)}" data-next-role="${isFug ? 'hunter' : 'fugitive'}" type="button">${isFug ? 'Maak Jager' : 'Maak Vlucht.'}</button>` : ''}
      </div>
    `;
  }).join('');

  const meInLobby = localPlayer();
  const lobbyGpsBanner = $('lobby-gps-banner');
  const showLobbyGpsWarn = !appState.isSimulation && (Boolean(appState.gpsError) || (meInLobby && !meInLobby.hasLocation));
  lobbyGpsBanner.classList.toggle('hidden', !showLobbyGpsWarn);
  if (showLobbyGpsWarn) {
    $('lobby-gps-text').textContent = appState.gpsError
      ? `⚠️ ${appState.gpsError}`
      : '⏳ Wachten op jouw GPS-signaal (zet locatie aan voor live pings)';
  }

  playersEl.querySelectorAll('[data-role-player]').forEach((btn) => {
    btn.addEventListener('click', () => {
      sendMessage({
        type: 'assignRole',
        targetPlayerId: btn.dataset.rolePlayer,
        role: btn.dataset.nextRole,
      });
    });
  });

  // Settings
  $('lobby-host-hint').classList.toggle('hidden', host);
  const grid = $('lobby-presets-grid');
  grid.innerHTML = PRESETS.map((p) => {
    const active = s.settings.preset === p.id;
    return `
      <button class="preset-tile ${active ? 'active' : ''}" data-preset="${p.id}" type="button" ${host ? '' : 'disabled'}>
        <strong>${escapeHtml(p.name)}</strong>
        <small>${escapeHtml(p.subtitle)}</small>
      </button>
    `;
  }).join('');

  grid.querySelectorAll('[data-preset]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const preset = PRESETS.find((p) => p.id === btn.dataset.preset);
      if (preset) sendMessage({ type: 'updateSettings', settings: { ...preset.settings } });
    });
  });

  const rowsConfig = [
    {
      label: 'Totale speeltijd',
      value: formatDuration(s.settings.gameDurationSeconds),
      minus: () => ({ ...s.settings, preset: null, gameDurationSeconds: Math.max(300, s.settings.gameDurationSeconds - (s.settings.gameDurationSeconds <= 3600 ? 300 : 1800)) }),
      plus: () => ({ ...s.settings, preset: null, gameDurationSeconds: Math.min(28800, s.settings.gameDurationSeconds + (s.settings.gameDurationSeconds < 3600 ? 300 : 1800)) }),
    },
    {
      label: 'Voorsprong vluchteling',
      value: formatDuration(s.settings.headStartSeconds),
      minus: () => ({ ...s.settings, preset: null, headStartSeconds: Math.max(0, s.settings.headStartSeconds - (s.settings.headStartSeconds <= 120 ? 30 : 300)) }),
      plus: () => ({ ...s.settings, preset: null, headStartSeconds: Math.min(3600, s.settings.headStartSeconds + (s.settings.headStartSeconds < 120 ? 30 : 300)) }),
    },
    {
      label: 'GPS ping-interval',
      value: formatDuration(s.settings.pingIntervalSeconds),
      minus: () => ({ ...s.settings, preset: null, pingIntervalSeconds: Math.max(10, s.settings.pingIntervalSeconds - (s.settings.pingIntervalSeconds <= 120 ? 10 : 60)) }),
      plus: () => ({ ...s.settings, preset: null, pingIntervalSeconds: Math.min(1800, s.settings.pingIntervalSeconds + (s.settings.pingIntervalSeconds < 120 ? 10 : 60)) }),
    },
    {
      label: 'Vangststraal',
      value: s.settings.catchRadiusMeters === 0 ? 'Tikken' : `${s.settings.catchRadiusMeters} m`,
      minus: () => ({ ...s.settings, preset: null, catchRadiusMeters: Math.max(0, s.settings.catchRadiusMeters - 10) }),
      plus: () => ({ ...s.settings, preset: null, catchRadiusMeters: Math.min(250, s.settings.catchRadiusMeters === 0 ? 10 : s.settings.catchRadiusMeters + 10) }),
      activeValue: s.settings.catchRadiusMeters,
      quickOptions: [
        { value: 0, label: '✋ Tikken' },
        { value: 10, label: '10 m' },
        { value: 25, label: '25 m' },
        { value: 50, label: '50 m' },
        { value: 100, label: '100 m' },
      ],
      applyQuick: (val) => ({ ...s.settings, preset: null, catchRadiusMeters: val }),
    },
    {
      label: 'Max. voertuigtijd',
      value: `${s.settings.maxVehicleMinutes} min`,
      minus: () => ({ ...s.settings, preset: null, maxVehicleMinutes: Math.max(5, s.settings.maxVehicleMinutes - 5) }),
      plus: () => ({ ...s.settings, preset: null, maxVehicleMinutes: Math.min(60, s.settings.maxVehicleMinutes + 5) }),
    },
  ];

  const rowsEl = $('lobby-settings-rows');
  rowsEl.innerHTML = rowsConfig.map((row, idx) => `
    <div class="setting-row-group">
      <div class="setting-row">
        <span>${escapeHtml(row.label)}</span>
        ${host
          ? `<div class="stepper">
              <button class="stepper-btn" data-step-idx="${idx}" data-dir="minus" type="button">−</button>
              <span class="stepper-val mono">${escapeHtml(row.value)}</span>
              <button class="stepper-btn" data-step-idx="${idx}" data-dir="plus" type="button">+</button>
            </div>`
          : `<strong class="mono">${escapeHtml(row.value)}</strong>`
        }
      </div>
      ${row.quickOptions
        ? `<div class="quick-chip-row">
            ${row.quickOptions.map((opt) => `<button class="quick-chip ${opt.value === row.activeValue ? 'active' : ''}" data-quick-idx="${idx}" data-quick-val="${opt.value}" type="button" ${host ? '' : 'disabled'}>${escapeHtml(opt.label)}</button>`).join('')}
          </div>`
        : ''
      }
    </div>
  `).join('');

  rowsEl.querySelectorAll('[data-step-idx]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const cfg = rowsConfig[Number(btn.dataset.stepIdx)];
      const next = btn.dataset.dir === 'minus' ? cfg.minus() : cfg.plus();
      sendMessage({ type: 'updateSettings', settings: next });
    });
  });

  rowsEl.querySelectorAll('[data-quick-idx]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const cfg = rowsConfig[Number(btn.dataset.quickIdx)];
      const next = cfg.applyQuick(Number(btn.dataset.quickVal));
      sendMessage({ type: 'updateSettings', settings: next });
    });
  });

  const toggle = $('toggle-show-hunters');
  toggle.checked = Boolean(s.settings.showHuntersToFugitive);
  toggle.disabled = !host;

  const challengeToggle = $('toggle-random-challenges');
  challengeToggle.checked = Boolean(s.settings.randomChallengesEnabled);
  challengeToggle.disabled = !host;

  const canStart = host && fugCount >= 1 && huntCount >= 1;
  $('btn-start-game').classList.toggle('hidden', !host);
  $('btn-start-game').disabled = !canStart;
  $('lobby-start-hint').classList.toggle('hidden', !host || canStart);
  $('lobby-waiting-card').classList.toggle('hidden', host);
}

function renderGame(s) {
  renderGameHudOnly();
  updateGameMap(s);
}

function renderGameHudOnly() {
  const s = appState.session;
  if (!s) return;
  const now = nowMs();
  const role = localRole();
  const isHeadStart = s.phase === 'headStart';

  const me = localPlayer();
  const isCaughtFugitive = role === 'fugitive' && Boolean(me?.isCaught);
  const roleBadge = $('hud-role-badge');
  if (isCaughtFugitive) {
    roleBadge.textContent = 'GEPAKT';
    roleBadge.className = 'badge badge-red';
  } else {
    roleBadge.textContent = role === 'fugitive' ? 'VLUCHTELING' : 'JAGER';
    roleBadge.className = `badge ${role === 'fugitive' ? 'badge-orange' : 'badge-cyan'}`;
  }

  const phaseBadge = $('hud-phase-badge');
  phaseBadge.textContent = isHeadStart ? 'VOORSPRONG' : 'DE JACHT';
  phaseBadge.className = `badge ${isHeadStart ? 'badge-amber' : 'badge-orange'}`;

  $('hud-main-label').textContent = isHeadStart ? 'VOORSPRONG EINDIGT OVER' : 'RESTERENDE SPEELTIJD';
  const mainRem = isHeadStart ? Math.max(0, (s.headStartEndsAt - now) / 1000) : Math.max(0, (s.gameEndsAt - now) / 1000);
  const mainTimerEl = $('hud-main-timer');
  mainTimerEl.textContent = formatDuration(mainRem);
  mainTimerEl.style.color = isHeadStart ? '#FFD60A' : '#FFFFFF';

  $('hud-ping-label').textContent = isHeadStart ? 'EERSTE PING' : 'VOLGENDE PING';
  const pingRem = Math.max(0, (s.nextPingAt - now) / 1000);
  $('hud-ping-timer').textContent = formatDuration(pingRem);

  const totalInterval = Math.max(1, isHeadStart ? s.settings.headStartSeconds : s.settings.pingIntervalSeconds);
  const pct = Math.max(0, Math.min(100, (1 - pingRem / totalInterval) * 100));
  const fill = $('hud-ping-progress');
  fill.style.width = `${pct}%`;
  fill.style.background = isHeadStart ? '#FFD60A' : '#FF5A1F';

  const gpsRow = $('gps-status-row');
  if (!appState.isSimulation && appState.gpsStatusText) {
    gpsRow.classList.remove('hidden');
    $('gps-status-text').textContent = appState.gpsStatusText;
  } else {
    gpsRow.classList.add('hidden');
  }

  $('sim-strip').classList.toggle('hidden', !appState.isSimulation);

  const fugitives = s.players.filter((p) => p.role === 'fugitive');
  const fugStrip = $('fugitives-strip');
  if (fugitives.length > 1) {
    fugStrip.classList.remove('hidden');
    const stripKey = `${fugitives.map((f) => `${f.id}:${f.name}:${Boolean(f.isCaught)}:${Boolean(f.hasLocation)}`).join('|')}@${appState.focusedFugitiveId || ''}`;
    if (stripKey !== appState.lastFugitivesStripKey) {
      appState.lastFugitivesStripKey = stripKey;
      const freeCount = fugitives.filter((p) => !p.isCaught).length;
      fugStrip.innerHTML = `<span class="fugitive-count">${freeCount}/${fugitives.length} vrij</span>`
        + fugitives.map((f) => {
          const col = fugitiveColor(s, f.id);
          const focused = appState.focusedFugitiveId === f.id ? 'focused' : '';
          const gpsWarn = !appState.isSimulation && !f.isCaught && !f.hasLocation ? ' ⚠️' : '';
          return `<button class="fugitive-pill ${f.isCaught ? 'caught' : ''} ${focused}" data-focus-fugitive="${escapeHtml(f.id)}" type="button" title="${escapeHtml(f.name)}"><span class="fugitive-dot" style="background:${col}"></span>${escapeHtml(f.name)}${f.isCaught ? ' ✓' : gpsWarn}</button>`;
        }).join('');
      fugStrip.querySelectorAll('[data-focus-fugitive]').forEach((btn) => {
        btn.addEventListener('click', () => {
          const fid = btn.dataset.focusFugitive;
          if (appState.focusedFugitiveId === fid) {
            appState.focusedFugitiveId = null;
            centerGameMap();
            renderGameHudOnly();
            updateGameMap(appState.session);
            return;
          }
          appState.focusedFugitiveId = fid;
          const list = (appState.session?.pings || []).filter((p) => p.playerId === fid);
          const last = list[list.length - 1];
          if (last && gameMap) {
            gameMap.setView([last.coordinate.latitude, last.coordinate.longitude], 16, { animate: true });
          } else {
            const fPlayer = appState.session?.players.find((p) => p.id === fid);
            const reason = fPlayer && !fPlayer.hasLocation
              ? `${fPlayer.name} stuurt nog geen GPS-signaal.`
              : `${fPlayer?.name || 'Dit team'} heeft nog geen GPS-ping ontvangen.`;
            showToast('Nog geen ping', reason, 'warning');
          }
          renderGameHudOnly();
          updateGameMap(appState.session);
        });
      });
    }
  } else {
    appState.lastFugitivesStripKey = null;
    fugStrip.classList.add('hidden');
  }
  $('sim-hunt-actions').classList.toggle('hidden', !appState.isSimulation || s.phase !== 'hunting');
  document.querySelectorAll('.speed-pill').forEach((btn) => {
    btn.classList.toggle('active', Number(btn.dataset.speed) === appState.simSpeed);
  });

  $('reconnect-banner').classList.toggle('hidden', appState.isSimulation || appState.connectionStatus !== 'disconnected');

  const gameGpsBanner = $('game-gps-banner');
  const showGameGpsWarn = !appState.isSimulation && !isCaughtFugitive
    && (Boolean(appState.gpsError) || (me && !me.hasLocation));
  gameGpsBanner.classList.toggle('hidden', !showGameGpsWarn);
  if (showGameGpsWarn) {
    $('game-gps-text').textContent = appState.gpsError
      ? `⚠️ ${appState.gpsError}`
      : '⚠️ Geen GPS-signaal — andere spelers zien jou nog niet!';
  }

  // Eva's random challenge banner during hunting
  const challengeCard = $('challenge-card');
  if (s.phase === 'hunting' && s.settings.randomChallengesEnabled) {
    challengeCard.classList.remove('hidden');
    const ch = s.activeChallenge;
    const completeBtn = $('btn-complete-challenge');
    const nextBtn = $('btn-next-challenge');
    const chText = $('challenge-text');
    if (ch && !ch.completedAt) {
      chText.textContent = ch.text;
      completeBtn.classList.remove('hidden');
      nextBtn.textContent = '🎲 Nieuwe';
    } else if (ch && ch.completedAt) {
      chText.textContent = `✅ Uitgevoerd door ${ch.completedByName}: ${ch.text}`;
      completeBtn.classList.add('hidden');
      nextBtn.textContent = '🎲 Nieuwe opdracht';
    } else {
      chText.textContent = 'Nog geen opdracht actief — trek er één of wacht op de volgende ping!';
      completeBtn.classList.add('hidden');
      nextBtn.textContent = '🎲 Trek opdracht';
    }
  } else {
    challengeCard.classList.add('hidden');
  }

  const pending = s.pendingCatch;
  $('pending-catch-banner').classList.toggle('hidden', !pending);
  if (pending) {
    const isTarget = isTargetOfPendingCatch(s);
    const targetLabel = pending.targetFugitiveName && fugitives.length > 1 ? ` (${pending.targetFugitiveName})` : '';
    $('catch-banner-title').textContent = isTarget ? 'VANGST GEMELD — BEVESTIG NU' : `VANGSTMELDING OPEN${targetLabel}`;
    $('catch-banner-sub').textContent = `${pending.hunterName} wacht op reactie • Tik om te openen`;
  }

  // Distance strip for hunters (focused fugitive if selected, else nearest uncaught fugitive's latest ping)
  const myLoc = viewerCoordinate();
  const distStrip = $('distance-strip');
  let nearestLatest = null;
  if (role === 'hunter' && s.pings.length > 0) {
    const groups = groupPingsByFugitive(s.pings);
    if (appState.focusedFugitiveId && groups.has(appState.focusedFugitiveId)) {
      const focusedList = groups.get(appState.focusedFugitiveId);
      nearestLatest = focusedList[focusedList.length - 1] || null;
    }
    if (!nearestLatest) {
      const uncaughtIds = new Set(fugitives.filter((f) => !f.isCaught).map((f) => f.id));
      let bestDist = Infinity;
      for (const [key, list] of groups.entries()) {
        if (uncaughtIds.size > 0 && key !== 'default' && !uncaughtIds.has(key)) continue;
        const last = list[list.length - 1];
        if (myLoc) {
          const d = geoDistanceMeters(myLoc, last.coordinate);
          if (d < bestDist) {
            bestDist = d;
            nearestLatest = last;
          }
        } else {
          nearestLatest = last;
        }
      }
    }
    if (!nearestLatest) nearestLatest = s.pings[s.pings.length - 1];
  }
  if (role === 'hunter' && nearestLatest) {
    distStrip.classList.remove('hidden');
    const nameTag = fugitives.length > 1 && nearestLatest.playerName ? ` (${nearestLatest.playerName})` : '';
    $('distance-ping-label').textContent = `Ping #${nearestLatest.index}${nameTag}`;
    if (myLoc) {
      const dist = geoDistanceMeters(myLoc, nearestLatest.coordinate);
      const dir = compassDirectionDutch(geoBearingDegrees(myLoc, nearestLatest.coordinate));
      $('distance-value').textContent = `${formatDistanceDutch(dist)} • ${dir}`;
    } else {
      $('distance-value').textContent = `${formatDuration((now - nearestLatest.timestamp) / 1000)} geleden`;
    }
  } else {
    distStrip.classList.add('hidden');
  }

  $('action-pings-label').textContent = `Pings (${s.pings.length})`;

  const primaryBtn = $('btn-primary-action');
  if (s.phase === 'hunting' && role === 'hunter') {
    primaryBtn.classList.remove('hidden', 'mode-orange');
    primaryBtn.textContent = '✋ Vangst';
  } else if (s.phase === 'hunting' && role === 'fugitive' && !isCaughtFugitive) {
    primaryBtn.classList.remove('hidden');
    primaryBtn.classList.add('mode-orange');
    primaryBtn.textContent = '📡 Ping';
  } else {
    primaryBtn.classList.add('hidden');
  }
}

function renderGameOver(s) {
  const fugitives = s.players.filter((p) => p.role === 'fugitive');
  const multi = fugitives.length > 1;
  const icon = s.endReason === 'caught' ? '✅' : (s.endReason === 'timeExpired' ? '🏆' : '🏁');
  const title = s.endReason === 'caught'
    ? (multi ? 'ALLE VLUCHTELINGEN ZIJN GEPAKT!' : 'DE VLUCHTELING IS GEPAKT!')
    : (s.endReason === 'timeExpired'
      ? (multi ? 'DE VLUCHTELINGEN ZIJN ONTSNAPT!' : 'DE VLUCHTELING IS ONTSNAPT!')
      : 'SPEL BEËINDIGD');
  const sub = s.endReason === 'caught'
    ? 'Team Jagers heeft de klopjacht gewonnen.'
    : (s.endReason === 'timeExpired' ? 'De tijd is om — knap uit handen gebleven!' : 'De spelleider heeft deze ronde gestopt.');

  $('gameover-icon').textContent = icon;
  $('gameover-title').textContent = title;
  $('gameover-subtitle').textContent = sub;

  const winnerLabel = s.winner === 'hunters' ? 'Jagers' : (s.winner === 'fugitive' ? (multi ? 'Vluchtelingen' : 'Vluchteling') : 'Geen winnaar');
  $('stat-winner').textContent = winnerLabel;
  $('stat-winner').className = s.winner === 'hunters' ? 'text-cyan' : (s.winner === 'fugitive' ? 'text-orange' : '');

  const elapsed = s.startedAt ? ((s.finishedAt || nowMs()) - s.startedAt) / 1000 : 0;
  $('stat-duration').textContent = formatDuration(elapsed);
  $('stat-pings').textContent = String(s.pings.length);

  let totalDist = 0;
  for (const list of groupPingsByFugitive(s.pings).values()) {
    for (let i = 1; i < list.length; i += 1) {
      totalDist += geoDistanceMeters(list[i - 1].coordinate, list[i].coordinate);
    }
  }
  $('stat-distance').textContent = formatDistanceDutch(totalDist);

  $('btn-replay-sim').classList.toggle('hidden', !appState.isSimulation);
  renderGameOverMap(s);
}

// Map rendering (Leaflet with Canvas fallback)
function hasLeaflet() {
  return typeof window.L !== 'undefined' && typeof window.L.map === 'function';
}

function searchRadiusMetersForPing(s, ping) {
  if (!ping) return Math.max(35, s.settings.catchRadiusMeters);
  const elapsed = Math.max(0, (nowMs() - ping.timestamp) / 1000);
  const base = Math.max(35, ping.coordinate.accuracyMeters || 25);
  return Math.min(1500, base + elapsed * 1.4);
}

function ensureLeafletGameMap() {
  if (!hasLeaflet()) return false;
  if (!gameMap) {
    gameMap = window.L.map('map-container', { zoomControl: false, attributionControl: true })
      .setView([52.0907, 5.1214], 14);
    gameMap.attributionControl?.setPrefix(false);
    window.L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; OpenStreetMap',
    }).addTo(gameMap);
    gameMapLayers = window.L.layerGroup().addTo(gameMap);
  }
  setTimeout(() => gameMap.invalidateSize(), 60);
  return true;
}

function updateGameMap(s) {
  if (!ensureLeafletGameMap()) {
    $('map-container').classList.add('hidden');
    $('fallback-map-canvas').classList.remove('hidden');
    drawCanvasMap($('fallback-map-canvas'), s, true);
    return;
  }

  $('map-container').classList.remove('hidden');
  $('fallback-map-canvas').classList.add('hidden');
  gameMapLayers.clearLayers();
  searchCircleLayers = [];

  const pings = s.pings || [];
  const fugitives = s.players.filter((p) => p.role === 'fugitive');
  const multi = fugitives.length > 1;
  const groups = groupPingsByFugitive(pings);

  const latestEntries = [...groups.entries()].map(([key, list]) => ({
    key,
    latest: list[list.length - 1],
  })).filter((e) => e.latest);

  const overlapOffsets = new Map();
  for (let i = 0; i < latestEntries.length; i += 1) {
    for (let j = i + 1; j < latestEntries.length; j += 1) {
      const a = latestEntries[i];
      const b = latestEntries[j];
      if (geoDistanceMeters(a.latest.coordinate, b.latest.coordinate) < 15) {
        overlapOffsets.set(a.latest.id, (overlapOffsets.get(a.latest.id) || 0) - 20);
        overlapOffsets.set(b.latest.id, (overlapOffsets.get(b.latest.id) || 0) + 20);
      }
    }
  }

  for (const [key, list] of groups.entries()) {
    const color = key === 'default' ? '#FF5A1F' : fugitiveColor(s, key);
    if (list.length >= 2) {
      window.L.polyline(list.map((p) => [p.coordinate.latitude, p.coordinate.longitude]), {
        color,
        weight: 3.5,
        opacity: 0.85,
        dashArray: '8 6',
      }).addTo(gameMapLayers);
    }

    const latest = list[list.length - 1];
    const fugPlayer = key === 'default' ? null : s.players.find((p) => p.id === key);
    if (latest && s.phase === 'hunting' && !fugPlayer?.isCaught) {
      const layer = window.L.circle([latest.coordinate.latitude, latest.coordinate.longitude], {
        radius: searchRadiusMetersForPing(s, latest),
        color,
        weight: 1.5,
        opacity: 0.65,
        fillColor: color,
        fillOpacity: 0.14,
      }).addTo(gameMapLayers);
      searchCircleLayers.push({ layer, latestPing: latest });
    }

    for (const ping of list) {
      const isLatest = latest && ping.id === latest.id;
      const size = isLatest ? 30 : 24;
      const markerStyle = isLatest
        ? `width:${size}px;height:${size}px;background:${color};box-shadow:0 0 14px ${color};--ping-color:${color};`
        : `width:${size}px;height:${size}px;border-color:${color};`;
      const showLabel = isLatest && multi && ping.playerName;
      const dx = overlapOffsets.get(ping.id) || 0;
      const html = showLabel
        ? `<div class="jacht-ping-wrap"><div class="jacht-ping-marker ${isLatest ? 'latest' : ''}" style="${markerStyle}">${ping.index}</div><span class="jacht-marker-label" style="border:1px solid ${color};">${escapeHtml(ping.playerName)}</span></div>`
        : `<div class="jacht-ping-marker ${isLatest ? 'latest' : ''}" style="${markerStyle}">${ping.index}</div>`;
      const icon = window.L.divIcon({
        className: '',
        html,
        iconSize: showLabel ? [72, 48] : [size, size],
        iconAnchor: showLabel ? [36 - dx, size / 2] : [(size / 2) - dx, size / 2],
      });
      const zIndexOffset = (isLatest ? 1000 : ping.index * 5) + (appState.focusedFugitiveId === key ? 500 : 0);
      window.L.marker([ping.coordinate.latitude, ping.coordinate.longitude], { icon, zIndexOffset }).addTo(gameMapLayers);
    }
  }

  for (const p of s.players) {
    if (p.role === 'hunter' && p.lastLocation) {
      const label = p.id === appState.localPlayerId ? 'Jij' : p.name;
      const icon = window.L.divIcon({
        className: '',
        html: `<div class="jacht-hunter-marker"><div class="jacht-hunter-dot">◎</div><span class="jacht-marker-label">${escapeHtml(label)}</span></div>`,
        iconSize: [60, 42],
        iconAnchor: [30, 12],
      });
      window.L.marker([p.lastLocation.latitude, p.lastLocation.longitude], { icon }).addTo(gameMapLayers);
    }
  }

  if (localRole() === 'fugitive' && appState.fugitiveLiveLocation) {
    const icon = window.L.divIcon({
      className: '',
      html: '<div class="jacht-fugitive-marker">🏃</div>',
      iconSize: [28, 28],
      iconAnchor: [14, 14],
    });
    window.L.marker([appState.fugitiveLiveLocation.latitude, appState.fugitiveLiveLocation.longitude], { icon }).addTo(gameMapLayers);
  }

  if (!appState.hasCenteredGameMap) {
    centerGameMap();
    appState.hasCenteredGameMap = true;
  }
}

function centerGameMap() {
  const s = appState.session;
  if (!s || !gameMap) return;
  if (localRole() === 'fugitive' && appState.fugitiveLiveLocation) {
    gameMap.setView([appState.fugitiveLiveLocation.latitude, appState.fugitiveLiveLocation.longitude], 15, { animate: true });
    return;
  }
  const uncaughtIds = new Set(s.players.filter((p) => p.role === 'fugitive' && !p.isCaught).map((p) => p.id));
  const coords = [];
  for (const [key, list] of groupPingsByFugitive(s.pings).entries()) {
    if (uncaughtIds.size > 0 && key !== 'default' && !uncaughtIds.has(key)) continue;
    const last = list[list.length - 1];
    if (last) coords.push([last.coordinate.latitude, last.coordinate.longitude]);
  }
  if (coords.length >= 2) {
    const bounds = window.L.latLngBounds(coords);
    gameMap.fitBounds(bounds, { padding: [55, 55], maxZoom: 15, animate: true });
    return;
  }
  const target = coords[0]
    ? { latitude: coords[0][0], longitude: coords[0][1] }
    : (s.pings[s.pings.length - 1]?.coordinate || viewerCoordinate());
  if (target) {
    gameMap.setView([target.latitude, target.longitude], 15, { animate: true });
  }
}

function renderGameOverMap(s) {
  if (!hasLeaflet()) {
    $('gameover-map').classList.add('hidden');
    $('gameover-fallback-canvas').classList.remove('hidden');
    drawCanvasMap($('gameover-fallback-canvas'), s, false);
    return;
  }
  $('gameover-map').classList.remove('hidden');
  $('gameover-fallback-canvas').classList.add('hidden');
  if (!gameoverMap) {
    gameoverMap = window.L.map('gameover-map', { zoomControl: false, attributionControl: true })
      .setView([52.0907, 5.1214], 13);
    gameoverMap.attributionControl?.setPrefix(false);
    window.L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; OpenStreetMap',
    }).addTo(gameoverMap);
    gameoverLayers = window.L.layerGroup().addTo(gameoverMap);
  }
  gameoverLayers.clearLayers();
  const allCoords = s.pings.map((p) => [p.coordinate.latitude, p.coordinate.longitude]);
  const groups = groupPingsByFugitive(s.pings);
  for (const [key, list] of groups.entries()) {
    const color = key === 'default' ? '#FF5A1F' : fugitiveColor(s, key);
    if (list.length >= 2) {
      window.L.polyline(list.map((p) => [p.coordinate.latitude, p.coordinate.longitude]), {
        color,
        weight: 3.5,
        dashArray: '8 6',
      }).addTo(gameoverLayers);
    }
    for (const ping of list) {
      const isLatest = ping.id === list[list.length - 1].id;
      const style = isLatest
        ? `width:24px;height:24px;background:${color};`
        : `width:24px;height:24px;border-color:${color};`;
      const icon = window.L.divIcon({
        className: '',
        html: `<div class="jacht-ping-marker ${isLatest ? 'latest' : ''}" style="${style}">${ping.index}</div>`,
        iconSize: [24, 24],
        iconAnchor: [12, 12],
      });
      window.L.marker([ping.coordinate.latitude, ping.coordinate.longitude], { icon }).addTo(gameoverLayers);
    }
  }
  if (allCoords.length >= 2) {
    const bounds = window.L.latLngBounds(allCoords);
    setTimeout(() => {
      gameoverMap.invalidateSize();
      gameoverMap.fitBounds(bounds.pad(0.28));
    }, 80);
  } else if (allCoords.length === 1) {
    setTimeout(() => {
      gameoverMap.invalidateSize();
      gameoverMap.setView(allCoords[0], 15);
    }, 80);
  }
}

// Offline tactical radar Canvas fallback when external map tiles are blocked
function drawCanvasMap(canvas, s, showHunters) {
  const rect = canvas.getBoundingClientRect();
  const dpr = window.devicePixelRatio || 1;
  const w = Math.max(200, rect.width || window.innerWidth);
  const h = Math.max(200, rect.height || 240);
  canvas.width = w * dpr;
  canvas.height = h * dpr;
  const ctx = canvas.getContext('2d');
  ctx.scale(dpr, dpr);

  ctx.fillStyle = '#0D0F14';
  ctx.fillRect(0, 0, w, h);

  // Subtle tactical grid
  ctx.strokeStyle = 'rgba(255,255,255,0.06)';
  ctx.lineWidth = 1;
  for (let x = 0; x < w; x += 36) {
    ctx.beginPath(); ctx.moveTo(x, 0); ctx.lineTo(x, h); ctx.stroke();
  }
  for (let y = 0; y < h; y += 36) {
    ctx.beginPath(); ctx.moveTo(0, y); ctx.lineTo(w, y); ctx.stroke();
  }

  const pts = [];
  for (const p of s.pings) pts.push(p.coordinate);
  if (showHunters) {
    for (const pl of s.players) if (pl.role === 'hunter' && pl.lastLocation) pts.push(pl.lastLocation);
  }
  if (localRole() === 'fugitive' && appState.fugitiveLiveLocation) pts.push(appState.fugitiveLiveLocation);
  if (pts.length === 0) return;

  const lats = pts.map((p) => p.latitude);
  const lons = pts.map((p) => p.longitude);
  const minLat = Math.min(...lats);
  const maxLat = Math.max(...lats);
  const minLon = Math.min(...lons);
  const maxLon = Math.max(...lons);
  const padLat = Math.max(0.004, (maxLat - minLat) * 0.45);
  const padLon = Math.max(0.006, (maxLon - minLon) * 0.45);
  const toXY = (c) => [
    ((c.longitude - (minLon - padLon)) / ((maxLon - minLon) + padLon * 2)) * w,
    h - ((c.latitude - (minLat - padLat)) / ((maxLat - minLat) + padLat * 2)) * h,
  ];

  const canvasGroups = groupPingsByFugitive(s.pings);
  for (const [key, list] of canvasGroups.entries()) {
    const color = key === 'default' ? '#FF5A1F' : fugitiveColor(s, key);
    if (list.length >= 2) {
      ctx.save();
      ctx.strokeStyle = color;
      ctx.lineWidth = 3;
      ctx.setLineDash([7, 5]);
      ctx.beginPath();
      list.forEach((p, idx) => {
        const [x, y] = toXY(p.coordinate);
        if (idx === 0) ctx.moveTo(x, y);
        else ctx.lineTo(x, y);
      });
      ctx.stroke();
      ctx.restore();
    }
    for (const ping of list) {
      const [x, y] = toXY(ping.coordinate);
      const isLatest = ping.id === list[list.length - 1].id;
      ctx.beginPath();
      ctx.arc(x, y, isLatest ? 14 : 11, 0, Math.PI * 2);
      ctx.fillStyle = isLatest ? color : '#1F2532';
      ctx.fill();
      ctx.strokeStyle = '#fff';
      ctx.lineWidth = 2;
      ctx.stroke();
      ctx.fillStyle = '#fff';
      ctx.font = 'bold 11px sans-serif';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(String(ping.index), x, y);
    }
  }

  if (showHunters) {
    for (const pl of s.players) {
      if (pl.role === 'hunter' && pl.lastLocation) {
        const [x, y] = toXY(pl.lastLocation);
        ctx.beginPath();
        ctx.arc(x, y, 9, 0, Math.PI * 2);
        ctx.fillStyle = '#00D4FF';
        ctx.fill();
        ctx.strokeStyle = '#fff';
        ctx.lineWidth = 2;
        ctx.stroke();
      }
    }
  }
}

// Modals
function openModal(id) {
  $(id).classList.remove('hidden');
}

function closeModal(id) {
  $(id).classList.add('hidden');
}

function openRulesModal() {
  const settings = appState.session?.settings || PRESETS[0].settings;
  const sections = getRuleSections(settings);
  $('rules-content').innerHTML = `
    <div class="card card-orange">
      <div style="display:flex;justify-content:space-around;text-align:center;">
        <div><span class="micro-label">SPEELTIJD</span><strong class="mono text-orange">${formatDuration(settings.gameDurationSeconds)}</strong></div>
        <div><span class="micro-label">VOORSPRONG</span><strong class="mono text-orange">${formatDuration(settings.headStartSeconds)}</strong></div>
        <div><span class="micro-label">PING</span><strong class="mono text-orange">${formatDuration(settings.pingIntervalSeconds)}</strong></div>
      </div>
    </div>
    ${sections.map((sec) => `
      <div class="card">
        <strong style="font-size:15px;">${escapeHtml(sec.title)}</strong>
        <p class="muted">${escapeHtml(sec.summary)}</p>
        <ul style="margin:0;padding-left:18px;font-size:12.5px;color:rgba(255,255,255,0.72);display:flex;flex-direction:column;gap:4px;">
          ${sec.bullets.map((b) => `<li>${escapeHtml(b)}</li>`).join('')}
        </ul>
      </div>
    `).join('')}
  `;
  openModal('modal-rules');
}

function openPingsModal() {
  const s = appState.session;
  if (!s) return;
  $('tab-pings').textContent = `GPS-Pings (${s.pings.length})`;
  $('tab-events').textContent = `Logboek (${s.events.length})`;
  $('tab-pings').classList.toggle('active', appState.historyTab === 'pings');
  $('tab-events').classList.toggle('active', appState.historyTab === 'events');
  $('pings-list').classList.toggle('hidden', appState.historyTab !== 'pings');
  $('events-list').classList.toggle('hidden', appState.historyTab !== 'events');

  const fmtTime = (ms) => new Date(ms).toLocaleTimeString('nl-NL', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
  const myLoc = viewerCoordinate();

  if (s.pings.length === 0) {
    $('pings-list').innerHTML = '<div class="card center-card"><p class="muted">Nog geen GPS-pings ontvangen.</p></div>';
  } else {
    const multiFug = s.players.filter((p) => p.role === 'fugitive').length > 1;
    $('pings-list').innerHTML = [...s.pings].reverse().map((ping) => {
      const color = ping.playerId ? fugitiveColor(s, ping.playerId) : '#FF5A1F';
      const ago = formatDuration(Math.max(0, (nowMs() - ping.timestamp) / 1000));
      let right = '';
      if (myLoc) {
        const d = geoDistanceMeters(myLoc, ping.coordinate);
        const dir = compassDirectionDutch(geoBearingDegrees(myLoc, ping.coordinate));
        right = `<div class="text-right"><strong class="mono text-cyan" style="font-size:13px;">${formatDistanceDutch(d)}</strong><div class="muted-small">Richting ${dir}</div></div>`;
      }
      const nameBadge = multiFug && ping.playerName
        ? ` <span class="badge" style="background:${color}2e;color:${color};border:1px solid ${color}77;">${escapeHtml(ping.playerName)}</span>`
        : '';
      return `
        <button class="ping-item" data-focus-ping-id="${escapeHtml(ping.id)}" type="button" style="border-color:${color}55;">
          <div class="ping-num" style="background:${color};">#${ping.index}</div>
          <div style="flex:1;">
            <strong class="mono" style="font-size:13.5px;">${fmtTime(ping.timestamp)}</strong>
            ${nameBadge}
            ${ping.isManual ? ' <span class="badge badge-cyan">HANDMATIG</span>' : ''}
            <div class="muted-small">${ago} geleden</div>
          </div>
          ${right}
        </button>
      `;
    }).join('');

    $('pings-list').querySelectorAll('[data-focus-ping-id]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = s.pings.find((p) => p.id === btn.dataset.focusPingId);
        if (target && gameMap) {
          gameMap.setView([target.coordinate.latitude, target.coordinate.longitude], 16, { animate: true });
        }
        closeModal('modal-pings');
      });
    });
  }

  $('events-list').innerHTML = [...s.events].reverse().map((ev) => `
    <div class="event-row">
      <span class="mono muted-small">${fmtTime(ev.timestamp)}</span>
      <span>${escapeHtml(ev.message)}</span>
    </div>
  `).join('');

  openModal('modal-pings');
}

function openCatchModal() {
  renderCatchModal();
  openModal('modal-catch');
}

function renderCatchModal() {
  const s = appState.session;
  if (!s) return;
  const body = $('catch-modal-body');
  const pending = s.pendingCatch;
  appState.renderedCatchKey = pending ? pending.id : 'report';

  if (!pending) {
    const uncaught = s.players.filter((p) => p.role === 'fugitive' && !p.isCaught);
    if (!uncaught.some((p) => p.id === appState.selectedCatchTargetId)) {
      appState.selectedCatchTargetId = uncaught[0]?.id || null;
    }
    const targetPickerHtml = uncaught.length > 1
      ? `<div class="card card-compact"><span class="micro-label" style="display:block;margin-bottom:8px;">WIE HEB JE GEPAKT?</span><div class="catch-target-grid">${uncaught.map((f) => {
        const col = fugitiveColor(s, f.id);
        const active = f.id === appState.selectedCatchTargetId;
        return `<button class="catch-target-btn ${active ? 'active' : ''}" data-catch-target="${escapeHtml(f.id)}" type="button" style="${active ? `border-color:${col};background:${col}28;` : ''}"><span class="fugitive-dot" style="background:${col}"></span>${escapeHtml(f.name)}</button>`;
      }).join('')}</div></div>`
      : '';
    body.innerHTML = `
      <div class="center-card" style="display:flex;flex-direction:column;gap:8px;">
        <div style="font-size:44px;">✋</div>
        <h3 style="margin:0;font-size:21px;">Vangst melden</h3>
        <p class="muted">${s.settings.catchRadiusMeters === 0 ? 'Heb je de vluchteling fysiek aangetikt? Meld de vangst voor directe bevestiging.' : `Heb je de vluchteling aangetikt of sta je binnen ${s.settings.catchRadiusMeters} m?`}</p>
      </div>
      ${targetPickerHtml}
      <input id="input-catch-note" class="text-input" type="text" maxlength="120" placeholder="Korte notitie (optioneel), bijv. 'Bij de Dom!'">
      <button id="btn-submit-catch" class="btn btn-red" type="button">🚨 VANGST MELDEN!</button>
    `;
    body.querySelectorAll('[data-catch-target]').forEach((btn) => {
      btn.addEventListener('click', () => {
        appState.selectedCatchTargetId = btn.dataset.catchTarget;
        renderCatchModal();
      });
    });
    $('btn-submit-catch').addEventListener('click', () => {
      const note = $('input-catch-note').value || '';
      const loc = viewerCoordinate();
      sendMessage({
        type: 'requestCatch',
        note,
        targetFugitiveId: appState.selectedCatchTargetId || undefined,
        latitude: loc?.latitude,
        longitude: loc?.longitude,
      });
    });
    return;
  }

  const isTarget = isTargetOfPendingCatch(s);
  const targetRowHtml = pending.targetFugitiveName
    ? `<div class="setting-row"><span>Vluchteling</span><strong>${escapeHtml(pending.targetFugitiveName)}</strong></div>`
    : '';
  const inRange = pending.distanceMeters !== null && pending.distanceMeters !== undefined
    ? (s.settings.catchRadiusMeters === 0 ? pending.distanceMeters <= 25 : pending.distanceMeters <= s.settings.catchRadiusMeters)
    : false;
  const distHtml = pending.distanceMeters !== null && pending.distanceMeters !== undefined
    ? `<div class="setting-row"><span>GPS-afstand</span><strong class="mono ${inRange ? 'text-green' : 'text-amber'}">${formatDistanceDutch(pending.distanceMeters)}</strong></div>`
    : '';
  const noteHtml = pending.note ? `<div class="divider"></div><p class="muted" style="font-style:italic;">"${escapeHtml(pending.note)}"</p>` : '';

  body.innerHTML = `
    <div class="center-card" style="display:flex;flex-direction:column;gap:8px;">
      <div style="font-size:44px;">🔔</div>
      <h3 style="margin:0;font-size:21px;">${isTarget ? 'Ben je gepakt?' : 'Wachten op bevestiging'}</h3>
    </div>
    <div class="card card-red">
      <div class="setting-row"><span>Gemeld door</span><strong>${escapeHtml(pending.hunterName)}</strong></div>
      ${targetRowHtml}
      ${distHtml}
      ${noteHtml}
    </div>
    ${isTarget
      ? `
        <button id="btn-catch-accept" class="btn btn-red" type="button">✅ Bevestig vangst (ik ben gepakt)</button>
        <button id="btn-catch-reject" class="btn btn-secondary" type="button">✕ Niet gepakt (afwijzen)</button>
      `
      : `
        <p class="muted" style="text-align:center;">Wachten tot ${escapeHtml(pending.targetFugitiveName || 'de vluchteling')} reageert...</p>
        ${isLocalHost() ? '<button id="btn-catch-force" class="btn btn-orange" type="button">👑 Forceer vangst (Spelleider)</button>' : ''}
      `
    }
  `;

  const acceptBtn = $('btn-catch-accept');
  if (acceptBtn) {
    acceptBtn.addEventListener('click', () => {
      sendMessage({ type: 'respondCatch', accept: true, forceByHost: false });
      closeModal('modal-catch');
    });
  }
  const rejectBtn = $('btn-catch-reject');
  if (rejectBtn) {
    rejectBtn.addEventListener('click', () => {
      sendMessage({ type: 'respondCatch', accept: false, forceByHost: false });
      closeModal('modal-catch');
    });
  }
  const forceBtn = $('btn-catch-force');
  if (forceBtn) {
    forceBtn.addEventListener('click', () => {
      sendMessage({ type: 'respondCatch', accept: true, forceByHost: true });
      closeModal('modal-catch');
    });
  }
}

// Event bindings
function bindEvents() {
  const nameInput = $('input-player-name');
  nameInput.value = appState.playerName;
  nameInput.addEventListener('input', () => {
    appState.playerName = nameInput.value;
    localStorage.setItem(STORAGE_KEYS.playerName, nameInput.value);
  });

  const codeInput = $('input-room-code');
  codeInput.addEventListener('input', () => {
    codeInput.value = codeInput.value.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);
    updateHomeControls();
  });

  $('btn-create-room').addEventListener('click', () => {
    connectOnline({
      type: 'createRoom',
      playerName: cleanName(),
      settings: { ...PRESETS[0].settings },
    });
  });

  $('btn-join-room').addEventListener('click', () => {
    const code = codeInput.value.trim().toUpperCase();
    if (code.length < 4) return;
    connectOnline({
      type: 'joinRoom',
      roomCode: code,
      playerName: cleanName(),
    });
  });

  $('btn-resume').addEventListener('click', () => {
    if (!appState.lastRoomCode || !appState.lastPlayerId) return;
    connectOnline({
      type: 'joinRoom',
      roomCode: appState.lastRoomCode,
      playerName: cleanName(),
      playerId: appState.lastPlayerId,
    });
  });

  $('btn-resume-dismiss').addEventListener('click', () => {
    clearResumeCredentials();
    updateHomeControls();
  });

  document.querySelectorAll('[data-sim-role]').forEach((btn) => {
    btn.addEventListener('click', () => {
      appState.simRole = btn.dataset.simRole;
      document.querySelectorAll('[data-sim-role]').forEach((b) => b.classList.toggle('active', b === btn));
    });
  });

  document.querySelectorAll('[data-sim-preset]').forEach((btn) => {
    btn.addEventListener('click', () => {
      appState.simPreset = btn.dataset.simPreset;
      document.querySelectorAll('[data-sim-preset]').forEach((b) => b.classList.toggle('active', b === btn));
    });
  });

  $('btn-start-sim').addEventListener('click', startSimulation);
  $('btn-home-rules').addEventListener('click', openRulesModal);
  $('btn-lobby-rules').addEventListener('click', openRulesModal);
  $('btn-open-rules').addEventListener('click', openRulesModal);

  $('btn-lobby-back').addEventListener('click', () => leaveSession(true));

  $('btn-copy-code').addEventListener('click', async () => {
    const code = appState.session?.roomCode;
    if (!code) return;
    try { await navigator.clipboard.writeText(code); } catch { /* ignore */ }
    showToast('Gekopieerd!', `Spelcode ${code} staat op je klembord.`, 'success');
  });

  $('btn-share-link').addEventListener('click', async () => {
    const code = appState.session?.roomCode;
    if (!code) return;
    const shareUrl = `${location.origin}/?join=${encodeURIComponent(code)}`;
    if (navigator.share) {
      try {
        await navigator.share({ title: 'Jachtseizoen', text: `Doe mee met Jachtseizoen! Spelcode: ${code}`, url: shareUrl });
        return;
      } catch (err) {
        if (err && err.name === 'AbortError') return;
      }
    }
    try { await navigator.clipboard.writeText(shareUrl); } catch { /* ignore */ }
    showToast('Uitnodigingslink gekopieerd!', shareUrl, 'success');
  });

  $('toggle-show-hunters').addEventListener('change', (e) => {
    if (!appState.session || !isLocalHost()) return;
    sendMessage({
      type: 'updateSettings',
      settings: { ...appState.session.settings, preset: null, showHuntersToFugitive: Boolean(e.target.checked) },
    });
  });

  $('toggle-random-challenges').addEventListener('change', (e) => {
    if (!appState.session || !isLocalHost()) return;
    sendMessage({
      type: 'updateSettings',
      settings: { ...appState.session.settings, preset: null, randomChallengesEnabled: Boolean(e.target.checked) },
    });
  });

  $('btn-complete-challenge').addEventListener('click', () => {
    sendMessage({ type: 'completeChallenge' });
  });

  $('btn-next-challenge').addEventListener('click', () => {
    sendMessage({ type: 'triggerChallenge' });
  });

  $('btn-start-game').addEventListener('click', () => {
    sendMessage({ type: 'startGame', allowSinglePlayer: false });
  });

  $('btn-game-exit').addEventListener('click', () => {
    if (isLocalHost() && appState.session?.phase !== 'finished') {
      if (confirm('Wil je het spel voor iedereen stoppen? (Annuleren = alleen zelf verlaten)')) {
        sendMessage({ type: 'endGame' });
        return;
      }
    }
    if (confirm('Weet je zeker dat je deze spelkamer wilt verlaten?')) {
      leaveSession(true);
    }
  });

  document.querySelectorAll('.speed-pill').forEach((btn) => {
    btn.addEventListener('click', () => {
      appState.simSpeed = Number(btn.dataset.speed);
      if (appState.simClient) appState.simClient.setSpeed(appState.simSpeed);
      renderGameHudOnly();
    });
  });

  $('btn-sim-ping').addEventListener('click', () => sendMessage({ type: 'triggerManualPing' }));
  $('btn-sim-catch').addEventListener('click', () => appState.simClient?.simulateCatchProximity());

  $('btn-reconnect').addEventListener('click', () => {
    const code = appState.session?.roomCode || appState.lastRoomCode;
    const pid = appState.localPlayerId || appState.lastPlayerId;
    if (!code || !pid) return;
    cancelAutoReconnect();
    connectOnline(
      { type: 'joinRoom', roomCode: code, playerName: cleanName(), playerId: pid },
      { preserveSession: Boolean(appState.session) },
    );
  });

  const retryGpsHandler = () => {
    appState.gpsError = null;
    startGpsTracking({ forceRestart: true });
    requestOneShotGps({ highAccuracy: true });
    showToast('GPS vernieuwen...', 'Zoeken naar jouw actuele locatie.', 'info');
  };
  $('btn-lobby-gps-retry').addEventListener('click', retryGpsHandler);
  $('btn-game-gps-retry').addEventListener('click', retryGpsHandler);

  $('pending-catch-banner').addEventListener('click', openCatchModal);
  $('btn-open-pings').addEventListener('click', openPingsModal);
  $('btn-center-map').addEventListener('click', () => {
    appState.focusedFugitiveId = null;
    centerGameMap();
    renderGameHudOnly();
    if (appState.session) updateGameMap(appState.session);
  });

  $('btn-primary-action').addEventListener('click', () => {
    if (localRole() === 'hunter') openCatchModal();
    else sendMessage({ type: 'triggerManualPing' });
  });

  $('btn-replay-sim').addEventListener('click', startSimulation);
  $('btn-go-home').addEventListener('click', () => leaveSession(true));

  $('toast-banner').addEventListener('click', () => $('toast-banner').classList.add('hidden'));

  document.querySelectorAll('[data-close-modal]').forEach((btn) => {
    btn.addEventListener('click', () => closeModal(btn.dataset.closeModal));
  });
  document.querySelectorAll('.modal-backdrop').forEach((backdrop) => {
    backdrop.addEventListener('click', (e) => {
      if (e.target === backdrop) backdrop.classList.add('hidden');
    });
  });

  $('tab-pings').addEventListener('click', () => { appState.historyTab = 'pings'; openPingsModal(); });
  $('tab-events').addEventListener('click', () => { appState.historyTab = 'events'; openPingsModal(); });

  // Auto-fill ?join=CODE invite link
  const params = new URLSearchParams(location.search);
  const joinParam = params.get('join');
  if (joinParam) {
    const cleanCode = joinParam.toUpperCase().replace(/[^A-Z0-9]/g, '').slice(0, 6);
    codeInput.value = cleanCode;
    history.replaceState({}, '', location.pathname);
    if (cleanCode.length >= 4) {
      setTimeout(() => {
        showToast(`Uitgenodigd voor kamer ${cleanCode}`, 'Vul je naam in en tik op Deelnemen.', 'info');
        codeInput.scrollIntoView({ behavior: 'smooth', block: 'center' });
      }, 150);
    }
  }
}

// Register service worker for PWA install & offline shell
if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js', { updateViaCache: 'none' })
      .then((reg) => reg.update().catch(() => {}))
      .catch(() => {});
  });
}

bindEvents();
updateHomeControls();
renderActiveScreen();
