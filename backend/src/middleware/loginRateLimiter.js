import { AppError } from './errorHandler.js';

const DEFAULT_WINDOW_MS = 15 * 60 * 1000;
const DEFAULT_MAX_ACCOUNT_ATTEMPTS = 10;
const DEFAULT_MAX_IP_ATTEMPTS = 25;
const MAX_TRACKED_KEYS = 10_000;

function parsePositiveIntEnv(rawValue, fallback) {
  if (rawValue === undefined || rawValue === '') return fallback;
  const parsed = Number.parseInt(String(rawValue), 10);
  return Number.isInteger(parsed) && parsed > 0 ? parsed : fallback;
}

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

  const buckets = new Map();

  function pruneExpired(now) {
    for (const [key, entry] of buckets.entries()) {
      if (entry.resetAt <= now) {
        buckets.delete(key);
      }
    }
    if (buckets.size >= MAX_TRACKED_KEYS) {
      const oldestKey = buckets.keys().next().value;
      if (oldestKey !== undefined) {
        buckets.delete(oldestKey);
      }
    }
  }

  function consumeBucket(key, limit, now) {
    let entry = buckets.get(key);
    if (!entry || entry.resetAt <= now) {
      entry = { count: 0, resetAt: now + windowMs };
      buckets.set(key, entry);
    }
    entry.count += 1;
    const exceeded = entry.count > limit;
    const retryAfterSeconds = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
    return { exceeded, retryAfterSeconds };
  }

  return function loginRateLimiter(req, res, next) {
    const now = nowProvider();
    if (buckets.size > 512) {
      pruneExpired(now);
    }

    const clientIp = (req.ip || req.socket?.remoteAddress || 'unknown').trim();
    const rawUsername =
      typeof req.body?.username === 'string' ? req.body.username.trim().toLowerCase() : '';

    const ipResult = consumeBucket(`ip:${clientIp}`, maxIpAttempts, now);
    const accountResult = rawUsername
      ? consumeBucket(`acct:${rawUsername}`, maxAccountAttempts, now)
      : { exceeded: false, retryAfterSeconds: 0 };

    if (ipResult.exceeded || accountResult.exceeded) {
      const retryAfterSeconds = Math.max(
        ipResult.exceeded ? ipResult.retryAfterSeconds : 0,
        accountResult.exceeded ? accountResult.retryAfterSeconds : 0,
        1
      );
      res.set('Retry-After', String(retryAfterSeconds));
      return next(
        new AppError('Too many login attempts. Please try again later.', {
          statusCode: 429,
          code: 'TOO_MANY_LOGIN_ATTEMPTS',
        })
      );
    }

    return next();
  };
}
