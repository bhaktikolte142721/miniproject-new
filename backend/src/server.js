import http from 'node:http';
import path from 'node:path';
import { createApp } from './app.js';
import { env } from './config/env.js';
import { closeDatabase, getDatabase } from './db/connection.js';
import { runMigrations } from './db/migrate.js';
import { createRealtimeServer } from './services/realtime.js';
import { startTelemetryMonitor } from './services/telemetryMonitor.js';

function startServer() {
  const db = getDatabase();
  const migrationSummary = runMigrations(db);
  console.log(
    `[db] SQLite ready (applied now: ${migrationSummary.appliedNow.length}, total: ${migrationSummary.totalFiles})`
  );

  let realtimeServer = null;
  const app = createApp({
    webDirectory: process.env.WEB_DIRECTORY ? path.resolve(process.env.WEB_DIRECTORY) : null,
    getRealtime: () => realtimeServer,
    getRealtimeClientCount: () => (realtimeServer ? realtimeServer.getClientCount() : 0),
  });

  const httpServer = http.createServer(app);
  httpServer.requestTimeout = 15_000;
  httpServer.headersTimeout = 10_000;
  httpServer.keepAliveTimeout = 65_000;
  realtimeServer = createRealtimeServer(httpServer);

  const shouldRunMonitor =
    env.nodeEnv !== 'test' || process.env.ENABLE_TELEMETRY_MONITOR === 'true';
  const telemetryMonitor = shouldRunMonitor
    ? startTelemetryMonitor({ getRealtime: () => realtimeServer })
    : null;

  httpServer.listen(env.port, env.host, () => {
    console.log(
      `[server] SENTINEL-Ward backend listening on http://${env.host}:${env.port} (${env.nodeEnv})`
    );
  });

  const shutdown = async (signal) => {
    console.log(`[server] Received ${signal}, shutting down cleanly...`);
    telemetryMonitor?.stop();
    await realtimeServer.close();
    httpServer.close(() => {
      closeDatabase();
      process.exit(0);
    });
  };

  process.on('SIGINT', () => shutdown('SIGINT'));
  process.on('SIGTERM', () => shutdown('SIGTERM'));
}

startServer();
