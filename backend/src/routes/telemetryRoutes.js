import { Router } from 'express';
import { requireDeviceIngest } from '../middleware/auth.js';
import { createRateLimiter, parsePositiveIntEnv } from '../middleware/rateLimiter.js';
import { validateRequest } from '../middleware/validate.js';
import { ingestTelemetry } from '../services/telemetryService.js';

export function createTelemetryRouter({ getRealtime }) {
  const router = Router();
  const limits = {
    windowMs: parsePositiveIntEnv(process.env.TELEMETRY_RATE_LIMIT_WINDOW_MS, 60_000),
    errorCode: 'TOO_MANY_TELEMETRY_REQUESTS',
    errorMessage: 'Telemetry ingest rate limit exceeded. Please slow packet transmission.',
  };
  const limitByIp = createRateLimiter({
    ...limits,
    limits: [{
      prefix: 'ingest-ip',
      maxAttempts: parsePositiveIntEnv(process.env.TELEMETRY_IP_RATE_LIMIT_MAX, 240),
      keyExtractor: (req) => (req.ip || req.socket?.remoteAddress || 'unknown').trim(),
    }],
  });
  const limitByGateway = createRateLimiter({
    ...limits,
    limits: [{
      prefix: 'ingest-gw',
      maxAttempts: parsePositiveIntEnv(process.env.TELEMETRY_RATE_LIMIT_MAX, 120),
      keyExtractor: (req) => req.gatewayDevice.id,
    }],
  });

  router.post(
    '/ingest',
    limitByIp,
    requireDeviceIngest,
    limitByGateway,
    validateRequest('body', {
      gatewayUid: { required: false, type: 'string', min: 2, max: 80 },
      nodeUid: { required: true, type: 'string', min: 2, max: 80 },
      patientId: { required: false, nullable: true, type: 'integer', min: 1 },
      patientCode: { required: false, nullable: true, type: 'string', min: 1, max: 64 },
      heartRate: { required: false, nullable: true, type: 'number', min: 0, max: 300 },
      spo2: { required: false, nullable: true, type: 'number', min: 0, max: 100 },
      signalQuality: { required: false, nullable: true, type: 'integer', min: 0, max: 100 },
      telemetryStatus: {
        required: false,
        type: 'string',
        enum: ['valid', 'partial', 'missing', 'stale', 'sensor_error'],
      },
      recordedAt: { required: false, type: 'isoDate' },
    }),
    (req, res) => {
      const result = ingestTelemetry(
        req.body,
        req.gatewayDevice,
        { ipAddress: req.ip, enforceDeviceBinding: true },
        getRealtime()
      );

      res.status(201).json({
        ok: true,
        ...result,
      });
    }
  );

  return router;
}
