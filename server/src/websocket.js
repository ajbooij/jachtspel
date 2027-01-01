import { createHash } from 'node:crypto';
import { EventEmitter } from 'node:events';

const WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11';
const OPCODE_CONTINUATION = 0x0;
const OPCODE_TEXT = 0x1;
const OPCODE_BINARY = 0x2;
const OPCODE_CLOSE = 0x8;
const OPCODE_PING = 0x9;
const OPCODE_PONG = 0xa;
const MAX_PAYLOAD_BYTES = 2 * 1024 * 1024;

function encodeFrame(opcode, payloadBuffer = Buffer.alloc(0)) {
  const length = payloadBuffer.length;
  let header;

  if (length < 126) {
    header = Buffer.allocUnsafe(2);
    header[0] = 0x80 | (opcode & 0x0f);
    header[1] = length;
  } else if (length < 65536) {
    header = Buffer.allocUnsafe(4);
    header[0] = 0x80 | (opcode & 0x0f);
    header[1] = 126;
    header.writeUInt16BE(length, 2);
  } else {
    header = Buffer.allocUnsafe(10);
    header[0] = 0x80 | (opcode & 0x0f);
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(length), 2);
  }

  return Buffer.concat([header, payloadBuffer]);
}

export class WebSocketConnection extends EventEmitter {
  constructor(socket) {
    super();
    this.socket = socket;
    this.buffer = Buffer.alloc(0);
    this.fragmentOpcode = null;
    this.fragmentChunks = [];
    this.fragmentBytes = 0;
    this.isOpen = true;
    this.closeSent = false;

    socket.on('data', (chunk) => this._handleData(chunk));
    socket.on('end', () => {
      if (!socket.destroyed) socket.end();
      this._finalizeClose(1000, 'EOF');
    });
    socket.on('close', () => this._finalizeClose(1006, 'Socket closed'));
    socket.on('error', (err) => {
      if (this.listenerCount('error') > 0) {
        this.emit('error', err);
      }
      this._finalizeClose(1006, err.message);
    });
  }

  send(data) {
    if (!this.isOpen || this.socket.destroyed || !this.socket.writable) return false;
    const text = typeof data === 'string' ? data : JSON.stringify(data);
    const frame = encodeFrame(OPCODE_TEXT, Buffer.from(text, 'utf8'));
    this.socket.write(frame, () => {});
    return true;
  }

  ping(payload = Buffer.alloc(0)) {
    if (!this.isOpen || this.socket.destroyed || !this.socket.writable) return;
    this.socket.write(encodeFrame(OPCODE_PING, payload), () => {});
  }

  close(code = 1000, reason = '') {
    if (!this.isOpen) return;
    if (!this.closeSent && !this.socket.destroyed && this.socket.writable) {
      this.closeSent = true;
      const reasonBuf = Buffer.from(reason, 'utf8').subarray(0, 123);
      const payload = Buffer.allocUnsafe(2 + reasonBuf.length);
      payload.writeUInt16BE(code, 0);
      reasonBuf.copy(payload, 2);
      this.socket.write(encodeFrame(OPCODE_CLOSE, payload), () => {});
      this.socket.end();
    }
    this._finalizeClose(code, reason);
  }

  _finalizeClose(code, reason) {
    if (!this.isOpen) return;
    this.isOpen = false;
    this.emit('close', code, reason);
  }

  _handleData(chunk) {
    this.buffer = this.buffer.length === 0 ? chunk : Buffer.concat([this.buffer, chunk]);

    while (this.buffer.length >= 2) {
      const firstByte = this.buffer[0];
      const secondByte = this.buffer[1];
      const fin = (firstByte & 0x80) !== 0;
      const opcode = firstByte & 0x0f;
      const masked = (secondByte & 0x80) !== 0;
      let payloadLength = secondByte & 0x7f;
      let offset = 2;

      if (payloadLength === 126) {
        if (this.buffer.length < 4) return;
        payloadLength = this.buffer.readUInt16BE(2);
        offset = 4;
      } else if (payloadLength === 127) {
        if (this.buffer.length < 10) return;
        const bigLen = this.buffer.readBigUInt64BE(2);
        if (bigLen > BigInt(MAX_PAYLOAD_BYTES)) {
          this.close(1009, 'Payload too large');
          return;
        }
        payloadLength = Number(bigLen);
        offset = 10;
      }

      if (payloadLength > MAX_PAYLOAD_BYTES) {
        this.close(1009, 'Payload too large');
        return;
      }

      const maskLength = masked ? 4 : 0;
      const totalFrameLength = offset + maskLength + payloadLength;
      if (this.buffer.length < totalFrameLength) return;

      let maskKey = null;
      if (masked) {
        maskKey = this.buffer.subarray(offset, offset + 4);
        offset += 4;
      }

      const payload = Buffer.from(this.buffer.subarray(offset, offset + payloadLength));
      this.buffer = this.buffer.subarray(totalFrameLength);

      if (maskKey) {
        for (let i = 0; i < payload.length; i += 1) {
          payload[i] ^= maskKey[i & 3];
        }
      }

      this._handleFrame(fin, opcode, payload);
      if (!this.isOpen) return;
    }
  }

