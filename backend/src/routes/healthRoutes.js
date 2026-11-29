import { Router } from 'express';
import { CLINICAL_THRESHOLDS } from '../config/clinical.js';
import { env } from '../config/env.js';
import { checkDatabaseHealth, getDatabase } from '../db/connection.js';

export function createHealthRouter({ getRealtimeClientCount }) {
  const router = Router();

  router.get('/', (_req, res) => {
    const dbHealth = checkDatabaseHealth();
    const db = getDatabase();
    const migrations = db
      .prepare('SELECT filename, applied_at FROM schema_migrations ORDER BY id ASC')
      .all();

    res.status(dbHealth.connected ? 200 : 503).json({
      ok: dbHealth.connected,
      service: 'sentinel-ward-backend',
      environment: env.nodeEnv,
      uptimeSeconds: Math.floor(process.uptime()),
      timestamp: new Date().toISOString(),
      database: {
        connected: dbHealth.connected,
        foreignKeysEnabled: dbHealth.foreignKeysEnabled,
        appliedMigrationsCount: migrations.length,
        latestMigration: migrations.at(-1)?.filename || null,
      },
      realtime: {
        websocketPath: '/ws',
        connectedClients: getRealtimeClientCount(),
      },
      clinicalThresholds: CLINICAL_THRESHOLDS,
    });
  });

  return router;
}
