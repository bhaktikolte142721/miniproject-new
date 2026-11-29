import { WebSocketServer } from 'ws';

export const REALTIME_EVENTS = Object.freeze({
  CONNECTION_ACK: 'connection_ack',
  VITALS_UPDATE: 'vitals_update',
  CRITICAL_ALARM: 'critical_alarm',
  ALARM_ACKNOWLEDGED: 'alarm_acknowledged',
  ALARM_RESOLVED: 'alarm_resolved',
  DEVICE_STATUS: 'device_status',
});

/**
 * Real-time WebSocket hub foundation for live vitals and alert broadcasts.
 * Attached to the shared HTTP server at /ws.
 */
export function createRealtimeServer(httpServer) {
  const wss = new WebSocketServer({ server: httpServer, path: '/ws' });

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
    return new Promise((resolve) => {
      wss.close(() => resolve());
    });
  }

  return { broadcast, getClientCount, close };
}
