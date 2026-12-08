import { env } from './env.js';

const production = env.nodeEnv === 'production';
const cookieName = production ? '__Host-sentinel_session' : 'sentinel_session';
const cookieOptions = { httpOnly: true, secure: production, sameSite: 'strict', path: '/' };

export function isTrustedBrowserOrigin(req) {
  const origin = req.headers.origin;
  if (!origin) return false;
  const https = req.socket.encrypted ||
    (env.trustProxy && req.headers['x-forwarded-proto'] === 'https');
  const requestOrigin = `${https ? 'https' : 'http'}://${req.headers.host}`;
  return origin === requestOrigin || env.corsOrigins.includes(origin) ||
    (env.nodeEnv === 'development' && [
      'http://localhost:5173', 'http://localhost:5174',
    ].includes(origin));
}

export function getBrowserSession(req) {
  for (const cookie of (req.headers.cookie ?? '').split(';')) {
    const [name, value] = cookie.trim().split('=', 2);
    if (name === cookieName && value) return value;
  }
  return null;
}

export function setBrowserSession(res, token, expires) {
  res.cookie(cookieName, token, { ...cookieOptions, ...(expires ? { expires } : {}) });
}

export function clearBrowserSession(res) {
  res.clearCookie(cookieName, cookieOptions);
}
