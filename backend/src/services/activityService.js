import { getDatabase } from '../db/connection.js';

const SENSITIVE_KEY_PATTERN = /(password|secret|token|ingestkey|authorization|jwt)/i;

function sanitizeMetadata(value) {
  if (value === null || value === undefined) return null;
  if (Array.isArray(value)) {
    return value.map((item) => sanitizeMetadata(item));
  }
  if (typeof value === 'object') {
    const clean = {};
    for (const [k, v] of Object.entries(value)) {
      if (SENSITIVE_KEY_PATTERN.test(k)) continue;
      clean[k] = sanitizeMetadata(v);
    }
    return clean;
  }
  return value;
}

/**
 * Record an auditable action in nurse_activity.
 */
export function recordActivity({
  userId = null,
  action,
  entityType = null,
  patientId = null,
  alertId = null,
  deviceId = null,
  metadata = null,
  ipAddress = null,
}) {
  const db = getDatabase();
  const cleanMeta = sanitizeMetadata(metadata);
  const metadataJson = cleanMeta ? JSON.stringify(cleanMeta) : null;

  const result = db
    .prepare(
      `INSERT INTO nurse_activity (
        user_id, action, entity_type, patient_id, alert_id, device_id, metadata_json, ip_address
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)`
    )
    .run(userId, action, entityType, patientId, alertId, deviceId, metadataJson, ipAddress);

  return result.lastInsertRowid;
}

/**
 * Query persistent nurse_activity audit logs with optional filters.
 */
export function listActivity({
  userId = null,
  patientId = null,
  alertId = null,
  action = null,
  entityType = null,
  from = null,
  to = null,
  ward = null,
  limit = 50,
  offset = 0,
} = {}) {
  const db = getDatabase();
  const conditions = [];
  const params = [];
  if (ward !== null) {
    conditions.push('p.ward = ?');
    params.push(ward);
  }

  if (userId !== null) {
    conditions.push('na.user_id = ?');
    params.push(userId);
  }
  if (patientId !== null) {
    conditions.push('na.patient_id = ?');
    params.push(patientId);
  }
  if (alertId !== null) {
    conditions.push('na.alert_id = ?');
    params.push(alertId);
  }
  if (action) {
    conditions.push('na.action = ?');
    params.push(action);
  }
  if (entityType) {
    conditions.push('na.entity_type = ?');
    params.push(entityType);
  }
  if (from) {
    conditions.push('na.occurred_at >= ?');
    params.push(from);
  }
  if (to) {
    conditions.push('na.occurred_at <= ?');
    params.push(to);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  const rows = db
    .prepare(
      `SELECT
        na.id,
        na.user_id AS userId,
        u.username AS username,
        u.full_name AS userFullName,
        u.role AS userRole,
        na.action,
        na.entity_type AS entityType,
        na.patient_id AS patientId,
        p.patient_code AS patientCode,
        na.alert_id AS alertId,
        na.device_id AS deviceId,
        d.device_uid AS deviceUid,
        na.metadata_json AS metadataJson,
        na.ip_address AS ipAddress,
        na.occurred_at AS occurredAt
      FROM nurse_activity na
      LEFT JOIN users u ON u.id = na.user_id
      LEFT JOIN patients p ON p.id = na.patient_id
      LEFT JOIN devices d ON d.id = na.device_id
      ${whereClause}
      ORDER BY na.occurred_at DESC, na.id DESC
      LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);

  return rows.map((row) => ({
    ...row,
    metadata: row.metadataJson ? JSON.parse(row.metadataJson) : null,
    metadataJson: undefined,
  }));
}
