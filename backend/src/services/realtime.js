import { WebSocketServer } from 'ws';
import { verifyAccessToken } from './authService.js';

export const REALTIME_EVENTS = Object.freeze({
  CONNECTION_ACK: 'connection_ack',
  VITALS_UPDATE: 'vitals_update',
  CRITICAL_ALARM: 'critical_alarm',
  ALARM_ACKNOWLEDGED: 'alarm_acknowledged',
  ALARM_RESOLVED: 'alarm_resolved',
  DEVICE_STATUS: 'device_status',
});

const WS_ALLOWED_ROLES = new Set(['nurse', 'admin']);
const WS_AUTH_PROTOCOL = 'sentinel-auth';
const WS_BEARER_PROTOCOL_PREFIX = 'sentinel-bearer.';

function extractWebSocketToken(req) {
  const authHeader = req.headers.authorization;
  if (typeof authHeader === 'string' && authHeader.startsWith('Bearer ')) {
    const token = authHeader.slice('Bearer '.length).trim();
    if (token) return token;
  }

  const rawProtocols = req.headers['sec-websocket-protocol'];
  if (typeof rawProtocols === 'string' && rawProtocols.trim() !== '') {
    const offered = rawProtocols
      .split(',')
      .map((entry) => entry.trim())
      .filter(Boolean);
    if (offered.includes(WS_AUTH_PROTOCOL)) {
      const bearerEntry = offered.find((entry) => entry.startsWith(WS_BEARER_PROTOCOL_PREFIX));
      if (bearerEntry) {
        const token = bearerEntry.slice(WS_BEARER_PROTOCOL_PREFIX.length).trim();
        if (token) return token;
      }
    }
  }

  return null;
}

function rejectUpgrade(socket, statusCode, reasonText) {
  if (socket.writable) {
    socket.write(
      `HTTP/1.1 ${statusCode} ${reasonText}\r\n` +
        'Connection: close\r\n' +
        'Content-Type: text/plain; charset=utf-8\r\n' +
        `Content-Length: ${Buffer.byteLength(reasonText)}\r\n` +
        '\r\n' +
        reasonText
    );
  }
  socket.destroy();
}

/**
 * Real-time WebSocket hub for live vitals and alert broadcasts.
 * Authenticates JWT credentials on HTTP upgrade at /ws before accepting sockets.
 */
export function createRealtimeServer(httpServer) {
  const wss = new WebSocketServer({
    noServer: true,
    handleProtocols(protocols) {
      return protocols.has(WS_AUTH_PROTOCOL) ? WS_AUTH_PROTOCOL : false;
    },
  });

  function handleUpgrade(req, socket, head) {
    let pathname = '/';
    try {
      pathname = new URL(req.url || '/', 'http://localhost').pathname;
    } catch {
      rejectUpgrade(socket, 400, 'Bad Request');
      return;
    }

    if (pathname !== '/ws') {
      rejectUpgrade(socket, 404, 'Not Found');
      return;
    }

    const token = extractWebSocketToken(req);
    if (!token) {
      rejectUpgrade(socket, 401, 'Unauthorized');
      return;
    }

    let verified;
    try {
      verified = verifyAccessToken(token);
    } catch (err) {
      if (err?.statusCode === 403) {
        rejectUpgrade(socket, 403, 'Forbidden');
      } else {
        rejectUpgrade(socket, 401, 'Unauthorized');
      }
      return;
    }

    if (!verified?.user || !WS_ALLOWED_ROLES.has(verified.user.role)) {
      rejectUpgrade(socket, 403, 'Forbidden');
      return;
    }

    wss.handleUpgrade(req, socket, head, (ws) => {
      ws.user = verified.user;
      ws.tokenMeta = verified.tokenMeta;
      wss.emit('connection', ws, req);
    });
  }

  httpServer.on('upgrade', handleUpgrade);

  wss.on('connection', (socket) => {
    socket.send(
      JSON.stringify({
        type: REALTIME_EVENTS.CONNECTION_ACK,
        timestamp: new Date().toISOString(),
      })
    );
  });

  function broadcast(eventType, payload) {
    const message = JSON.stringify({
      type: eventType,
      payload,
      timestamp: new Date().toISOString(),
    });

    for (const client of wss.clients) {
      if (client.readyState === 1) {
        client.send(message);
      }
    }
  }

  function getClientCount() {
    return wss.clients.size;
  }

  function close() {
    httpServer.off('upgrade', handleUpgrade);
    return new Promise((resolve) => {
      for (const client of wss.clients) {
        client.terminate();
      }
      wss.close(() => resolve());
    });
  }

  return { broadcast, getClientCount, close };
}
