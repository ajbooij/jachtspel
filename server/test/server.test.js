import test from 'node:test';
import assert from 'node:assert/strict';
import { createJachtseizoenServer } from '../src/server.js';

function connectClient(port) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(`ws://127.0.0.1:${port}/ws`);
    const queue = [];
    const waiters = [];

    ws.addEventListener('message', (event) => {
      const data = JSON.parse(String(event.data));
      if (waiters.length > 0) {
        const waiter = waiters.shift();
        waiter.resolve(data);
      } else {
        queue.push(data);
      }
    });

    ws.addEventListener('open', () => {
      resolve({
        ws,
        send(obj) {
          ws.send(JSON.stringify(obj));
        },
        nextMessage(timeoutMs = 3000) {
          if (queue.length > 0) {
            return Promise.resolve(queue.shift());
          }
          return new Promise((res, rej) => {
            const timer = setTimeout(() => {
              const idx = waiters.indexOf(entry);
              if (idx !== -1) waiters.splice(idx, 1);
              rej(new Error(`Timed out waiting for WebSocket message after ${timeoutMs}ms`));
            }, timeoutMs);
            const entry = {
              resolve(val) {
                clearTimeout(timer);
                res(val);
              },
            };
            waiters.push(entry);
          });
        },
        async waitFor(predicate, timeoutMs = 4000) {
          const deadline = Date.now() + timeoutMs;
          while (Date.now() < deadline) {
            const remaining = Math.max(100, deadline - Date.now());
            const msg = await this.nextMessage(remaining);
            if (predicate(msg)) return msg;
          }
          throw new Error('Timed out waiting for matching message');
        },
        close() {
          ws.close();
        },
      });
    });

    ws.addEventListener('error', (err) => reject(err));
  });
}

async function setupRoom(port, settings = {}) {
  const host = await connectClient(port);
  const guest = await connectClient(port);

  host.send({
    type: 'createRoom',
    playerName: 'Bram',
    settings: {
      gameDurationSeconds: 300,
      headStartSeconds: 2,
      pingIntervalSeconds: 2,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      preset: 'demoSneltest',
      ...settings,
    },
  });

  const hostWelcome = await host.waitFor((m) => m.type === 'welcome');
  await host.waitFor((m) => m.type === 'stateSync');

  guest.send({
    type: 'joinRoom',
    roomCode: hostWelcome.roomCode,
    playerName: 'Lisa',
  });

  const guestWelcome = await guest.waitFor((m) => m.type === 'welcome');
  const guestJoinState = await guest.waitFor((m) => m.type === 'stateSync');
  await host.waitFor((m) => m.type === 'stateSync' && m.state.players.length === 2);

  return {
    roomCode: hostWelcome.roomCode,
    host,
    guest,
    hostId: hostWelcome.playerId,
    guestId: guestWelcome.playerId,
    guestJoinState,
  };
}

test('GET /health returns 200 ok', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 100 });
  const addr = await app.start();
  try {
    const res = await fetch(`http://127.0.0.1:${addr.port}/health`);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.status, 'ok');
    assert.equal(body.rooms, 0);
  } finally {
    await app.stop();
  }
});

