import { getDatabase } from '../db/connection.js';
import { hashIngestToken } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import { recordActivity } from './activityService.js';

const DEVICE_SAFE_SELECT = `
  SELECT
    d.id,
    d.device_uid AS deviceUid,
    d.device_name AS deviceName,
    d.device_type AS deviceType,
    d.parent_gateway_id AS parentGatewayId,
    gw.device_uid AS parentGatewayUid,
    d.status,
    d.firmware_version AS firmwareVersion,
    d.last_seen_at AS lastSeenAt,
    d.created_at AS createdAt,
    d.updated_at AS updatedAt,
    (d.ingest_key_hash IS NOT NULL AND length(d.ingest_key_hash) > 0) AS hasIngestKeyInt,
    p.id AS assignedPatientId,
    p.patient_code AS assignedPatientCode,
    p.full_name AS assignedPatientName
  FROM devices d
  LEFT JOIN devices gw ON gw.id = d.parent_gateway_id
  LEFT JOIN patients p ON p.assigned_device_id = d.id AND p.status = 'active'
`;

function createIngestKeyHash(db, ingestKey, deviceId = 0) {
  if (!ingestKey) return null;
  const hash = hashIngestToken(ingestKey.trim());
  const duplicate = db.prepare(
    "SELECT id FROM devices WHERE device_type = 'esp32_gateway' AND ingest_key_hash = ? AND id != ?"
  ).get(hash, deviceId);
  if (duplicate) {
    throw new AppError('Each gateway needs its own ingest key', {
      statusCode: 409,
      code: 'INGEST_KEY_ALREADY_ASSIGNED',
    });
  }
  return hash;
}

function mapDeviceRow(row) {
  if (!row) return null;
  return {
    id: row.id,
    deviceUid: row.deviceUid,
    deviceName: row.deviceName,
    deviceType: row.deviceType,
    parentGatewayId: row.parentGatewayId,
    parentGatewayUid: row.parentGatewayUid,
    status: row.status,
    firmwareVersion: row.firmwareVersion,
    hasIngestKey: row.hasIngestKeyInt === 1,
    lastSeenAt: row.lastSeenAt,
    assignedPatient: row.assignedPatientId
      ? {
          id: row.assignedPatientId,
          patientCode: row.assignedPatientCode,
          fullName: row.assignedPatientName,
        }
      : null,
    createdAt: row.createdAt,
    updatedAt: row.updatedAt,
  };
}

