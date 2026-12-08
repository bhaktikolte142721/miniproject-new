import crypto from 'node:crypto';
import { getBrowserSession, isTrustedBrowserOrigin } from '../config/browserSession.js';
import { getDatabase } from '../db/connection.js';
import { verifyAccessToken } from '../services/authService.js';
import { AppError } from './errorHandler.js';

function timingSafeEqualStrings(a, b) {
  if (typeof a !== 'string' || typeof b !== 'string') return false;
  const bufA = Buffer.from(a, 'utf8');
  const bufB = Buffer.from(b, 'utf8');
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

export function hashIngestToken(token) {
  return crypto.createHash('sha256').update(token, 'utf8').digest('hex');
}

/**
 * Require a valid, non-revoked JWT for an active user.
 */
export function requireAuth(req, _res, next) {
  const authorization = req.headers.authorization;
  const cookieToken = authorization === undefined ? getBrowserSession(req) : null;
  const token = authorization?.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length).trim()
    : cookieToken;

  if (!token) {
    return next(new AppError('Authentication required', {
      statusCode: 401,
      code: 'AUTH_REQUIRED',
    }));
  }

  if (cookieToken && !['GET', 'HEAD', 'OPTIONS'].includes(req.method) &&
      !isTrustedBrowserOrigin(req)) {
    return next(new AppError('Trusted browser origin required', {
      statusCode: 403,
      code: 'BROWSER_ORIGIN_FORBIDDEN',
    }));
  }

  try {
    const { user, tokenMeta } = verifyAccessToken(token);
    req.user = user;
    req.tokenMeta = tokenMeta;
    return next();
  } catch (err) {
    return next(err);
  }
}

/**
 * Require authenticated user to hold one of the permitted roles.
 */
export function requireRole(...allowedRoles) {
  return (req, _res, next) => {
    if (!req.user) {
      return next(
        new AppError('Authentication required', {
          statusCode: 401,
          code: 'AUTH_REQUIRED',
        })
      );
    }

    if (!allowedRoles.includes(req.user.role)) {
      return next(
        new AppError('Insufficient role permissions', {
          statusCode: 403,
          code: 'FORBIDDEN_ROLE',
        })
      );
    }

    return next();
  };
}

/**
 * Authenticate hardware telemetry ingestion from a registered ESP32 gateway.
 * Verifies X-Device-Token against the gateway's own stored ingest key hash.
 */
export function requireDeviceIngest(req, _res, next) {
  const deviceToken = req.headers['x-device-token'];
  if (typeof deviceToken !== 'string' || deviceToken.trim() === '') {
    return next(
      new AppError('Device ingest token required', {
        statusCode: 401,
        code: 'DEVICE_AUTH_REQUIRED',
      })
    );
  }

  const gatewayUid =
    (typeof req.body?.gatewayUid === 'string' && req.body.gatewayUid.trim()) ||
    (typeof req.headers['x-device-uid'] === 'string' && req.headers['x-device-uid'].trim()) ||
    '';

  if (!gatewayUid) {
    return next(
      new AppError('gatewayUid is required for device authentication', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        details: [{ field: 'gatewayUid', message: 'gatewayUid is required' }],
      })
    );
  }

  const db = getDatabase();
  const gateway = db
    .prepare(
      `SELECT id, device_uid, device_name, device_type, status, ingest_key_hash
       FROM devices
       WHERE device_uid = ? AND device_type = 'esp32_gateway'`
    )
    .get(gatewayUid);

  if (!gateway) {
    return next(
      new AppError('Unknown or unauthorized gateway device', {
        statusCode: 401,
        code: 'DEVICE_UNAUTHORIZED',
      })
    );
  }

  if (gateway.status === 'decommissioned' || gateway.status === 'maintenance') {
    return next(
      new AppError(`Gateway device is ${gateway.status} and cannot ingest telemetry`, {
        statusCode: 403,
        code: 'DEVICE_DISABLED',
      })
    );
  }

  const incomingHash = hashIngestToken(deviceToken.trim());
  const matchesDeviceHash =
    typeof gateway.ingest_key_hash === 'string' &&
    gateway.ingest_key_hash.length > 0 &&
    timingSafeEqualStrings(incomingHash, gateway.ingest_key_hash);

  const duplicateKey = matchesDeviceHash && db.prepare(
    "SELECT id FROM devices WHERE device_type = 'esp32_gateway' AND ingest_key_hash = ? AND id != ?"
  ).get(incomingHash, gateway.id);
  if (!matchesDeviceHash || duplicateKey) {
    return next(
      new AppError('Invalid device ingest credentials', {
        statusCode: 401,
        code: 'DEVICE_UNAUTHORIZED',
      })
    );
  }

  req.gatewayDevice = {
    id: gateway.id,
    deviceUid: gateway.device_uid,
    deviceName: gateway.device_name,
    deviceType: gateway.device_type,
    status: gateway.status,
  };

  return next();
}
