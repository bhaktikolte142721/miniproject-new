import { Router } from 'express';
import { createActivityRouter } from './activityRoutes.js';
import { createAlertRouter } from './alertRoutes.js';
import { createAuthRouter } from './authRoutes.js';
import { createDeviceRouter } from './deviceRoutes.js';
import { createHealthRouter } from './healthRoutes.js';
import { createPatientRouter } from './patientRoutes.js';
import { createTelemetryRouter } from './telemetryRoutes.js';
import { createUserRouter } from './userRoutes.js';
import { createVitalsRouter } from './vitalsRoutes.js';

export function createApiRouter({ getRealtime, getRealtimeClientCount }) {
  const router = Router();

  router.use('/health', createHealthRouter({ getRealtimeClientCount }));
  router.use('/auth', createAuthRouter());
  router.use('/users', createUserRouter());
  router.use('/patients', createPatientRouter());
  router.use('/vitals', createVitalsRouter());
  router.use('/alerts', createAlertRouter({ getRealtime }));
  router.use('/activity', createActivityRouter());
  router.use('/devices', createDeviceRouter({ getRealtime }));
  router.use('/telemetry', createTelemetryRouter({ getRealtime }));

  return router;
}