test('Room creation, join, and multiple fugitives support', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 100 });
  const addr = await app.start();
  try {
    const { roomCode, host, guest, hostId, guestId } = await setupRoom(addr.port);
    assert.equal(roomCode.length, 6);

    // Check GET /rooms/:code
    const roomRes = await fetch(`http://127.0.0.1:${addr.port}/rooms/${roomCode}`);
    assert.equal(roomRes.status, 200);
    const roomSummary = await roomRes.json();
    assert.equal(roomSummary.exists, true);
    assert.equal(roomSummary.playerCount, 2);

    // Assign host as fugitive -> guest remains fugitive too (multiple separate fugitives allowed)
    host.send({ type: 'assignRole', targetPlayerId: hostId, role: 'fugitive' });
    const updated = await host.waitFor(
      (m) => m.type === 'stateSync' && m.state.players.find((p) => p.id === hostId)?.role === 'fugitive',
    );
    assert.equal(updated.state.players.find((p) => p.id === guestId).role, 'fugitive');

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Strict privacy: hunters never see fugitive live location during headStart or hunting', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const { host, guest, guestId } = await setupRoom(addr.port, {
      headStartSeconds: 30,
      pingIntervalSeconds: 20,
      gameDurationSeconds: 600,
    });

    // Host is hunter, guest (Lisa) is fugitive
    host.send({ type: 'startGame' });
    await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'headStart');
    await guest.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'headStart');

    // Fugitive sends live GPS update
    guest.send({
      type: 'updateLocation',
      latitude: 52.0907,
      longitude: 5.1214,
      accuracyMeters: 8,
    });

    // Fugitive sees their own live location
    const fugSync = await guest.waitFor((m) => m.type === 'stateSync' && m.fugitiveLiveLocation !== null);
    assert.equal(fugSync.fugitiveLiveLocation.latitude, 52.0907);

    // Trigger a stateSync to the hunter by sending hunter location
    host.send({
      type: 'updateLocation',
      latitude: 52.089,
      longitude: 5.11,
      accuracyMeters: 10,
    });

    const hunterSync = await host.waitFor((m) => m.type === 'stateSync');
    assert.equal(hunterSync.fugitiveLiveLocation, null);
    const fugInHunterView = hunterSync.state.players.find((p) => p.id === guestId);
    assert.equal(fugInHunterView.lastLocation, null);

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Automatic headStart -> hunting transition emits ping #1 with fugitive coordinate', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 80 });
  const addr = await app.start();
  try {
    const { host, guest } = await setupRoom(addr.port, {
      headStartSeconds: 1,
      pingIntervalSeconds: 10,
      gameDurationSeconds: 120,
    });

    guest.send({
      type: 'updateLocation',
      latitude: 52.0912,
      longitude: 5.1225,
      accuracyMeters: 5,
    });
    await guest.waitFor((m) => m.type === 'stateSync' && m.fugitiveLiveLocation !== null);

    host.send({ type: 'startGame' });

    const huntingSync = await host.waitFor(
      (m) => m.type === 'stateSync' && m.state.phase === 'hunting' && m.state.pings.length === 1,
      3000,
    );
    assert.equal(huntingSync.state.pings[0].index, 1);
    assert.equal(huntingSync.state.pings[0].coordinate.latitude, 52.0912);
    assert.equal(huntingSync.state.pings[0].coordinate.longitude, 5.1225);
    assert.equal(huntingSync.fugitiveLiveLocation, null);

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Catch request confirm ends game with hunters winning; reject returns to hunting', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 80 });
  const addr = await app.start();
  try {
    const { host, guest } = await setupRoom(addr.port, {
      headStartSeconds: 0,
      pingIntervalSeconds: 60,
      gameDurationSeconds: 600,
    });

    guest.send({ type: 'updateLocation', latitude: 52.0907, longitude: 5.1214, accuracyMeters: 5 });
    host.send({ type: 'updateLocation', latitude: 52.0908, longitude: 5.1215, accuracyMeters: 5 });
    await guest.waitFor((m) => m.type === 'stateSync' && m.fugitiveLiveLocation !== null);

    host.send({ type: 'startGame' });
    await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');
    await guest.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');

    // First request -> reject
    host.send({ type: 'requestCatch', note: 'Gezien bij de Dom!' });
    await guest.waitFor((m) => m.type === 'stateSync' && m.state.pendingCatch !== null);

    guest.send({ type: 'respondCatch', accept: false });
    const afterReject = await host.waitFor(
      (m) => m.type === 'stateSync' && m.state.pendingCatch === null && m.state.phase === 'hunting',
    );
    assert.equal(afterReject.state.phase, 'hunting');
    assert.equal(afterReject.state.pendingCatch, null);

    // Second request -> accept
    host.send({ type: 'requestCatch', note: 'Nu echt gepakt!' });
    const pending = await guest.waitFor((m) => m.type === 'stateSync' && m.state.pendingCatch !== null);
    assert.ok(pending.state.pendingCatch.distanceMeters !== null);

    guest.send({ type: 'respondCatch', accept: true });
    const finished = await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'finished');
    assert.equal(finished.state.winner, 'hunters');
    assert.equal(finished.state.endReason, 'caught');

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Timer expiry finishes game with fugitive winning', async () => {
  let fakeNow = 1_700_000_000_000;
  const app = createJachtseizoenServer({
    port: 0,
    host: '127.0.0.1',
    tickIntervalMs: 60000,
    nowFn: () => fakeNow,
  });
  const addr = await app.start();
  try {
    const { roomCode, host, guest } = await setupRoom(addr.port, {
      headStartSeconds: 0,
      pingIntervalSeconds: 60,
      gameDurationSeconds: 120,
    });

    host.send({ type: 'startGame' });
    await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');

    fakeNow += 121_000;
    app.store.tickRoom(app.store.rooms.get(roomCode), fakeNow);

    const finished = await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'finished');
    assert.equal(finished.state.winner, 'fugitive');
    assert.equal(finished.state.endReason, 'timeExpired');

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Late fugitive GPS lock during hunting immediately emits Ping #1', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const { host, guest } = await setupRoom(addr.port, {
      headStartSeconds: 0,
      pingIntervalSeconds: 600,
      gameDurationSeconds: 1800,
    });

    // Start hunting WITHOUT fugitive location yet
    host.send({ type: 'startGame' });
    const initial = await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');
    assert.equal(initial.state.pings.length, 0);

    // Fugitive gets GPS fix moments later -> Ping #1 must emit immediately
    guest.send({
      type: 'updateLocation',
      latitude: 52.0933,
      longitude: 5.1183,
      accuracyMeters: 7,
    });

    const afterFix = await host.waitFor((m) => m.type === 'stateSync' && m.state.pings.length === 1);
    assert.equal(afterFix.state.pings[0].index, 1);
    assert.equal(afterFix.state.pings[0].coordinate.latitude, 52.0933);
    assert.equal(afterFix.fugitiveLiveLocation, null);

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Disconnected player can reconnect by playerId during active game', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const { roomCode, host, guest, guestId } = await setupRoom(addr.port, {
      headStartSeconds: 0,
      pingIntervalSeconds: 60,
      gameDurationSeconds: 600,
    });

    host.send({ type: 'startGame' });
    await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');
    await guest.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');

    guest.close();
    await host.waitFor(
      (m) => m.type === 'stateSync' && m.state.players.find((p) => p.id === guestId)?.isConnected === false,
    );

    const reconnected = await connectClient(addr.port);
    reconnected.send({
      type: 'joinRoom',
      roomCode,
      playerName: 'Lisa',
      playerId: guestId,
    });

    const welcome = await reconnected.waitFor((m) => m.type === 'welcome');
    assert.equal(welcome.playerId, guestId);
    const synced = await reconnected.waitFor((m) => m.type === 'stateSync');
    assert.equal(synced.state.phase, 'hunting');
    assert.equal(synced.state.players.find((p) => p.id === guestId).isConnected, true);

    host.close();
    reconnected.close();
  } finally {
    await app.stop();
  }
});

