import { Router } from 'express';
import { env } from '../config/env.js';
import { createActivityRouter } from './activityRoutes.js';
import { createAlertRouter } from './alertRoutes.js';
import { createAuthRouter } from './authRoutes.js';
import { createDevSimulationRouter } from './devSimulationRoutes.js';
import { createDeviceRouter } from './deviceRoutes.js';
import { createHealthRouter } from './healthRoutes.js';
import { createPatientRouter } from './patientRoutes.js';
import { createPushRouter } from './pushRoutes.js';
import { createTelemetryRouter } from './telemetryRoutes.js';
import { createUserRouter } from './userRoutes.js';
import { createVitalsRouter } from './vitalsRoutes.js';

export function createApiRouter({ getRealtime, getRealtimeClientCount }) {
  const router = Router();

  router.use('/health', createHealthRouter({ getRealtimeClientCount }));
  router.use('/auth', createAuthRouter({ getRealtime }));
  router.use('/users', createUserRouter({ getRealtime }));
  router.use('/patients', createPatientRouter());
  router.use('/push', createPushRouter());
  router.use('/vitals', createVitalsRouter());
  router.use('/alerts', createAlertRouter({ getRealtime }));
  router.use('/activity', createActivityRouter());
  router.use('/devices', createDeviceRouter({ getRealtime }));
  router.use('/telemetry', createTelemetryRouter({ getRealtime }));

  // Development-only simulation endpoint; excluded completely in production
  if (env.nodeEnv !== 'production' && !env.enforceWardScope && process.env.ENABLE_DEV_SIMULATION !== 'false') {
    router.use('/dev/simulation', createDevSimulationRouter({ getRealtime }));
  }

  return router;
}
