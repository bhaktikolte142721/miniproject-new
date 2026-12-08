import { AppError } from './errorHandler.js';

const MAX_TRACKED_KEYS = 10_000;

export function parsePositiveIntEnv(rawValue, fallback) {
  if (rawValue === undefined || rawValue === '') return fallback;
  const parsed = Number.parseInt(String(rawValue), 10);
  return Number.isInteger(parsed) && parsed > 0 ? parsed : fallback;
}

/**
 * Reusable in-memory fixed-window rate limiter keyed by one or more extracted keys.
 * Suitable for single-instance deployment (one Railway replica / local Node process).
 */
export function createRateLimiter({
  windowMs,
  limits,
  errorCode = 'TOO_MANY_REQUESTS',
  errorMessage = 'Too many requests. Please try again later.',
  nowProvider = () => Date.now(),
  onRateLimited = null,
}) {
  const buckets = new Map();

  function pruneExpired(now) {
    for (const [key, entry] of buckets.entries()) {
      if (entry.resetAt <= now) {
        buckets.delete(key);
      }
    }
    while (buckets.size >= MAX_TRACKED_KEYS) {
      const oldestKey = buckets.keys().next().value;
      if (oldestKey === undefined) break;
      buckets.delete(oldestKey);
    }
  }

  function consumeBucket(key, maxAttempts, now) {
    let entry = buckets.get(key);
    if (!entry || entry.resetAt <= now) {
      entry = { count: 0, resetAt: now + windowMs };
      buckets.set(key, entry);
    }
    entry.count += 1;
    const exceeded = entry.count > maxAttempts;
    const firstExceed = entry.count === maxAttempts + 1;
    const retryAfterSeconds = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
    return { exceeded, firstExceed, retryAfterSeconds };
  }

  return function rateLimitMiddleware(req, res, next) {
    const now = nowProvider();
    if (buckets.size > 512) {
      pruneExpired(now);
    }

    let maxRetryAfter = 0;
    let firstTrigger = false;

    for (const rule of limits) {
      const rawKey = rule.keyExtractor(req);
      if (!rawKey) continue;
      const result = consumeBucket(`${rule.prefix}:${rawKey}`, rule.maxAttempts, now);
      if (result.exceeded) {
        maxRetryAfter = Math.max(maxRetryAfter, result.retryAfterSeconds);
        if (result.firstExceed) {
          firstTrigger = true;
        }
      }
    }

    if (maxRetryAfter > 0) {
      res.set('Retry-After', String(maxRetryAfter));
      if (firstTrigger && typeof onRateLimited === 'function') {
        try {
          onRateLimited(req, maxRetryAfter);
        } catch {
          // Never fail a 429 response because audit logging encountered an error
        }
      }
      return next(
        new AppError(errorMessage, {
          statusCode: 429,
          code: errorCode,
        })
      );
    }

    return next();
  };
}