test('Customizing settings clears preset to null and rejects unknown preset values', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const { host, guest } = await setupRoom(addr.port, { preset: 'stukTVKlassiek' });

    host.send({
      type: 'updateSettings',
      settings: {
        gameDurationSeconds: 2400,
        headStartSeconds: 180,
        pingIntervalSeconds: 90,
        catchRadiusMeters: 40,
        maxVehicleMinutes: 15,
        showHuntersToFugitive: true,
        preset: 'nietBestaand',
      },
    });

    const updated = await host.waitFor((m) => m.type === 'stateSync' && m.state.settings.gameDurationSeconds === 2400);
    assert.equal(updated.state.settings.preset, null);
    assert.equal(updated.state.settings.showHuntersToFugitive, true);

    // Omitting preset also clears it to null
    host.send({
      type: 'updateSettings',
      settings: {
        gameDurationSeconds: 3000,
        headStartSeconds: 180,
        pingIntervalSeconds: 90,
        catchRadiusMeters: 40,
        maxVehicleMinutes: 15,
        showHuntersToFugitive: false,
      },
    });
    const omitted = await host.waitFor((m) => m.type === 'stateSync' && m.state.settings.gameDurationSeconds === 3000);
    assert.equal(omitted.state.settings.preset, null);

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('app.stop() resolves promptly even after HTTP keep-alive /health request', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  const res = await fetch(`http://127.0.0.1:${addr.port}/health`);
  assert.equal(res.status, 200);
  await res.json();

  const startedAt = Date.now();
  await app.stop();
  assert.ok(Date.now() - startedAt < 2000, 'Server stop took too long with keep-alive socket');
});

