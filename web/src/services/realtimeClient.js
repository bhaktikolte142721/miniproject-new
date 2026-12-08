export function buildWebSocketUrl() {
  const url = new URL('/ws', window.location.href);
  url.protocol = url.protocol === 'https:' ? 'wss:' : 'ws:';
  return url.href;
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
  if (subscribers.size === 0 || reconnectTimer) return;
  const delayMs = Math.min(10000, 1000 * Math.pow(2, attempt));
  attempt += 1;
  reconnectTimer = window.setTimeout(() => {
    reconnectTimer = null;
    ensureSocketConnected();
  }, delayMs);
}

function ensureSocketConnected() {
  if (subscribers.size === 0 || socket) return;
  notifyStatus(attempt === 0 ? 'connecting' : 'reconnecting');

  let ws;
  try {
    ws = new WebSocket(buildWebSocketUrl());
  } catch {
    notifyStatus('disconnected');
    scheduleReconnect();
    return;
  }

  socket = ws;

  ws.onopen = () => {
    if (socket !== ws) return;
    const reconnected = attempt > 0;
    attempt = 0;
    notifyStatus('connected');
    if (reconnected) {
      for (const sub of subscribers) {
        sub.onReconnect?.();
      }
    }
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
    if (socket !== ws) return;
    socket = null;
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
export function connectWardRealtime({ onEvent, onStatusChange, onReconnect } = {}) {
  const subscriber = { onEvent, onStatusChange, onReconnect };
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
