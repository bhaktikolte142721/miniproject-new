import http from 'node:http';
import { createApp } from './app.js';
import { env } from './config/env.js';
import { closeDatabase, getDatabase } from './db/connection.js';
import { runMigrations } from './db/migrate.js';
import { createRealtimeServer } from './services/realtime.js';

function startServer() {
  const db = getDatabase();
  const migrationSummary = runMigrations(db);
  console.log(
    `[db] SQLite ready (applied now: ${migrationSummary.appliedNow.length}, total: ${migrationSummary.totalFiles})`
  );

  let realtimeServer = null;
  const app = createApp({
    getRealtime: () => realtimeServer,
    getRealtimeClientCount: () => (realtimeServer ? realtimeServer.getClientCount() : 0),
  });

  const httpServer = http.createServer(app);
  realtimeServer = createRealtimeServer(httpServer);

  httpServer.listen(env.port, env.host, () => {
    console.log(
      `[server] SENTINEL-Ward backend listening on http://${env.host}:${env.port} (${env.nodeEnv})`
    );
  });

  const shutdown = async (signal) => {
    console.log(`[server] Received ${signal}, shutting down cleanly...`);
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