test('app.stop() resolves promptly even with an open WebSocket client', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  const client = await connectClient(addr.port);
  client.send({ type: 'createRoom', playerName: 'OpenClient' });
  await client.waitFor((m) => m.type === 'welcome');

  const startedAt = Date.now();
  await app.stop();
  assert.ok(Date.now() - startedAt < 2000, 'Server stop took too long with open WebSocket socket');
  client.close();
});

test('Serves PWA index and static assets with expected Content-Type headers', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const base = `http://127.0.0.1:${addr.port}`;

    const indexRes = await fetch(`${base}/`);
    assert.equal(indexRes.status, 200);
    assert.match(indexRes.headers.get('content-type') || '', /text\/html/);
    assert.equal(indexRes.headers.get('cache-control'), 'no-cache');
    const html = await indexRes.text();
    assert.match(html, /Jachtseizoen/);
    assert.match(html, /manifest\.webmanifest/);

    const expectedAssets = [
      ['/manifest.webmanifest', /manifest\+json/],
      ['/sw.js', /javascript/],
      ['/styles.css', /text\/css/],
      ['/app.js', /javascript/],
      ['/sim.js', /javascript/],
      ['/icon.svg', /image\/svg\+xml/],
      ['/icon-192.png', /image\/png/],
      ['/icon-512.png', /image\/png/],
    ];

    for (const [assetPath, typeRegex] of expectedAssets) {
      const res = await fetch(`${base}${assetPath}`);
      assert.equal(res.status, 200, `Expected 200 for ${assetPath}`);
      assert.match(res.headers.get('content-type') || '', typeRegex, `Unexpected Content-Type for ${assetPath}`);
    }

    const swRes = await fetch(`${base}/sw.js`);
    assert.equal(swRes.headers.get('cache-control'), 'no-cache');

    const homeHtml = await (await fetch(`${base}/`)).text();
    assert.ok(!homeHtml.includes('Direct testen (Simulatie)'), 'Simulation card should be removed from home screen');

    for (const noCachePath of ['/app.js', '/styles.css', '/sim.js', '/app.js?v=12']) {
      const res = await fetch(`${base}${noCachePath}`);
      assert.equal(res.status, 200, `Expected 200 for ${noCachePath}`);
      assert.equal(res.headers.get('cache-control'), 'no-cache', `Expected no-cache for ${noCachePath}`);
    }
  } finally {
    await app.stop();
  }
});

test('Blocks path traversal attempts outside public directory', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const http = await import('node:http');
    const checkRawPath = (rawPath) => new Promise((resolve, reject) => {
      const req = http.request({ host: '127.0.0.1', port: addr.port, path: rawPath, method: 'GET' }, (res) => {
        res.resume();
        res.on('end', () => resolve(res.statusCode));
      });
      req.on('error', reject);
      req.end();
    });

    const status1 = await checkRawPath('/../package.json');
    const status2 = await checkRawPath('/%2e%2e/package.json');
    const status3 = await checkRawPath('/%2e%2e/src/server.js');
    assert.ok(status1 === 403 || status1 === 404, `Unexpected status1: ${status1}`);
    assert.ok(status2 === 403 || status2 === 404, `Unexpected status2: ${status2}`);
    assert.ok(status3 === 403 || status3 === 404, `Unexpected status3: ${status3}`);
  } finally {
    await app.stop();
  }
});

test('WebSocket ping returns pong keep-alive with timestamp', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const client = await connectClient(addr.port);
    client.send({ type: 'ping' });
    const pong = await client.waitFor((m) => m.type === 'pong');
    assert.equal(pong.type, 'pong');
    assert.equal(typeof pong.timestamp, 'number');
    client.close();
  } finally {
    await app.stop();
  }
});

