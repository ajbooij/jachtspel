import http from 'node:http';
import path from 'node:path';
import os from 'node:os';
import { readFile, stat } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { GameStore } from './gameStore.js';
import { attachWebSocketServer } from './websocket.js';

const MODULE_DIR = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(MODULE_DIR, '../public');

const MIME_TYPES = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.webmanifest': 'application/manifest+json; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.ico': 'image/x-icon',
};

function getLocalIPv4Addresses() {
  const results = [];
  const interfaces = os.networkInterfaces();
  for (const entries of Object.values(interfaces)) {
    if (!entries) continue;
    for (const info of entries) {
      if (info.family === 'IPv4' && !info.internal) {
        results.push(info.address);
      }
    }
  }
  return results;
}

async function serveStaticFile(req, res, pathname) {
  let decodedPath;
  try {
    decodedPath = decodeURIComponent(pathname);
  } catch {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.writeHead(400);
    res.end(JSON.stringify({ error: 'Invalid path encoding' }));
    return;
  }

  // Normalize and enforce containment inside PUBLIC_DIR
  const normalized = path.posix.normalize(decodedPath === '/' ? '/index.html' : decodedPath);
  if (normalized.includes('..') || normalized.includes('\0')) {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.writeHead(403);
    res.end(JSON.stringify({ error: 'Forbidden' }));
    return;
  }

  const relativePath = normalized.replace(/^\/+/, '');
  const resolvedPath = path.resolve(PUBLIC_DIR, relativePath);
  if (!resolvedPath.startsWith(PUBLIC_DIR + path.sep)) {
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.writeHead(403);
    res.end(JSON.stringify({ error: 'Forbidden' }));
    return;
  }

  try {
    const fileStat = await stat(resolvedPath);
    if (!fileStat.isFile()) {
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.writeHead(404);
      res.end(JSON.stringify({ error: 'Not found' }));
      return;
    }

    const ext = path.extname(resolvedPath).toLowerCase();
    const contentType = MIME_TYPES[ext] || 'application/octet-stream';
    res.setHeader('Content-Type', contentType);
    if (ext === '.html' || ext === '.js' || ext === '.mjs' || ext === '.css' || ext === '.webmanifest') {
      res.setHeader('Cache-Control', 'no-cache');
    } else {
      res.setHeader('Cache-Control', 'public, max-age=3600');
    }

    if (req.method === 'HEAD') {
      res.setHeader('Content-Length', String(fileStat.size));
      res.writeHead(200);
      res.end();
      return;
    }

    const data = await readFile(resolvedPath);
    res.writeHead(200);
    res.end(data);
  } catch (err) {
    if (err && (err.code === 'ENOENT' || err.code === 'ENOTDIR')) {
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.writeHead(404);
      res.end(JSON.stringify({ error: 'Not found' }));
      return;
    }
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.writeHead(500);
    res.end(JSON.stringify({ error: 'Internal server error' }));
  }
}

export function createJachtseizoenServer({
  port = Number(process.env.PORT || 8765),
  host = process.env.HOST || '0.0.0.0',
  tickIntervalMs = 1000,
  nowFn = () => Date.now(),
} = {}) {
  const store = new GameStore({ nowFn });

  const server = http.createServer((req, res) => {
    res.setHeader('Access-Control-Allow-Origin', '*');

    const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);

    if (req.method === 'GET' && url.pathname === '/health') {
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.writeHead(200);
      res.end(JSON.stringify({
        status: 'ok',
        rooms: store.getRoomCount(),
        timestamp: nowFn(),
      }));
      return;
    }

    const roomMatch = url.pathname.match(/^\/rooms\/([A-Za-z0-9]{4,10})$/);
    if (req.method === 'GET' && roomMatch) {
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      const summary = store.getRoomSummary(roomMatch[1]);
      if (!summary) {
        res.writeHead(404);
        res.end(JSON.stringify({ exists: false, message: 'Spelkamer niet gevonden.' }));
        return;
      }
      res.writeHead(200);
      res.end(JSON.stringify(summary));
      return;
    }

    if (req.method === 'GET' || req.method === 'HEAD') {
      // Raw req.url path traversal guard before URL normalization resolves ".."
      const rawPath = (req.url || '/').split('?')[0];
      if (rawPath.includes('..') || rawPath.toLowerCase().includes('%2e%2e')) {
        res.setHeader('Content-Type', 'application/json; charset=utf-8');
        res.writeHead(403);
        res.end(JSON.stringify({ error: 'Forbidden' }));
        return;
      }
      void serveStaticFile(req, res, url.pathname);
      return;
    }

    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    res.writeHead(404);
    res.end(JSON.stringify({ error: 'Not found' }));
  });

  const wsServer = attachWebSocketServer(server, {
    path: '/ws',
    onConnection(conn) {
      const session = { roomCode: null, playerId: null };

      conn.on('message', (raw) => {
        store.handleMessage(conn, session, raw);
      });

      conn.on('close', () => {
        store.handleDisconnect(session, conn);
      });

      conn.on('error', () => {
        store.handleDisconnect(session, conn);
      });
    },
  });

  let tickTimer = null;

  return {
    server,
    store,
    start() {
      return new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(port, host, () => {
          server.off('error', reject);
          tickTimer = setInterval(() => store.tickAll(), tickIntervalMs);
          tickTimer.unref();
          resolve(server.address());
        });
      });
    },
    stop() {
      return new Promise((resolve) => {
        if (tickTimer) {
          clearInterval(tickTimer);
          tickTimer = null;
        }
        wsServer.closeAll();
        server.closeAllConnections?.();
        if (!server.listening) {
          resolve();
          return;
        }
        server.close(() => resolve());
      });
    },
  };
}

const isDirectExecution = process.argv[1]
  && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);

if (isDirectExecution) {
  const port = Number(process.env.PORT || 8765);
  const host = process.env.HOST || '0.0.0.0';
  const app = createJachtseizoenServer({ port, host });
  app.start().then((address) => {
    const shownPort = typeof address === 'object' && address ? address.port : port;
    console.log('');
    console.log('🎯 Jachtseizoen Web App (iPhone & Android) + Multiplayer Server');
    console.log(`   Lokaal openen:   http://localhost:${shownPort}`);
    const lanIps = getLocalIPv4Addresses();
    for (const ip of lanIps) {
      console.log(`   Op zelfde Wi-Fi: http://${ip}:${shownPort}`);
    }
    console.log(`   WebSocket:       ws://${lanIps[0] || host}:${shownPort}/ws`);
    console.log(`   Healthcheck:     http://localhost:${shownPort}/health`);
    console.log('');
    console.log('💡 Tip voor echte GPS op straat: start een gratis HTTPS-tunnel met:');
    console.log(`   cloudflared tunnel --url http://localhost:${shownPort}`);
    console.log('');
  });

  const shutdown = () => {
    console.log('\nServer wordt afgesloten...');
    app.stop().then(() => process.exit(0));
  };
  process.on('SIGINT', shutdown);
  process.on('SIGTERM', shutdown);
}
