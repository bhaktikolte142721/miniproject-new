import { Router } from 'express';
import { CLINICAL_THRESHOLDS } from '../config/clinical.js';
import { env } from '../config/env.js';
import { checkDatabaseHealth, getDatabase } from '../db/connection.js';
import { requireAuth, requireRole } from '../middleware/auth.js';

export function createHealthRouter({ getRealtimeClientCount }) {
  const router = Router();

  // Minimal unauthenticated health check for uptime/load-balancer probes
  router.get('/', (_req, res) => {
    const dbHealth = checkDatabaseHealth();
    const ok = Boolean(dbHealth.connected);

    res.status(ok ? 200 : 503).json({
      ok,
      status: ok ? 'healthy' : 'degraded',
      service: 'sentinel-ward-backend',
      database: {
        connected: ok,
      },
    });
  });

  // Authenticated clinical thresholds for logged-in nurses & admins (keeps /api/health minimal)
  router.get('/thresholds', requireAuth, (_req, res) => {
    res.status(200).json({
      ok: true,
      clinicalThresholds: CLINICAL_THRESHOLDS,
    });
  });

  // Detailed operational diagnostics strictly for authenticated admins
  router.get('/details', requireAuth, requireRole('admin'), (_req, res) => {
    const dbHealth = checkDatabaseHealth();
    const db = getDatabase();
    const migrations = db
      .prepare('SELECT filename, applied_at FROM schema_migrations ORDER BY id ASC')
      .all();

    res.status(dbHealth.connected ? 200 : 503).json({
      ok: dbHealth.connected,
      status: dbHealth.connected ? 'healthy' : 'degraded',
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