test("Eva's regels preset issues random challenge on ping and supports trigger/complete", async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const { host, guest, guestJoinState } = await setupRoom(addr.port, {
      gameDurationSeconds: 7200,
      headStartSeconds: 0,
      pingIntervalSeconds: 300,
      catchRadiusMeters: 50,
      maxVehicleMinutes: 20,
      showHuntersToFugitive: false,
      randomChallengesEnabled: true,
      preset: 'evasRegels',
    });

    assert.equal(guestJoinState.state.settings.preset, 'evasRegels');
    assert.equal(guestJoinState.state.settings.gameDurationSeconds, 7200);
    assert.equal(guestJoinState.state.settings.pingIntervalSeconds, 300);
    assert.equal(guestJoinState.state.settings.randomChallengesEnabled, true);
    assert.equal(guestJoinState.state.activeChallenge, null);

    // Start hunting and send fugitive GPS fix -> triggers Ping #1 + automatic random challenge
    host.send({ type: 'startGame' });
    await host.waitFor((m) => m.type === 'stateSync' && m.state.phase === 'hunting');
    guest.send({ type: 'updateLocation', latitude: 52.0907, longitude: 5.1214, accuracyMeters: 5 });

    const pinged = await host.waitFor(
      (m) => m.type === 'stateSync' && m.state.pings.length === 1 && m.state.activeChallenge !== null,
    );
    const firstChallengeId = pinged.state.activeChallenge.id;
    assert.ok(pinged.state.activeChallenge.text.includes('HEEL HARD'));

    // Complete challenge
    guest.send({ type: 'completeChallenge' });
    const completed = await host.waitFor(
      (m) => m.type === 'stateSync' && m.state.activeChallenge?.completedByName === 'Lisa',
    );
    assert.ok(completed.state.activeChallenge.completedAt !== null);

    // Trigger a new random challenge manually
    host.send({ type: 'triggerChallenge' });
    const rerolled = await guest.waitFor(
      (m) => m.type === 'stateSync' && m.state.activeChallenge && m.state.activeChallenge.id !== firstChallengeId,
    );
    assert.equal(rerolled.state.activeChallenge.completedByName, null);

    host.close();
    guest.close();
  } finally {
    await app.stop();
  }
});

test('Lobby room survives host WebSocket disconnect while sharing invite link', async () => {
  const app = createJachtseizoenServer({ port: 0, host: '127.0.0.1', tickIntervalMs: 5000 });
  const addr = await app.start();
  try {
    const host = await connectClient(addr.port);
    host.send({ type: 'createRoom', playerName: 'Eva' });
    const hostWelcome = await host.waitFor((m) => m.type === 'welcome');
    await host.waitFor((m) => m.type === 'stateSync');

    // Simulate mobile browser closing the WebSocket while switching to WhatsApp to share the link
    host.close();
    await new Promise((r) => setTimeout(r, 80));

    // Friend taps the shared link and joins the lobby -> room MUST still exist!
    const friend = await connectClient(addr.port);
    friend.send({ type: 'joinRoom', roomCode: hostWelcome.roomCode, playerName: 'Vriend' });
    const friendWelcome = await friend.waitFor((m) => m.type === 'welcome');
    const friendState = await friend.waitFor((m) => m.type === 'stateSync');
    assert.equal(friendWelcome.roomCode, hostWelcome.roomCode);
    assert.equal(friendState.state.players.length, 2);
    assert.equal(friendState.state.players.find((p) => p.id === hostWelcome.playerId).isConnected, false);

    // Host switches back from WhatsApp -> reconnects seamlessly with their playerId
    const hostBack = await connectClient(addr.port);
    hostBack.send({
      type: 'joinRoom',
      roomCode: hostWelcome.roomCode,
      playerName: 'Eva',
      playerId: hostWelcome.playerId,
    });
    const backWelcome = await hostBack.waitFor((m) => m.type === 'welcome');
    const backState = await hostBack.waitFor((m) => m.type === 'stateSync');
    assert.equal(backWelcome.playerId, hostWelcome.playerId);
    assert.equal(backState.state.players.length, 2);
    assert.equal(backState.state.players.find((p) => p.id === hostWelcome.playerId).isHost, true);
    assert.equal(backState.state.players.find((p) => p.id === hostWelcome.playerId).isConnected, true);

    hostBack.close();
    friend.close();
  } finally {
    await app.stop();
  }
});
