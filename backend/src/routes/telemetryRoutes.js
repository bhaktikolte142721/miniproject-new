import { Router } from 'express';
import { requireDeviceIngest } from '../middleware/auth.js';
import { validateRequest } from '../middleware/validate.js';
import { ingestTelemetry } from '../services/telemetryService.js';

export function createTelemetryRouter({ getRealtime }) {
  const router = Router();

  router.post(
    '/ingest',
    requireDeviceIngest,
    validateRequest('body', {
      gatewayUid: { required: false, type: 'string', min: 2, max: 80 },
      nodeUid: { required: false, nullable: true, type: 'string', min: 2, max: 80 },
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
        { ipAddress: req.ip },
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
