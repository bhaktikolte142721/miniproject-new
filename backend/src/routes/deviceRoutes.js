import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import { requireWardScope } from '../middleware/wardAccess.js';
import {
  parsePagination,
  parsePositiveInt,
  validateRequest,
} from '../middleware/validate.js';
import {
  getDeviceById,
  listDevices,
  registerDevice,
  updateDevice,
} from '../services/deviceService.js';

export function createDeviceRouter({ getRealtime }) {
  const router = Router();

  router.use(requireAuth, requireRole('nurse', 'admin'), requireWardScope);

  router.get('/', (req, res) => {
    const { limit, offset } = parsePagination(req.query);
    const deviceType = req.query.deviceType ? String(req.query.deviceType).trim() : null;
    if (deviceType && !['esp32_gateway', 'pro_mini_node'].includes(deviceType)) {
      throw new AppError('deviceType must be one of: esp32_gateway, pro_mini_node', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const status = req.query.status ? String(req.query.status).trim() : null;
    if (
      status &&
      !['online', 'offline', 'stale', 'maintenance', 'decommissioned'].includes(status)
    ) {
      throw new AppError(
        'status must be one of: online, offline, stale, maintenance, decommissioned',
        { statusCode: 400, code: 'VALIDATION_ERROR' }
      );
    }

    const devices = listDevices({ deviceType, status, ward: req.wardScope, limit, offset });
    res.status(200).json({ ok: true, devices, pagination: { limit, offset, count: devices.length } });
  });

  router.get('/:id', (req, res) => {
    const deviceId = parsePositiveInt(req.params.id, 'id');
    const device = getDeviceById(deviceId, { ward: req.wardScope });
    res.status(200).json({ ok: true, device });
  });

  router.post(
    '/',
    requireRole('admin'),
    validateRequest('body', {
      deviceUid: { required: true, type: 'string', min: 2, max: 80 },
      deviceName: { required: true, type: 'string', min: 2, max: 120 },
      deviceType: { required: true, type: 'string', enum: ['esp32_gateway', 'pro_mini_node'] },
      parentGatewayId: { required: false, nullable: true, type: 'integer', min: 1 },
      firmwareVersion: { required: false, nullable: true, type: 'string', max: 40 },
      ingestKey: { required: false, nullable: true, type: 'string', min: 16, max: 256 },
    }),
    (req, res) => {
      const device = registerDevice(req.body, {
        userId: req.user.id,
        ipAddress: req.ip,
      });
      res.status(201).json({ ok: true, device });
    }
  );

  router.patch(
    '/:id',
    requireRole('admin'),
    validateRequest('body', {
      deviceName: { required: false, type: 'string', min: 2, max: 120 },
      parentGatewayId: { required: false, nullable: true, type: 'integer', min: 1 },
      status: {
        required: false,
        type: 'string',
        enum: ['online', 'offline', 'stale', 'maintenance', 'decommissioned'],
      },
      firmwareVersion: { required: false, nullable: true, type: 'string', max: 40 },
      ingestKey: { required: false, nullable: true, type: 'string', min: 16, max: 256 },
    }),
    (req, res) => {
      const deviceId = parsePositiveInt(req.params.id, 'id');
      const device = updateDevice(
        deviceId,
        req.body,
        { userId: req.user.id, ipAddress: req.ip },
        getRealtime()
      );
      res.status(200).json({ ok: true, device });
    }
  );

  return router;
}
