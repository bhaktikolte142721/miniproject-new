import { Router } from 'express';
import { requireAuth } from '../middleware/auth.js';
import { createLoginRateLimiter } from '../middleware/loginRateLimiter.js';
import { validateRequest } from '../middleware/validate.js';
import { authenticateUser, logoutUser } from '../services/authService.js';

export function createAuthRouter() {
  const router = Router();
  const loginRateLimiter = createLoginRateLimiter();

  router.post(
    '/login',
    loginRateLimiter,
    validateRequest('body', {
      username: { required: true, type: 'string', min: 1, max: 64 },
      password: { required: true, type: 'string', min: 1, max: 256 },
    }),
    async (req, res) => {
      const result = await authenticateUser({
        username: req.body.username,
        password: req.body.password,
        ipAddress: req.ip,
      });

      res.status(200).json({
        ok: true,
        ...result,
      });
    }
  );

  router.get('/me', requireAuth, (req, res) => {
    res.status(200).json({
      ok: true,
      user: req.user,
    });
  });

  router.post('/logout', requireAuth, (req, res) => {
    logoutUser({
      jti: req.tokenMeta.jti,
      userId: req.user.id,
      expiresAt: req.tokenMeta.exp,
      ipAddress: req.ip,
    });

    res.status(200).json({
      ok: true,
      message: 'Logged out successfully',
    });
  });

  return router;
}