export function listDevices({ deviceType = null, status = null, ward = null, limit = 50, offset = 0 } = {}) {
  const db = getDatabase();
  const conditions = [];
  const params = [];
  if (ward !== null) {
    conditions.push('p.ward = ?');
    params.push(ward);
  }

  if (deviceType) {
    conditions.push('d.device_type = ?');
    params.push(deviceType);
  }
  if (status) {
    conditions.push('d.status = ?');
    params.push(status);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
  const rows = db
    .prepare(
      `${DEVICE_SAFE_SELECT}
       ${whereClause}
       ORDER BY d.id ASC
       LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);

  return rows.map(mapDeviceRow);
}

export function getDeviceById(deviceId, { ward = null } = {}) {
  const db = getDatabase();
  const row = db
    .prepare(`${DEVICE_SAFE_SELECT} WHERE d.id = ? AND (? IS NULL OR p.ward = ?)`)
    .get(deviceId, ward, ward);

  if (!row) {
    throw new AppError('Device not found', {
      statusCode: 404,
      code: 'DEVICE_NOT_FOUND',
    });
  }

  return mapDeviceRow(row);
}

export function registerDevice(
  { deviceUid, deviceName, deviceType, parentGatewayId = null, firmwareVersion = null, ingestKey = null },
  actor = null
) {
  const db = getDatabase();
  const cleanUid = deviceUid.trim();

  const existing = db
    .prepare('SELECT id FROM devices WHERE device_uid = ?')
    .get(cleanUid);

  if (existing) {
    throw new AppError('A device with that deviceUid already exists', {
      statusCode: 409,
      code: 'DEVICE_ALREADY_EXISTS',
    });
  }

  if (parentGatewayId !== null) {
    const gateway = db
      .prepare("SELECT id FROM devices WHERE id = ? AND device_type = 'esp32_gateway'")
      .get(parentGatewayId);

    if (!gateway) {
      throw new AppError('parentGatewayId must reference an existing esp32_gateway device', {
        statusCode: 400,
        code: 'INVALID_PARENT_GATEWAY',
      });
    }
  }

  const ingestKeyHash = createIngestKeyHash(db, ingestKey);

  const info = db
    .prepare(
      `INSERT INTO devices (
        device_uid, device_name, device_type, parent_gateway_id, status, ingest_key_hash, firmware_version
      ) VALUES (?, ?, ?, ?, 'offline', ?, ?)`
    )
    .run(
      cleanUid,
      deviceName.trim(),
      deviceType,
      parentGatewayId,
      ingestKeyHash,
      firmwareVersion ? firmwareVersion.trim() : null
    );

  const created = getDeviceById(info.lastInsertRowid);

  recordActivity({
    userId: actor?.userId ?? null,
    action: 'device_registered',
    entityType: 'device',
    deviceId: created.id,
    metadata: {
      deviceUid: created.deviceUid,
      deviceType: created.deviceType,
      parentGatewayId: created.parentGatewayId,
    },
    ipAddress: actor?.ipAddress ?? null,
  });

  return created;
}

export function updateDevice(deviceId, updates, actor = null, realtime = null) {
  const db = getDatabase();
  const existing = db
    .prepare('SELECT id, device_name, device_type, parent_gateway_id, status, firmware_version FROM devices WHERE id = ?')
    .get(deviceId);

  if (!existing) {
    throw new AppError('Device not found', {
      statusCode: 404,
      code: 'DEVICE_NOT_FOUND',
    });
  }

  const nextGatewayId =
    updates.parentGatewayId !== undefined ? updates.parentGatewayId : existing.parent_gateway_id;
  if (nextGatewayId !== null) {
    if (nextGatewayId === deviceId) {
      throw new AppError('Device cannot reference itself as parent gateway', {
        statusCode: 400,
        code: 'INVALID_PARENT_GATEWAY',
      });
    }
    const gateway = db
      .prepare("SELECT id FROM devices WHERE id = ? AND device_type = 'esp32_gateway'")
      .get(nextGatewayId);
    if (!gateway) {
      throw new AppError('parentGatewayId must reference an existing esp32_gateway device', {
        statusCode: 400,
        code: 'INVALID_PARENT_GATEWAY',
      });
    }
  }

  const nextName = updates.deviceName !== undefined ? updates.deviceName.trim() : existing.device_name;
  const nextStatus = updates.status !== undefined ? updates.status : existing.status;
  const nextFirmware =
    updates.firmwareVersion !== undefined
      ? updates.firmwareVersion === null
        ? null
        : updates.firmwareVersion.trim()
      : existing.firmware_version;

  if (updates.ingestKey !== undefined) {
    const newHash = createIngestKeyHash(db, updates.ingestKey, deviceId);
    db.prepare(
      `UPDATE devices
       SET device_name = ?,
           parent_gateway_id = ?,
           status = ?,
           firmware_version = ?,
           ingest_key_hash = ?,
           updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
       WHERE id = ?`
    ).run(nextName, nextGatewayId, nextStatus, nextFirmware, newHash, deviceId);
  } else {
    db.prepare(
      `UPDATE devices
       SET device_name = ?,
           parent_gateway_id = ?,
           status = ?,
           firmware_version = ?,
           updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
       WHERE id = ?`
    ).run(nextName, nextGatewayId, nextStatus, nextFirmware, deviceId);
  }

  const updated = getDeviceById(deviceId);

  recordActivity({
    userId: actor?.userId ?? null,
    action: 'device_updated',
    entityType: 'device',
    deviceId: updated.id,
    metadata: {
      deviceUid: updated.deviceUid,
      previousStatus: existing.status,
      newStatus: updated.status,
    },
    ipAddress: actor?.ipAddress ?? null,
  });

  if (realtime && existing.status !== updated.status) {
    realtime.broadcast('device_status', { device: updated });
  }

  return updated;
}
