import { createRateLimiter, parsePositiveIntEnv } from './rateLimiter.js';

const DEFAULT_WINDOW_MS = 15 * 60 * 1000;
const DEFAULT_MAX_ACCOUNT_ATTEMPTS = 10;
const DEFAULT_MAX_IP_ATTEMPTS = 25;

/**
 * In-memory per-process login rate limiter keyed by both client IP and
 * normalized username.
 *
 * NOTE: Suitable for the current single-instance deployment (one Railway replica
 * / local Node server). A distributed multi-instance deployment should back this
 * limiter with a shared store such as Redis.
 */
export function createLoginRateLimiter(options = {}) {
  const windowMs =
    options.windowMs ??
    parsePositiveIntEnv(process.env.LOGIN_RATE_LIMIT_WINDOW_MS, DEFAULT_WINDOW_MS);
  const maxAccountAttempts =
    options.maxAccountAttempts ??
    parsePositiveIntEnv(
      process.env.LOGIN_RATE_LIMIT_MAX_ATTEMPTS,
      DEFAULT_MAX_ACCOUNT_ATTEMPTS
    );
  const maxIpAttempts =
    options.maxIpAttempts ??
    parsePositiveIntEnv(
      process.env.LOGIN_RATE_LIMIT_IP_MAX_ATTEMPTS,
      DEFAULT_MAX_IP_ATTEMPTS
    );
  const nowProvider = options.nowProvider ?? (() => Date.now());

  return createRateLimiter({
    windowMs,
    nowProvider,
    errorCode: 'TOO_MANY_LOGIN_ATTEMPTS',
    errorMessage: 'Too many login attempts. Please try again later.',
    onRateLimited: options.onRateLimited ?? null,
    limits: [
      {
        prefix: 'ip',
        maxAttempts: maxIpAttempts,
        keyExtractor: (req) => (req.ip || req.socket?.remoteAddress || 'unknown').trim(),
      },
      {
        prefix: 'acct',
        maxAttempts: maxAccountAttempts,
        keyExtractor: (req) =>
          typeof req.body?.username === 'string'
            ? req.body.username.trim().toLowerCase().slice(0, 64)
            : '',
      },
    ],
  });
}
