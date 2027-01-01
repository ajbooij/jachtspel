import test from 'node:test';
import assert from 'node:assert/strict';
import { GameStore, haversineDistanceMeters } from '../src/gameStore.js';

function makeMockConn() {
  const sent = [];
  return {
    isOpen: true,
    sent,
    send(raw) {
      sent.push(JSON.parse(raw));
      return true;
    },
    lastOfType(type) {
      for (let i = sent.length - 1; i >= 0; i -= 1) {
        if (sent[i].type === type) return sent[i];
      }
      return null;
    },
  };
}

test('GameStore enforces strict privacy, pings, catch, and timer expiry', () => {
  let fakeNow = 1_700_000_000_000;
  const store = new GameStore({ nowFn: () => fakeNow });

  const hostConn = makeMockConn();
  const hostSession = { roomCode: null, playerId: null };
  store.handleMessage(hostConn, hostSession, JSON.stringify({
    type: 'createRoom',
    playerName: 'Bram',
    settings: {
      gameDurationSeconds: 180,
      headStartSeconds: 30,
      pingIntervalSeconds: 60,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      preset: 'demoSneltest',
    },
  }));

  const roomCode = hostConn.lastOfType('welcome').roomCode;
  assert.equal(roomCode.length, 6);

  const guestConn = makeMockConn();
  const guestSession = { roomCode: null, playerId: null };
  store.handleMessage(guestConn, guestSession, JSON.stringify({
    type: 'joinRoom',
    roomCode,
    playerName: 'Lisa',
  }));

  const hostId = hostSession.playerId;
  const guestId = guestSession.playerId;

  // Assign host fugitive and guest hunter
  store.handleMessage(hostConn, hostSession, JSON.stringify({
    type: 'assignRole',
    targetPlayerId: hostId,
    role: 'fugitive',
  }));
  store.handleMessage(hostConn, hostSession, JSON.stringify({
    type: 'assignRole',
    targetPlayerId: guestId,
    role: 'hunter',
  }));
  let state = hostConn.lastOfType('stateSync').state;
  assert.equal(state.players.find((p) => p.id === hostId).role, 'fugitive');
  assert.equal(state.players.find((p) => p.id === guestId).role, 'hunter');

  // Start game (headStart = 30s)
  store.handleMessage(hostConn, hostSession, JSON.stringify({ type: 'startGame' }));
  state = hostConn.lastOfType('stateSync').state;
  assert.equal(state.phase, 'headStart');

  // Fugitive updates live location -> hunter MUST NOT receive it
  store.handleMessage(hostConn, hostSession, JSON.stringify({
    type: 'updateLocation',
    latitude: 52.0907,
    longitude: 5.1214,
    accuracyMeters: 6,
  }));
  store.handleMessage(guestConn, guestSession, JSON.stringify({
    type: 'updateLocation',
    latitude: 52.0894,
    longitude: 5.1102,
    accuracyMeters: 6,
  }));

  const hunterSync = guestConn.lastOfType('stateSync');
  assert.equal(hunterSync.fugitiveLiveLocation, null);
  assert.equal(hunterSync.state.players.find((p) => p.id === hostId).lastLocation, null);

  // Fugitive does NOT see hunter when showHuntersToFugitive === false
  const fugSync = hostConn.lastOfType('stateSync');
  assert.equal(fugSync.fugitiveLiveLocation.latitude, 52.0907);
  assert.equal(fugSync.state.players.find((p) => p.id === guestId).lastLocation, null);

  // Advance clock past headStart -> hunting + automatic ping #1
  fakeNow += 30_000;
  store.tickAll(fakeNow);
  const afterHeadStart = guestConn.lastOfType('stateSync');
  assert.equal(afterHeadStart.state.phase, 'hunting');
  assert.equal(afterHeadStart.state.pings.length, 1);
  assert.equal(afterHeadStart.state.pings[0].coordinate.latitude, 52.0907);
  assert.equal(afterHeadStart.fugitiveLiveLocation, null);

  // Catch request -> reject -> request -> accept
  store.handleMessage(guestConn, guestSession, JSON.stringify({ type: 'requestCatch', note: 'Bij de Dom' }));
  assert.ok(hostConn.lastOfType('stateSync').state.pendingCatch !== null);

  store.handleMessage(hostConn, hostSession, JSON.stringify({ type: 'respondCatch', accept: false }));
  assert.equal(guestConn.lastOfType('stateSync').state.pendingCatch, null);
  assert.equal(guestConn.lastOfType('stateSync').state.phase, 'hunting');

  store.handleMessage(guestConn, guestSession, JSON.stringify({ type: 'requestCatch', note: 'Nu echt!' }));
  store.handleMessage(hostConn, hostSession, JSON.stringify({ type: 'respondCatch', accept: true }));
  const caughtState = guestConn.lastOfType('stateSync').state;
  assert.equal(caughtState.phase, 'finished');
  assert.equal(caughtState.winner, 'hunters');
  assert.equal(caughtState.endReason, 'caught');

  // Distance sanity check (Utrecht Centraal -> Domtoren ~780m)
  const dist = haversineDistanceMeters(
    { latitude: 52.0894, longitude: 5.1102 },
    { latitude: 52.0907, longitude: 5.1214 },
  );
  assert.ok(dist > 700 && dist < 900);
});

