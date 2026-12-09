import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { requireWardScope } from '../middleware/wardAccess.js';
import { validateRequest } from '../middleware/validate.js';
import { createRateLimiter } from '../middleware/rateLimiter.js';
import { registerPushToken } from '../services/pushAlerts.js';

export function createPushRouter() {
  const router = Router();
  const registrationLimit = createRateLimiter({
    windowMs: 60_000,
    limits: [{ prefix: 'push-registration', maxAttempts: 20, keyExtractor: (req) => String(req.user.id) }],
    errorCode: 'TOO_MANY_PUSH_REGISTRATIONS',
    errorMessage: 'Retry push registration later.',
  });
  router.post('/registration', requireAuth, requireRole('admin', 'nurse'), requireWardScope,
    registrationLimit, validateRequest('body', { token: { required: true, type: 'string', min: 20, max: 4096 } }),
    (req, res) => {
      if (!process.env.FIREBASE_SERVICE_ACCOUNT_JSON) {
        return res.status(503).json({ ok: false, error: { code: 'PUSH_UNAVAILABLE', message: 'Push is unavailable.' } });
      }
      registerPushToken(req.body.token, req.user.id, req.tokenMeta);
      res.status(200).json({ ok: true });
    },
  );
  return router;
}
