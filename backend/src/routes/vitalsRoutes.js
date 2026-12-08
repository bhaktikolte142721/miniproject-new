import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import { requireWardScope } from '../middleware/wardAccess.js';
import {
  parseDateRange,
  parseOptionalPositiveInt,
  parsePagination,
} from '../middleware/validate.js';
import { listVitals } from '../services/vitalsService.js';

export function createVitalsRouter() {
  const router = Router();

  router.use(requireAuth, requireRole('nurse', 'admin'), requireWardScope);

  router.get('/', (req, res) => {
    const patientId = parseOptionalPositiveInt(req.query.patientId, 'patientId');
    const deviceId = parseOptionalPositiveInt(req.query.deviceId, 'deviceId');
    const { limit, offset } = parsePagination(req.query);
    const { from, to } = parseDateRange(req.query);

    const clinicalStatus = req.query.clinicalStatus ? String(req.query.clinicalStatus).trim() : null;
    if (clinicalStatus && !['normal', 'abnormal', 'unknown'].includes(clinicalStatus)) {
      throw new AppError('clinicalStatus must be one of: normal, abnormal, unknown', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const telemetryStatus = req.query.telemetryStatus
      ? String(req.query.telemetryStatus).trim()
      : null;
    if (
      telemetryStatus &&
      !['valid', 'partial', 'missing', 'stale', 'sensor_error'].includes(telemetryStatus)
    ) {
      throw new AppError(
        'telemetryStatus must be one of: valid, partial, missing, stale, sensor_error',
        { statusCode: 400, code: 'VALIDATION_ERROR' }
      );
    }

    const vitals = listVitals({
      ward: req.wardScope,
      patientId,
      deviceId,
      clinicalStatus,
      telemetryStatus,
      from,
      to,
      limit,
      offset,
    });

    res.status(200).json({
      ok: true,
      vitals,
      pagination: { limit, offset, count: vitals.length },
    });
  });

  return router;
}
