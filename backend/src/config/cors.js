import { env } from './env.js';

/**
 * Build CORS options strictly from environment configuration.
 * Non-browser clients (Flutter mobile, hardware gateways, curl) omit the Origin header.
 * Browser requests require an explicitly configured origin in CORS_ORIGIN.
 */
export function buildCorsOptions() {
  const allowedOrigins = new Set(env.corsOrigins);

  return {
    origin(origin, callback) {
      if (!origin) {
        return callback(null, true);
      }
      if (allowedOrigins.has(origin)) {
        return callback(null, true);
      }
      const err = new Error(`CORS policy blocked origin: ${origin}`);
      err.statusCode = 403;
      err.code = 'CORS_ORIGIN_FORBIDDEN';
      return callback(err);
    },
    credentials: true,
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'Authorization', 'X-Device-Token'],
  };
}
