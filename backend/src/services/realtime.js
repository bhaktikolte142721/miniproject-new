import { WebSocketServer } from 'ws';
import { getBrowserSession, isTrustedBrowserOrigin } from '../config/browserSession.js';
import { env } from '../config/env.js';
import { getDatabase } from '../db/connection.js';
import { verifyAccessToken } from './authService.js';
import { sendCriticalPush } from './pushAlerts.js';

export const REALTIME_EVENTS = Object.freeze({
  CONNECTION_ACK: 'connection_ack',
  VITALS_UPDATE: 'vitals_update',
  CRITICAL_ALARM: 'critical_alarm',
  ALARM_ACKNOWLEDGED: 'alarm_acknowledged',
  ALARM_RESOLVED: 'alarm_resolved',
  DEVICE_STATUS: 'device_status',
});

const WS_ALLOWED_ROLES = new Set(['nurse', 'admin']);
const WS_HEARTBEAT_INTERVAL_MS = 25_000;
const WS_MAX_PAYLOAD_BYTES = 4096;

function getNativeToken(req) {
  const authHeader = req.headers.authorization;
  return authHeader?.startsWith('Bearer ') ? authHeader.slice('Bearer '.length).trim() : null;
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
export function createRealtimeServer(httpServer, options = {}) {
  const heartbeatIntervalMs = options.heartbeatIntervalMs ?? WS_HEARTBEAT_INTERVAL_MS;
  const wss = new WebSocketServer({
    noServer: true,
    maxPayload: WS_MAX_PAYLOAD_BYTES,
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

    const isBrowser = req.headers.origin !== undefined;
    if (isBrowser && !isTrustedBrowserOrigin(req)) {
      rejectUpgrade(socket, 403, 'Forbidden');
      return;
    }

    const token = isBrowser ? getBrowserSession(req) : getNativeToken(req);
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

    const wardScope = env.enforceWardScope && verified.user.role === 'nurse'
      ? verified.user.ward
      : null;
    if (env.enforceWardScope && verified.user.role === 'nurse' && !wardScope) {
      rejectUpgrade(socket, 403, 'Forbidden');
      return;
    }

    wss.handleUpgrade(req, socket, head, (ws) => {
      ws.wardScope = wardScope;
      ws.user = verified.user;
      ws.tokenMeta = verified.tokenMeta;
      ws.tokenExpMs = Date.parse(verified.tokenMeta?.exp || '');
      ws.isAlive = true;
      wss.emit('connection', ws, req);
    });
  }

  httpServer.on('upgrade', handleUpgrade);

  wss.on('connection', (socket) => {
    socket.on('pong', () => {
      socket.isAlive = true;
    });

    socket.on('error', () => {
      socket.terminate();
    });

    socket.send(
      JSON.stringify({
        type: REALTIME_EVENTS.CONNECTION_ACK,
        timestamp: new Date().toISOString(),
      })
    );
  });

  function isSocketSessionValid(client, nowMs = Date.now()) {
    if (Number.isFinite(client.tokenExpMs) && nowMs >= client.tokenExpMs) {
      return { valid: false, code: 4001, reason: 'Session expired' };
    }

    const jti = client.tokenMeta?.jti;
    const userId = client.user?.id;
    if (!jti || !userId) {
      return { valid: false, code: 4001, reason: 'Invalid session' };
    }

    const db = getDatabase();
    const revoked = db.prepare('SELECT id FROM revoked_tokens WHERE jti = ?').get(jti);
    if (revoked) {
      return { valid: false, code: 4001, reason: 'Session revoked' };
    }

    const userRow = db
      .prepare('SELECT role, is_active, ward FROM users WHERE id = ?')
      .get(userId);
    if (!userRow || userRow.is_active !== 1 || !WS_ALLOWED_ROLES.has(userRow.role)) {
      return { valid: false, code: 4003, reason: 'User access revoked' };
    }

    if (env.enforceWardScope && userRow.role === 'nurse' && userRow.ward !== client.wardScope) {
      return { valid: false, code: 4003, reason: 'Ward assignment changed' };
    }
    return { valid: true };
  }

  function sweepSessionsAndHeartbeats() {
    const nowMs = Date.now();
    for (const client of wss.clients) {
      if (client.readyState !== 1) continue;

      if (client.isAlive === false) {
        client.terminate();
        continue;
      }

      const check = isSocketSessionValid(client, nowMs);
      if (!check.valid) {
        client.close(check.code, check.reason);
        continue;
      }

      client.isAlive = false;
      try {
        client.ping();
      } catch {
        client.terminate();
      }
    }
  }

  const heartbeatTimer = setInterval(sweepSessionsAndHeartbeats, heartbeatIntervalMs);
  heartbeatTimer.unref();

  function disconnectSessionByJti(jti, reason = 'Session revoked') {
    if (!jti) return 0;
    let closedCount = 0;
    for (const client of wss.clients) {
      if (client.tokenMeta?.jti === jti && client.readyState <= 1) {
        client.close(4001, reason);
        closedCount += 1;
      }
    }
    return closedCount;
  }

  function disconnectUserSessions(userId, reason = 'User access revoked') {
    if (!userId) return 0;
    let closedCount = 0;
    for (const client of wss.clients) {
      if (client.user?.id === userId && client.readyState <= 1) {
        client.close(4003, reason);
        closedCount += 1;
      }
    }
    return closedCount;
  }

  function broadcast(eventType, payload) {
    if (eventType === REALTIME_EVENTS.CRITICAL_ALARM && payload.alert?.severity === 'critical') {
      sendCriticalPush(payload.alert).catch(() => {
        console.warn('[push] Unable to send critical notification.');
      });
    }
    const message = JSON.stringify({
      type: eventType,
      payload,
      timestamp: new Date().toISOString(),
    });

    let eventWard = payload.vital?.ward ?? payload.alert?.ward;
    if (env.enforceWardScope && payload.device) {
      eventWard = getDatabase().prepare(
        "SELECT ward FROM patients WHERE assigned_device_id = ? AND status = 'active'"
      ).get(payload.device.id)?.ward;
    }
    for (const client of wss.clients) {
      if (client.readyState === 1 && (client.wardScope === null || client.wardScope === eventWard)) {
        try {
          client.send(message);
        } catch {
          client.terminate();
        }
      }
    }
  }

  function getClientCount() {
    return wss.clients.size;
  }

  function close() {
    clearInterval(heartbeatTimer);
    httpServer.off('upgrade', handleUpgrade);
    return new Promise((resolve) => {
      for (const client of wss.clients) {
        client.terminate();
      }
      wss.close(() => resolve());
    });
  }

  return {
    broadcast,
    getClientCount,
    disconnectSessionByJti,
    disconnectUserSessions,
    sweepSessionsAndHeartbeats,
    close,
  };
}
