import { env } from '../config/env.js';
import { getStoredToken } from './tokenStorage.js';

const WS_AUTH_PROTOCOL = 'sentinel-auth';
const WS_BEARER_PROTOCOL_PREFIX = 'sentinel-bearer.';

export function buildWebSocketUrl() {
  const wsBase = env.apiBaseUrl.replace(/^http(s?):\/\//i, 'ws$1://');
  return `${wsBase}/ws`;
}

let socket = null;
let reconnectTimer = null;
let currentStatus = 'disconnected';
let attempt = 0;
const subscribers = new Set();

function notifyStatus(nextStatus) {
  currentStatus = nextStatus;
  for (const sub of subscribers) {
    if (typeof sub.onStatusChange === 'function') {
      sub.onStatusChange(nextStatus);
    }
  }
}

function scheduleReconnect() {
  if (subscribers.size === 0 || reconnectTimer || !getStoredToken()) return;
  const delayMs = Math.min(10000, 1000 * Math.pow(2, attempt));
  attempt += 1;
  reconnectTimer = window.setTimeout(() => {
    reconnectTimer = null;
    ensureSocketConnected();
  }, delayMs);
}

function ensureSocketConnected() {
  if (subscribers.size === 0 || socket) return;
  const token = getStoredToken();
  if (!token) {
    notifyStatus('disconnected');
    return;
  }
  notifyStatus(attempt === 0 ? 'connecting' : 'reconnecting');

  let ws;
  try {
    ws = new WebSocket(buildWebSocketUrl(), [
      WS_AUTH_PROTOCOL,
      `${WS_BEARER_PROTOCOL_PREFIX}${token}`,
    ]);
  } catch {
    notifyStatus('disconnected');
    scheduleReconnect();
    return;
  }

  socket = ws;

  ws.onopen = () => {
    if (socket !== ws) return;
    attempt = 0;
    notifyStatus('connected');
  };

  ws.onmessage = (event) => {
    if (socket !== ws) return;
    try {
      const parsed = JSON.parse(event.data);
      for (const sub of subscribers) {
        if (typeof sub.onEvent === 'function') {
          sub.onEvent(parsed);
        }
      }
    } catch {
      // Ignore malformed non-JSON frames
    }
  };

  ws.onerror = () => {
    // onclose handles reconnect
  };

  ws.onclose = () => {
    if (socket === ws) {
      socket = null;
    }
    notifyStatus('disconnected');
    if (subscribers.size > 0) {
      scheduleReconnect();
    }
  };
}

function teardownSocketIfUnused() {
  if (subscribers.size > 0) return;
  attempt = 0;
  if (reconnectTimer) {
    window.clearTimeout(reconnectTimer);
    reconnectTimer = null;
  }
  if (socket) {
    const closing = socket;
    socket = null;
    closing.close();
  }
  currentStatus = 'disconnected';
}

/**
 * Subscribe to the single shared SENTINEL-Ward WebSocket connection.
 * Prevents duplicate /ws sockets across pages and components.
 */
export function connectWardRealtime({ onEvent, onStatusChange } = {}) {
  const subscriber = { onEvent, onStatusChange };
  subscribers.add(subscriber);

  if (typeof onStatusChange === 'function') {
    onStatusChange(currentStatus === 'disconnected' ? 'connecting' : currentStatus);
  }

  ensureSocketConnected();

  return () => {
    subscribers.delete(subscriber);
    teardownSocketIfUnused();
  };
}
