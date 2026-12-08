import crypto from 'node:crypto';
import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import { env } from '../config/env.js';
import { getDatabase } from '../db/connection.js';
import { AppError } from '../middleware/errorHandler.js';
import { recordActivity } from './activityService.js';

const BCRYPT_ROUNDS = 10;
// Precomputed random hash used when an account is missing so unknown, inactive,
// and bad-password logins execute comparable bcrypt work without timing leaks.
const DUMMY_BCRYPT_HASH = bcrypt.hashSync(crypto.randomBytes(32).toString('hex'), BCRYPT_ROUNDS);

function getJwtSecret() {
  const secret = env.auth.jwtSecret || process.env.JWT_SECRET?.trim() || '';
  if (!secret) {
    throw new AppError('JWT_SECRET is not configured on the server', {
      statusCode: 500,
      code: 'AUTH_CONFIG_ERROR',
    });
  }
  return secret;
}

function toSafeUser(row) {
  if (!row) return null;
  return {
    id: row.id,
    username: row.username,
    fullName: row.full_name,
    email: row.email,
    role: row.role,
    ward: row.ward,
    isActive: row.is_active === 1,
    lastLoginAt: row.last_login_at,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

export async function createUser({ username, fullName, email = null, password, role = 'nurse', ward = null }, actor = null) {
  const db = getDatabase();
  const normalizedUsername = username.trim();
  const normalizedEmail = email ? email.trim().toLowerCase() : null;

  const existing = db
    .prepare('SELECT id FROM users WHERE username = ? OR (? IS NOT NULL AND email = ?)')
    .get(normalizedUsername, normalizedEmail, normalizedEmail);

  if (existing) {
    throw new AppError('A user with that username or email already exists', {
      statusCode: 409,
      code: 'USER_ALREADY_EXISTS',
    });
  }

  const passwordHash = await bcrypt.hash(password, BCRYPT_ROUNDS);

  const info = db
    .prepare(
      `INSERT INTO users (username, full_name, email, password_hash, role, ward, is_active)
       VALUES (?, ?, ?, ?, ?, ?, 1)`
    )
    .run(normalizedUsername, fullName.trim(), normalizedEmail, passwordHash, role, role === 'nurse' ? ward?.trim() || null : null);

  const created = db
    .prepare(
      `SELECT id, username, full_name, email, role, ward, is_active, last_login_at, created_at, updated_at
       FROM users WHERE id = ?`
    )
    .get(info.lastInsertRowid);

  recordActivity({
    userId: actor?.userId ?? null,
    action: 'user_created',
    entityType: 'user',
    metadata: {
      createdUserId: created.id,
      username: created.username,
      role: created.role,
    },
    ipAddress: actor?.ipAddress ?? null,
  });

  return toSafeUser(created);
}

export function listUsers({ role = null, isActive = null, limit = 50, offset = 0 } = {}) {
  const db = getDatabase();
  const conditions = [];
  const params = [];

  if (role) {
    conditions.push('role = ?');
    params.push(role);
  }
  if (isActive !== null) {
    conditions.push('is_active = ?');
    params.push(isActive ? 1 : 0);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
  const rows = db
    .prepare(
      `SELECT id, username, full_name, email, role, ward, is_active, last_login_at, created_at, updated_at
       FROM users
       ${whereClause}
       ORDER BY id ASC
       LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);

  return rows.map(toSafeUser);
}

export function setUserActiveStatus(userId, isActive, actor = null) {
  const db = getDatabase();
  const target = db
    .prepare('SELECT id, username, role, is_active FROM users WHERE id = ?')
    .get(userId);

  if (!target) {
    throw new AppError('User not found', {
      statusCode: 404,
      code: 'USER_NOT_FOUND',
    });
  }

  const nextFlag = isActive ? 1 : 0;
  db.prepare(
    `UPDATE users
     SET is_active = ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
     WHERE id = ?`
  ).run(nextFlag, userId);

  const updated = db
    .prepare(
      `SELECT id, username, full_name, email, role, ward, is_active, last_login_at, created_at, updated_at
       FROM users WHERE id = ?`
    )
    .get(userId);

  recordActivity({
    userId: actor?.userId ?? null,
    action: isActive ? 'user_activated' : 'user_deactivated',
    entityType: 'user',
    metadata: { targetUserId: userId, username: target.username, isActive },
    ipAddress: actor?.ipAddress ?? null,
  });

  return toSafeUser(updated);
}

export async function authenticateUser({ username, password, ipAddress = null }) {
  const db = getDatabase();
  const normalizedUsername = username.trim();
  const row = db
    .prepare(
      `SELECT id, username, full_name, email, password_hash, role, is_active, last_login_at, created_at, updated_at
       FROM users
       WHERE username = ?`
    )
    .get(normalizedUsername);

  const hashToVerify = row ? row.password_hash : DUMMY_BCRYPT_HASH;
  const passwordValid = await bcrypt.compare(password, hashToVerify);

  if (!row || !passwordValid || row.is_active !== 1) {
    recordActivity({
      userId: row?.id ?? null,
      action: 'login_failed',
      entityType: 'user',
      metadata: {
        username: normalizedUsername.slice(0, 64),
        reason: !row
          ? 'unknown_user'
          : row.is_active !== 1
            ? 'inactive_user'
            : 'invalid_password',
      },
      ipAddress,
    });
    throw new AppError('Invalid username or password.', {
      statusCode: 401,
      code: 'INVALID_CREDENTIALS',
    });
  }

  const secret = getJwtSecret();
  const jti = crypto.randomUUID();
  const expiresIn = env.auth.jwtExpiresIn || '8h';

  const token = jwt.sign(
    {
      sub: String(row.id),
      username: row.username,
      role: row.role,
    },
    secret,
    {
      expiresIn,
      jwtid: jti,
    }
  );

  db.prepare(
    `UPDATE users
     SET last_login_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
         updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
     WHERE id = ?`
  ).run(row.id);

  const refreshed = db
    .prepare(
      `SELECT id, username, full_name, email, role, ward, is_active, last_login_at, created_at, updated_at
       FROM users WHERE id = ?`
    )
    .get(row.id);

  recordActivity({
    userId: row.id,
    action: 'login',
    entityType: 'user',
    metadata: { username: row.username, role: row.role },
    ipAddress,
  });

  return {
    token,
    tokenType: 'Bearer',
    expiresIn,
    user: toSafeUser(refreshed),
  };
}

export function verifyAccessToken(token) {
  const secret = getJwtSecret();
  let decoded;
  try {
    decoded = jwt.verify(token, secret);
  } catch (err) {
    throw new AppError(
      err.name === 'TokenExpiredError' ? 'Authentication token expired' : 'Invalid authentication token',
      {
        statusCode: 401,
        code: 'INVALID_TOKEN',
      }
    );
  }

  const userId = Number.parseInt(decoded.sub, 10);
  if (!Number.isInteger(userId) || userId <= 0 || !decoded.jti) {
    throw new AppError('Invalid authentication token payload', {
      statusCode: 401,
      code: 'INVALID_TOKEN',
    });
  }

  const db = getDatabase();
  const revoked = db
    .prepare('SELECT id FROM revoked_tokens WHERE jti = ?')
    .get(decoded.jti);

  if (revoked) {
    throw new AppError('Authentication token has been revoked', {
      statusCode: 401,
      code: 'TOKEN_REVOKED',
    });
  }

  const user = db
    .prepare(
      `SELECT id, username, full_name, email, role, ward, is_active, last_login_at, created_at, updated_at
       FROM users WHERE id = ?`
    )
    .get(userId);

  if (!user) {
    throw new AppError('Authenticated user no longer exists', {
      statusCode: 401,
      code: 'USER_NOT_FOUND',
    });
  }

  if (user.is_active !== 1) {
    throw new AppError('User account is inactive', {
      statusCode: 403,
      code: 'USER_INACTIVE',
    });
  }

  return {
    user: toSafeUser(user),
    tokenMeta: {
      jti: decoded.jti,
      exp: decoded.exp ? new Date(decoded.exp * 1000).toISOString() : new Date().toISOString(),
    },
  };
}

export function logoutUser({ jti, userId, expiresAt, ipAddress = null }) {
  const db = getDatabase();

  db.prepare(
    `DELETE FROM revoked_tokens WHERE expires_at < strftime('%Y-%m-%dT%H:%M:%fZ', 'now')`
  ).run();

  db.prepare(
    `INSERT OR IGNORE INTO revoked_tokens (jti, user_id, expires_at)
     VALUES (?, ?, ?)`
  ).run(jti, userId, expiresAt);

  recordActivity({
    userId,
    action: 'logout',
    entityType: 'user',
    ipAddress,
  });
}

export function setNurseWard(userId, ward, actor) {
  const user = getUserById(userId);
  if (user.role !== 'nurse') {
    throw new AppError('Only nurses can be assigned a ward', {
      statusCode: 400,
      code: 'INVALID_WARD_ASSIGNMENT',
    });
  }

  const db = getDatabase();
  const nextWard = ward?.trim() || null;
  db.transaction(() => {
    db.prepare(
      "UPDATE users SET ward = ?, updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now') WHERE id = ?"
    ).run(nextWard, userId);
    recordActivity({
      userId: actor.userId,
      action: 'nurse_ward_updated',
      entityType: 'user',
      metadata: { targetUserId: userId, previousWard: user.ward, ward: nextWard },
      ipAddress: actor.ipAddress,
    });
  })();
  return getUserById(userId);
}

export function getUserById(userId) {
  const db = getDatabase();
  const row = db
    .prepare(
      `SELECT id, username, full_name, email, role, ward, is_active, last_login_at, created_at, updated_at
       FROM users WHERE id = ?`
    )
    .get(userId);

  if (!row) {
    throw new AppError('User not found', {
      statusCode: 404,
      code: 'USER_NOT_FOUND',
    });
  }

  return toSafeUser(row);
}
