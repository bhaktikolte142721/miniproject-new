import path from 'node:path';
import cors from 'cors';
import express from 'express';
import { buildCorsOptions } from './config/cors.js';
import { env } from './config/env.js';
import { AppError, errorHandler, notFoundHandler } from './middleware/errorHandler.js';
import { createApiRouter } from './routes/index.js';

const READ_ONLY_METHODS = 'GET, HEAD, OPTIONS';
const WEB_CSP = [
  "default-src 'self'", "script-src 'self'", "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data:", "media-src 'self' blob:", "connect-src 'self'",
  "object-src 'none'", "base-uri 'none'", "form-action 'self'", "frame-ancestors 'none'",
].join('; ');

function securityHeaders(req, res, next) {
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Permissions-Policy', 'geolocation=(), microphone=(), camera=()');
  res.setHeader('X-XSS-Protection', '0');
  res.setHeader('Cross-Origin-Resource-Policy', 'cross-origin');
  res.setHeader('Content-Security-Policy', "default-src 'none'; frame-ancestors 'none'");

  if (
    env.nodeEnv === 'production' &&
    (req.secure || req.headers['x-forwarded-proto'] === 'https')
  ) {
    res.setHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
  }

  next();
}

function handleReadOnlyServiceEndpoint(req, res, next) {
  res.setHeader('Allow', READ_ONLY_METHODS);

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  if (req.method === 'GET' || req.method === 'HEAD') {
    return res.status(200).json({
      ok: true,
      service: 'sentinel-ward-backend',
    });
  }

  return next(
    new AppError(`Method ${req.method} is not allowed on ${req.originalUrl}`, {
      statusCode: 405,
      code: 'METHOD_NOT_ALLOWED',
    })
  );
}

export function createApp({
  getRealtime = () => null,
  getRealtimeClientCount = () => 0,
  webDirectory = null,
} = {}) {
  const app = express();
  const rootCors = cors(buildCorsOptions({ methods: ['GET', 'HEAD', 'OPTIONS'] }));
  const apiCors = cors(buildCorsOptions());
  const apiRouter = createApiRouter({ getRealtime, getRealtimeClientCount });

  app.disable('x-powered-by');
  if (env.trustProxy) {
    app.set('trust proxy', 1);
  }
  app.use(securityHeaders);

  // Restrict "/" strictly to GET/HEAD/OPTIONS; do not expose API CORS write methods here
  app.all('/', (req, res, next) => {
    if (webDirectory && ['GET', 'HEAD'].includes(req.method) &&
        req.accepts(['json', 'html']) === 'html') {
      res.set('Content-Security-Policy', WEB_CSP);
      return res.sendFile(path.join(webDirectory, 'index.html'));
    }
    return handleReadOnlyServiceEndpoint(req, res, next);
  });

  app.use('/api', (req, res, next) => {
    res.set('Cache-Control', 'no-store');
    if (req.path === '/') {
      res.setHeader('Allow', READ_ONLY_METHODS);
      return rootCors(req, res, (err) => {
        if (err) return next(err);
        return handleReadOnlyServiceEndpoint(req, res, next);
      });
    }
    return apiCors(req, res, next);
  });

  app.use('/api', express.json({ limit: '64kb' }), apiRouter);

  app.use('/api', notFoundHandler);

  if (webDirectory) {
    app.use(express.static(webDirectory, {
      index: false,
      redirect: false,
      dotfiles: 'deny',
      setHeaders(res, file) {
        if (file.endsWith('.html')) res.setHeader('Content-Security-Policy', WEB_CSP);
      },
    }));
    app.get(/^\/(?:login|app|patients(?:\/\d+)?|alerts|history|activity)\/?$/, (_req, res) => {
      res.set('Content-Security-Policy', WEB_CSP);
      res.sendFile(path.join(webDirectory, 'index.html'));
    });
  }

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