test('GameStore evicts idle disconnected rooms after roomIdleTtlMs and keeps connected rooms', () => {
  let fakeNow = 1_700_000_000_000;
  const store = new GameStore({ nowFn: () => fakeNow, roomIdleTtlMs: 60_000 });

  // Room 1: disconnected after game start -> should be evicted once idle >= TTL
  const conn1 = makeMockConn();
  const sess1 = { roomCode: null, playerId: null };
  store.handleMessage(conn1, sess1, JSON.stringify({ type: 'createRoom', playerName: 'A' }));
  const code1 = conn1.lastOfType('welcome').roomCode;
  const room1 = store.rooms.get(code1);
  room1.phase = 'hunting';
  store.handleDisconnect(sess1);

  // Room 2: still has a connected player -> must NOT be evicted
  const conn2 = makeMockConn();
  const sess2 = { roomCode: null, playerId: null };
  store.handleMessage(conn2, sess2, JSON.stringify({ type: 'createRoom', playerName: 'B' }));
  const code2 = conn2.lastOfType('welcome').roomCode;

  assert.equal(store.getRoomCount(), 2);

  // Before TTL: both rooms stay
  fakeNow += 30_000;
  store.tickAll(fakeNow);
  assert.equal(store.getRoomCount(), 2);

  // At TTL: disconnected idle room is evicted, connected room stays
  fakeNow += 35_000;
  store.tickAll(fakeNow);
  assert.equal(store.rooms.has(code1), false);
  assert.equal(store.rooms.has(code2), true);
  assert.equal(store.getRoomCount(), 1);
});

test('GameStore accepts catchRadiusMeters: 0 (Tikken) and clamps negative values to 0', () => {
  const store = new GameStore();
  const conn = makeMockConn();
  const sess = { roomCode: null, playerId: null };

  store.handleMessage(conn, sess, JSON.stringify({
    type: 'createRoom',
    playerName: 'Host',
    settings: { catchRadiusMeters: 0 },
  }));
  let state = conn.lastOfType('stateSync').state;
  assert.equal(state.settings.catchRadiusMeters, 0);

  store.handleMessage(conn, sess, JSON.stringify({
    type: 'updateSettings',
    settings: { ...state.settings, catchRadiusMeters: -15 },
  }));
  state = conn.lastOfType('stateSync').state;
  assert.equal(state.settings.catchRadiusMeters, 0);

  store.handleMessage(conn, sess, JSON.stringify({
    type: 'updateSettings',
    settings: { ...state.settings, catchRadiusMeters: 50 },
  }));
  state = conn.lastOfType('stateSync').state;
  assert.equal(state.settings.catchRadiusMeters, 50);

  store.handleMessage(conn, sess, JSON.stringify({
    type: 'updateSettings',
    settings: { ...state.settings, catchRadiusMeters: 0, preset: null },
  }));
  state = conn.lastOfType('stateSync').state;
  assert.equal(state.settings.catchRadiusMeters, 0);
});

