import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import { assertWardAccess, requireWardScope } from '../middleware/wardAccess.js';
import {
  parseDateRange,
  parseOptionalPositiveInt,
  parsePagination,
  parsePositiveInt,
  validateRequest,
} from '../middleware/validate.js';
import {
  acknowledgeAlert,
  getAlertById,
  listAlerts,
  resolveAlert,
} from '../services/alertService.js';

export function createAlertRouter({ getRealtime }) {
  const router = Router();

  router.use(requireAuth, requireRole('nurse', 'admin'), requireWardScope);

  router.get('/', (req, res) => {
    const patientId = parseOptionalPositiveInt(req.query.patientId, 'patientId');
    const { limit, offset } = parsePagination(req.query);
    const { from, to } = parseDateRange(req.query);

    const status = req.query.status ? String(req.query.status).trim() : null;
    if (status && !['active', 'acknowledged', 'resolved'].includes(status)) {
      throw new AppError('status must be one of: active, acknowledged, resolved', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const severity = req.query.severity ? String(req.query.severity).trim() : null;
    if (severity && !['warning', 'critical'].includes(severity)) {
      throw new AppError('severity must be one of: warning, critical', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const alertType = req.query.alertType ? String(req.query.alertType).trim() : null;
    if (
      alertType &&
      ![
        'heart_rate_low',
        'heart_rate_high',
        'spo2_low',
        'telemetry_stale',
        'telemetry_missing',
        'device_offline',
      ].includes(alertType)
    ) {
      throw new AppError('Invalid alertType filter', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const alerts = listAlerts({
      ward: req.wardScope,
      status,
      severity,
      patientId,
      alertType,
      from,
      to,
      limit,
      offset,
    });

    res.status(200).json({
      ok: true,
      alerts,
      pagination: { limit, offset, count: alerts.length },
    });
  });

  router.get('/:id', (req, res) => {
    const alertId = parsePositiveInt(req.params.id, 'id');
    const alert = getAlertById(alertId);
    assertWardAccess(req.wardScope, alert.ward, 'ALERT_NOT_FOUND');
    res.status(200).json({ ok: true, alert });
  });

  router.post(
    '/:id/acknowledge',
    validateRequest('body', {
      note: { required: false, nullable: true, type: 'string', max: 500 },
    }),
    (req, res) => {
      const alertId = parsePositiveInt(req.params.id, 'id');
      if (req.wardScope !== null) {
        assertWardAccess(req.wardScope, getAlertById(alertId).ward, 'ALERT_NOT_FOUND');
      }
      const alert = acknowledgeAlert(
        alertId,
        { note: req.body?.note ?? null },
        { userId: req.user.id, ipAddress: req.ip },
        getRealtime()
      );
      res.status(200).json({ ok: true, alert });
    }
  );

  router.post(
    '/:id/resolve',
    validateRequest('body', {
      note: { required: false, nullable: true, type: 'string', max: 500 },
    }),
    (req, res) => {
      const alertId = parsePositiveInt(req.params.id, 'id');
      if (req.wardScope !== null) {
        assertWardAccess(req.wardScope, getAlertById(alertId).ward, 'ALERT_NOT_FOUND');
      }
      const alert = resolveAlert(
        alertId,
        { note: req.body?.note ?? null },
        { userId: req.user.id, ipAddress: req.ip },
        getRealtime()
      );
      res.status(200).json({ ok: true, alert });
    }
  );

  return router;
}
