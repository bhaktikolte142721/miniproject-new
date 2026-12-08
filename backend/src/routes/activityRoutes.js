import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import { requireWardScope } from '../middleware/wardAccess.js';
import {
  parseDateRange,
  parseOptionalPositiveInt,
  parsePagination,
} from '../middleware/validate.js';
import { listActivity } from '../services/activityService.js';

export function createActivityRouter() {
  const router = Router();

  router.use(requireAuth, requireRole('nurse', 'admin'), requireWardScope);

  router.get('/', (req, res) => {
    const userId = parseOptionalPositiveInt(req.query.userId, 'userId');
    const patientId = parseOptionalPositiveInt(req.query.patientId, 'patientId');
    const alertId = parseOptionalPositiveInt(req.query.alertId, 'alertId');
    const { limit, offset } = parsePagination(req.query);
    const { from, to } = parseDateRange(req.query);

    const action = req.query.action ? String(req.query.action).trim() : null;
    const entityType = req.query.entityType ? String(req.query.entityType).trim() : null;

    if (entityType && !['user', 'patient', 'alert', 'device', 'system'].includes(entityType)) {
      throw new AppError('entityType must be one of: user, patient, alert, device, system', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const activity = listActivity({
      ward: req.wardScope,
      userId,
      patientId,
      alertId,
      action,
      entityType,
      from,
      to,
      limit,
      offset,
    });

    res.status(200).json({
      ok: true,
      activity,
      pagination: { limit, offset, count: activity.length },
    });
  });

  return router;
}
