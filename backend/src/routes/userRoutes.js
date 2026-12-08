import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import {
  parsePagination,
  parsePositiveInt,
  validateRequest,
} from '../middleware/validate.js';
import { AppError } from '../middleware/errorHandler.js';
import { createUser, listUsers, setNurseWard, setUserActiveStatus } from '../services/authService.js';

export function createUserRouter({ getRealtime = () => null } = {}) {
  const router = Router();

  router.use(requireAuth, requireRole('admin'));

  router.get('/', (req, res) => {
    const { limit, offset } = parsePagination(req.query);
    const role = req.query.role ? String(req.query.role) : null;
    if (role && !['nurse', 'admin'].includes(role)) {
      throw new AppError('role must be one of: nurse, admin', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    let isActive = null;
    if (req.query.isActive !== undefined && req.query.isActive !== '') {
      if (req.query.isActive !== 'true' && req.query.isActive !== 'false') {
        throw new AppError('isActive must be true or false', {
          statusCode: 400,
          code: 'VALIDATION_ERROR',
        });
      }
      isActive = req.query.isActive === 'true';
    }

    const users = listUsers({ role, isActive, limit, offset });
    res.status(200).json({ ok: true, users, pagination: { limit, offset, count: users.length } });
  });

  router.post(
    '/',
    validateRequest('body', {
      username: { required: true, type: 'string', min: 3, max: 64 },
      fullName: { required: true, type: 'string', min: 2, max: 120 },
      email: { required: false, nullable: true, type: 'string', min: 3, max: 160 },
      password: { required: true, type: 'string', min: 8, max: 256 },
      role: { required: true, type: 'string', enum: ['nurse', 'admin'] },
      ward: { required: false, nullable: true, type: 'string', min: 1, max: 80 },
    }),
    async (req, res) => {
      const user = await createUser(req.body, {
        userId: req.user.id,
        ipAddress: req.ip,
      });

      res.status(201).json({ ok: true, user });
    }
  );

  router.patch(
    '/:id/ward',
    validateRequest('body', {
      ward: { required: false, nullable: true, type: 'string', min: 1, max: 80 },
    }),
    (req, res) => {
      if (!Object.hasOwn(req.body, 'ward')) {
        throw new AppError('ward is required', { statusCode: 400, code: 'VALIDATION_ERROR' });
      }
      const user = setNurseWard(parsePositiveInt(req.params.id, 'id'), req.body.ward, {
        userId: req.user.id,
        ipAddress: req.ip,
      });
      getRealtime()?.disconnectUserSessions(user.id, 'Ward assignment changed');
      res.status(200).json({ ok: true, user });
    }
  );

  router.patch(
    '/:id/status',
    validateRequest('body', {
      isActive: { required: true, type: 'boolean' },
    }),
    (req, res) => {
      const targetUserId = parsePositiveInt(req.params.id, 'id');
      if (targetUserId === req.user.id && req.body.isActive === false) {
        throw new AppError('Administrators cannot deactivate their own active session account', {
          statusCode: 400,
          code: 'SELF_DEACTIVATION_FORBIDDEN',
        });
      }

      const user = setUserActiveStatus(targetUserId, req.body.isActive, {
        userId: req.user.id,
        ipAddress: req.ip,
      });
      if (req.body.isActive === false) {
        getRealtime()?.disconnectUserSessions(targetUserId, 'User account deactivated');
      }

      res.status(200).json({ ok: true, user });
    }
  );

  return router;
}
