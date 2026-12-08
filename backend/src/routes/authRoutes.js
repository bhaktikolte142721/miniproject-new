import { Router } from 'express';
import jwt from 'jsonwebtoken';
import { clearBrowserSession, isTrustedBrowserOrigin, setBrowserSession } from '../config/browserSession.js';
import { requireAuth } from '../middleware/auth.js';
import { createLoginRateLimiter } from '../middleware/loginRateLimiter.js';
import { createRateLimiter, parsePositiveIntEnv } from '../middleware/rateLimiter.js';
import { validateRequest } from '../middleware/validate.js';
import { recordActivity } from '../services/activityService.js';
import { authenticateUser, logoutUser } from '../services/authService.js';

export function createAuthRouter({ getRealtime = () => null } = {}) {
  const router = Router();
  const loginRateLimiter = createLoginRateLimiter({
    onRateLimited(req, retryAfterSeconds) {
      const username =
        typeof req.body?.username === 'string'
          ? req.body.username.trim().slice(0, 64)
          : null;
      recordActivity({
        userId: null,
        action: 'login_rate_limited',
        entityType: 'system',
        metadata: {
          username,
          retryAfterSeconds,
        },
        ipAddress: req.ip ?? null,
      });
    },
  });

  const logoutRateLimiter = createRateLimiter({
    windowMs: parsePositiveIntEnv(process.env.LOGOUT_RATE_LIMIT_WINDOW_MS, 60_000),
    errorCode: 'TOO_MANY_LOGOUT_REQUESTS',
    errorMessage: 'Too many logout requests. Please try again shortly.',
    limits: [
      {
        prefix: 'logout-ip',
        maxAttempts: parsePositiveIntEnv(process.env.LOGOUT_RATE_LIMIT_MAX, 30),
        keyExtractor: (req) => (req.ip || req.socket?.remoteAddress || 'unknown').trim(),
      },
    ],
  });

  router.post(
    '/login',
    loginRateLimiter,
    validateRequest('body', {
      username: { required: true, type: 'string', min: 1, max: 64 },
      password: { required: true, type: 'string', min: 1, max: 256 },
      rememberMe: { required: false, type: 'boolean' },
    }),
    async (req, res) => {
      const result = await authenticateUser({
        username: req.body.username,
        password: req.body.password,
        ipAddress: req.ip,
      });

      if (isTrustedBrowserOrigin(req)) {
        const { token, user } = result;
        const expires = req.body.rememberMe ? new Date(jwt.decode(token).exp * 1000) : undefined;
        setBrowserSession(res, token, expires);
        return res.status(200).json({ ok: true, user });
      }
      return res.status(200).json({ ok: true, ...result });
    }
  );

  router.get('/me', requireAuth, (req, res) => {
    res.status(200).json({
      ok: true,
      user: req.user,
    });
  });

  router.post('/logout', logoutRateLimiter, (req, res, next) => {
    if (isTrustedBrowserOrigin(req)) clearBrowserSession(res);
    next();
  }, requireAuth, (req, res) => {
    logoutUser({
      jti: req.tokenMeta.jti,
      userId: req.user.id,
      expiresAt: req.tokenMeta.exp,
      ipAddress: req.ip,
    });
    getRealtime()?.disconnectSessionByJti(req.tokenMeta.jti, 'Session logged out');

    res.status(200).json({
      ok: true,
      message: 'Logged out successfully',
    });
  });

  return router;
}