test('GameStore supports multiple separate fugitives with individual pings, privacy, and catch-all win', () => {
  let fakeNow = 1_700_000_000_000;
  const store = new GameStore({ nowFn: () => fakeNow });
  const hunter = { conn: makeMockConn(), sess: { roomCode: null, playerId: null } };
  const fug1 = { conn: makeMockConn(), sess: { roomCode: null, playerId: null } };
  const fug2 = { conn: makeMockConn(), sess: { roomCode: null, playerId: null } };

  store.handleMessage(hunter.conn, hunter.sess, JSON.stringify({
    type: 'createRoom',
    playerName: 'Jager',
    settings: { headStartSeconds: 0, pingIntervalSeconds: 60, gameDurationSeconds: 600 },
  }));
  const roomCode = hunter.conn.lastOfType('welcome').roomCode;
  store.handleMessage(fug1.conn, fug1.sess, JSON.stringify({ type: 'joinRoom', roomCode, playerName: 'Team A' }));
  store.handleMessage(fug2.conn, fug2.sess, JSON.stringify({ type: 'joinRoom', roomCode, playerName: 'Team B' }));
  store.handleMessage(hunter.conn, hunter.sess, JSON.stringify({ type: 'assignRole', targetPlayerId: fug2.sess.playerId, role: 'fugitive' }));

  let state = hunter.conn.lastOfType('stateSync').state;
  assert.equal(state.players.filter((p) => p.role === 'fugitive').length, 2);

  store.handleMessage(hunter.conn, hunter.sess, JSON.stringify({ type: 'startGame' }));
  store.handleMessage(fug1.conn, fug1.sess, JSON.stringify({ type: 'updateLocation', latitude: 52.090, longitude: 5.120 }));
  store.handleMessage(fug2.conn, fug2.sess, JSON.stringify({ type: 'updateLocation', latitude: 52.095, longitude: 5.130 }));

  // Separate privacy: fug1 cannot see fug2's live location, hunter sees neither
  assert.equal(fug1.conn.lastOfType('stateSync').state.players.find((p) => p.id === fug2.sess.playerId).lastLocation, null);
  assert.equal(fug2.conn.lastOfType('stateSync').state.players.find((p) => p.id === fug1.sess.playerId).lastLocation, null);
  const hunterState = hunter.conn.lastOfType('stateSync');
  assert.equal(hunterState.fugitiveLiveLocation, null);
  assert.equal(hunterState.state.pings.length, 2);
  assert.ok(hunterState.state.pings.some((p) => p.playerName === 'Team A'));
  assert.ok(hunterState.state.pings.some((p) => p.playerName === 'Team B'));

  // Catch Team A -> game stays hunting, Team B cannot respond for Team A
  store.handleMessage(hunter.conn, hunter.sess, JSON.stringify({ type: 'requestCatch', targetFugitiveId: fug1.sess.playerId }));
  store.handleMessage(fug2.conn, fug2.sess, JSON.stringify({ type: 'respondCatch', accept: true }));
  assert.ok(hunter.conn.lastOfType('stateSync').state.pendingCatch !== null);
  store.handleMessage(fug1.conn, fug1.sess, JSON.stringify({ type: 'respondCatch', accept: true }));
  state = hunter.conn.lastOfType('stateSync').state;
  assert.equal(state.phase, 'hunting');
  assert.equal(state.players.find((p) => p.id === fug1.sess.playerId).isCaught, true);

  // Catch Team B -> now all fugitives caught -> hunters win!
  store.handleMessage(hunter.conn, hunter.sess, JSON.stringify({ type: 'requestCatch', targetFugitiveId: fug2.sess.playerId }));
  store.handleMessage(fug2.conn, fug2.sess, JSON.stringify({ type: 'respondCatch', accept: true }));
  state = hunter.conn.lastOfType('stateSync').state;
  assert.equal(state.phase, 'finished');
  assert.equal(state.winner, 'hunters');
  assert.equal(state.endReason, 'caught');
});

