import { env } from './env.js';

const DEV_LOCAL_ORIGINS = ['http://localhost:5173', 'http://localhost:5174'];

/**
 * Build CORS options strictly from environment configuration.
 * Non-browser clients (Flutter mobile, hardware gateways, curl) omit the Origin header.
 * Browser requests require an explicitly configured origin in CORS_ORIGIN
 * (plus local Vite dev ports 5173/5174 strictly when NODE_ENV === 'development').
 */
export function buildCorsOptions() {
  const allowedOrigins = new Set(env.corsOrigins);
  if (env.nodeEnv === 'development') {
    for (const devOrigin of DEV_LOCAL_ORIGINS) {
      allowedOrigins.add(devOrigin);
    }
  }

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
