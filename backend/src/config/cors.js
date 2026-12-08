import { isTrustedBrowserOrigin } from './browserSession.js';

export function buildCorsOptions({ methods = ['GET', 'POST', 'PATCH', 'OPTIONS'] } = {}) {
  return (req, callback) => {
    const origin = req.headers.origin;
    if (origin && !isTrustedBrowserOrigin(req)) {
      const error = new Error('CORS policy blocked the request origin');
      error.statusCode = 403;
      error.code = 'CORS_ORIGIN_FORBIDDEN';
      return callback(error);
    }
    return callback(null, {
      origin: origin || false,
      credentials: true,
      methods,
      allowedHeaders: ['Content-Type', 'Authorization', 'X-Device-Token'],
    });
  };
}