test('GameStore ignores stale socket disconnect after reconnect and exposes privacy-safe hasLocation', () => {
  const store = new GameStore();
  const hostConn = makeMockConn();
  const hostSess = { roomCode: null, playerId: null };
  store.handleMessage(hostConn, hostSess, JSON.stringify({ type: 'createRoom', playerName: 'Host' }));
  const roomCode = hostConn.lastOfType('welcome').roomCode;

  const oldConn = makeMockConn();
  const oldSess = { roomCode: null, playerId: null };
  store.handleMessage(oldConn, oldSess, JSON.stringify({ type: 'joinRoom', roomCode, playerName: 'Team A' }));
  const playerId = oldSess.playerId;

  // Before GPS lock: hasLocation is false
  assert.equal(hostConn.lastOfType('stateSync').state.players.find((p) => p.id === playerId).hasLocation, false);

  // Reconnect on new socket before old socket's close event fires
  const newConn = makeMockConn();
  const newSess = { roomCode: null, playerId: null };
  store.handleMessage(newConn, newSess, JSON.stringify({ type: 'joinRoom', roomCode, playerName: 'Team A', playerId }));

  // Stale socket closes -> player MUST stay connected with newConn intact
  store.handleDisconnect(oldSess, oldConn);
  const afterStale = hostConn.lastOfType('stateSync').state.players.find((p) => p.id === playerId);
  assert.equal(afterStale.isConnected, true);

  // First GPS lock flips hasLocation: true for host, while lastLocation remains strictly null
  store.handleMessage(newConn, newSess, JSON.stringify({ type: 'updateLocation', latitude: 52.091, longitude: 5.121 }));
  const hostView = hostConn.lastOfType('stateSync').state.players.find((p) => p.id === playerId);
  assert.equal(hostView.hasLocation, true);
  assert.equal(hostView.lastLocation, null);
});

test('GameStore clears pendingCatch and finishes game when last uncaught fugitive leaves', () => {
  const store = new GameStore();
  const hostConn = makeMockConn();
  const hostSess = { roomCode: null, playerId: null };
  store.handleMessage(hostConn, hostSess, JSON.stringify({
    type: 'createRoom',
    playerName: 'Jager',
    settings: { headStartSeconds: 0, pingIntervalSeconds: 60, gameDurationSeconds: 600 },
  }));
  const roomCode = hostConn.lastOfType('welcome').roomCode;

  const fugConn = makeMockConn();
  const fugSess = { roomCode: null, playerId: null };
  store.handleMessage(fugConn, fugSess, JSON.stringify({ type: 'joinRoom', roomCode, playerName: 'Vlucht' }));
  const fugId = fugSess.playerId;

  store.handleMessage(hostConn, hostSess, JSON.stringify({ type: 'startGame' }));
  store.handleMessage(hostConn, hostSess, JSON.stringify({ type: 'requestCatch', targetFugitiveId: fugId }));
  assert.ok(hostConn.lastOfType('stateSync').state.pendingCatch !== null);

  // Fugitive leaves mid-game while targeted by pendingCatch -> pendingCatch cleared, hunters win
  store.handleMessage(fugConn, fugSess, JSON.stringify({ type: 'leaveRoom' }));
  const finalState = hostConn.lastOfType('stateSync').state;
  assert.equal(finalState.pendingCatch, null);
  assert.equal(finalState.phase, 'finished');
  assert.equal(finalState.winner, 'hunters');
  assert.equal(finalState.endReason, 'caught');
});