  _handleFrame(fin, opcode, payload) {
    if (opcode === OPCODE_PING) {
      if (this.isOpen && !this.socket.destroyed && this.socket.writable) {
        this.socket.write(encodeFrame(OPCODE_PONG, payload), () => {});
      }
      return;
    }

    if (opcode === OPCODE_PONG) {
      this.emit('pong', payload);
      return;
    }

    if (opcode === OPCODE_CLOSE) {
      let code = 1000;
      let reason = '';
      if (payload.length >= 2) {
        code = payload.readUInt16BE(0);
        reason = payload.subarray(2).toString('utf8');
      }
      if (!this.closeSent && !this.socket.destroyed && this.socket.writable) {
        this.closeSent = true;
        this.socket.write(encodeFrame(OPCODE_CLOSE, payload.subarray(0, 2)), () => {});
        this.socket.end();
      }
      this._finalizeClose(code, reason);
      return;
    }

    if (opcode === OPCODE_CONTINUATION) {
      if (this.fragmentOpcode === null) {
        this.close(1002, 'Unexpected continuation frame');
        return;
      }
      this.fragmentBytes += payload.length;
      if (this.fragmentBytes > MAX_PAYLOAD_BYTES) {
        this.fragmentOpcode = null;
        this.fragmentChunks = [];
        this.fragmentBytes = 0;
        this.close(1009, 'Payload too large');
        return;
      }
      this.fragmentChunks.push(payload);
      if (fin) {
        const combined = Buffer.concat(this.fragmentChunks);
        const messageOpcode = this.fragmentOpcode;
        this.fragmentOpcode = null;
        this.fragmentChunks = [];
        this.fragmentBytes = 0;
        if (messageOpcode === OPCODE_TEXT) {
          this.emit('message', combined.toString('utf8'));
        }
      }
      return;
    }

    if (opcode === OPCODE_TEXT || opcode === OPCODE_BINARY) {
      if (!fin) {
        this.fragmentOpcode = opcode;
        this.fragmentChunks = [payload];
        this.fragmentBytes = payload.length;
        return;
      }
      if (opcode === OPCODE_TEXT) {
        this.emit('message', payload.toString('utf8'));
      }
      return;
    }

    this.close(1003, 'Unsupported opcode');
  }
}

export function attachWebSocketServer(httpServer, { path = '/ws', onConnection }) {
  const connections = new Set();
  const sockets = new Set();

  const upgradeHandler = (req, socket, head) => {
    const requestUrl = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    if (requestUrl.pathname !== path) {
      socket.write('HTTP/1.1 404 Not Found\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }

    const upgrade = String(req.headers.upgrade || '').toLowerCase();
    const key = req.headers['sec-websocket-key'];
    const version = String(req.headers['sec-websocket-version'] || '');

    if (upgrade !== 'websocket' || !key || version !== '13') {
      socket.write('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
      socket.destroy();
      return;
    }

    const acceptKey = createHash('sha1').update(`${key}${WS_GUID}`).digest('base64');
    const responseHeaders = [
      'HTTP/1.1 101 Switching Protocols',
      'Upgrade: websocket',
      'Connection: Upgrade',
      `Sec-WebSocket-Accept: ${acceptKey}`,
      '\r\n',
    ].join('\r\n');

    socket.write(responseHeaders);
    socket.setNoDelay(true);

    const conn = new WebSocketConnection(socket);
    connections.add(conn);
    sockets.add(socket);
    socket.once('close', () => {
      sockets.delete(socket);
    });
    conn.on('close', () => {
      connections.delete(conn);
    });

    if (head && head.length > 0) {
      conn._handleData(head);
    }

    onConnection(conn, req);
  };

  httpServer.on('upgrade', upgradeHandler);

  return {
    connections,
    closeAll() {
      for (const conn of [...connections]) {
        conn.close(1001, 'Server shutting down');
      }
      for (const socket of [...sockets]) {
        if (!socket.destroyed) {
          socket.end();
        }
      }
      const destroyTimer = setTimeout(() => {
        for (const socket of [...sockets]) {
          if (!socket.destroyed) {
            socket.destroy();
          }
        }
      }, 50);
      destroyTimer.unref();
      httpServer.off('upgrade', upgradeHandler);
    },
  };
}
