import { getDatabase } from '../db/connection.js';
import { AppError } from '../middleware/errorHandler.js';
import { recordActivity } from './activityService.js';

function mapPatientRow(row) {
  if (!row) return null;
  return {
    id: row.id,
    patientCode: row.patient_code,
    fullName: row.full_name,
    ward: row.ward,
    bedNumber: row.bed_number,
    assignedDeviceId: row.assigned_device_id,
    assignedDevice: row.device_uid
      ? {
          id: row.assigned_device_id,
          deviceUid: row.device_uid,
          deviceName: row.device_name,
          deviceType: row.device_type,
          status: row.device_status,
          lastSeenAt: row.device_last_seen_at,
        }
      : null,
    status: row.status,
    admittedAt: row.admitted_at,
    dischargedAt: row.discharged_at,
    notes: row.notes,
    activeAlertCount: row.active_alert_count ?? 0,
    latestVital: row.latest_vital_id
      ? {
          id: row.latest_vital_id,
          heartRate: row.latest_heart_rate,
          spo2: row.latest_spo2,
          telemetryStatus: row.latest_telemetry_status,
          clinicalStatus: row.latest_clinical_status,
          recordedAt: row.latest_recorded_at,
        }
      : null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

const PATIENT_SELECT = `
  SELECT
    p.id,
    p.patient_code,
    p.full_name,
    p.ward,
    p.bed_number,
    p.assigned_device_id,
    p.status,
    p.admitted_at,
    p.discharged_at,
    p.notes,
    p.created_at,
    p.updated_at,
    d.device_uid,
    d.device_name,
    d.device_type,
    d.status AS device_status,
    d.last_seen_at AS device_last_seen_at,
    (
      SELECT COUNT(*)
      FROM alerts a
      WHERE a.patient_id = p.id AND a.status IN ('active', 'acknowledged')
    ) AS active_alert_count,
    lv.id AS latest_vital_id,
    lv.heart_rate AS latest_heart_rate,
    lv.spo2 AS latest_spo2,
    lv.telemetry_status AS latest_telemetry_status,
    lv.clinical_status AS latest_clinical_status,
    lv.recorded_at AS latest_recorded_at
  FROM patients p
  LEFT JOIN devices d ON d.id = p.assigned_device_id
  LEFT JOIN patient_vitals lv ON lv.id = (
    SELECT pv.id
    FROM patient_vitals pv
    WHERE pv.patient_id = p.id
    ORDER BY pv.recorded_at DESC, pv.id DESC
    LIMIT 1
  )
`;

function assertAssignableDevice(db, assignedDeviceId, excludePatientId = null) {
  if (assignedDeviceId === null || assignedDeviceId === undefined) return;

  const device = db
    .prepare('SELECT id, device_type, status FROM devices WHERE id = ?')
    .get(assignedDeviceId);

  if (!device) {
    throw new AppError('Assigned device not found', {
      statusCode: 404,
      code: 'DEVICE_NOT_FOUND',
    });
  }

  if (device.status === 'decommissioned') {
    throw new AppError('Cannot assign a decommissioned device to a patient', {
      statusCode: 400,
      code: 'DEVICE_DECOMMISSIONED',
    });
  }

  const conflict = excludePatientId
    ? db
        .prepare(
          `SELECT id FROM patients
           WHERE assigned_device_id = ? AND status = 'active' AND id != ?`
        )
        .get(assignedDeviceId, excludePatientId)
    : db
        .prepare(
          `SELECT id FROM patients
           WHERE assigned_device_id = ? AND status = 'active'`
        )
        .get(assignedDeviceId);

  if (conflict) {
    throw new AppError('Device is already assigned to another active patient', {
      statusCode: 409,
      code: 'DEVICE_ALREADY_ASSIGNED',
    });
  }
}

function handleSqliteConstraintError(err) {
  if (err?.code === 'SQLITE_CONSTRAINT_UNIQUE') {
    const msg = String(err.message || '');
    if (msg.includes('idx_patients_active_bed')) {
      throw new AppError('That ward bed is already occupied by an active patient', {
        statusCode: 409,
        code: 'BED_OCCUPIED',
      });
    }
    if (msg.includes('idx_patients_active_device')) {
      throw new AppError('Device is already assigned to another active patient', {
        statusCode: 409,
        code: 'DEVICE_ALREADY_ASSIGNED',
      });
    }
    throw new AppError('A patient with that code already exists', {
      statusCode: 409,
      code: 'PATIENT_ALREADY_EXISTS',
    });
  }
  throw err;
}

function escapeSqlLikePattern(value) {
  return String(value).replace(/[\\%_]/g, '\\$&');
}

export function listPatients({ status = null, ward = null, search = null, limit = 50, offset = 0 } = {}) {
  const db = getDatabase();
  const conditions = [];
  const params = [];

  if (status) {
    conditions.push('p.status = ?');
    params.push(status);
  }
  if (ward) {
    conditions.push('p.ward = ?');
    params.push(ward);
  }
  if (search) {
    conditions.push(
      "(p.full_name LIKE ? ESCAPE '\\' OR p.patient_code LIKE ? ESCAPE '\\' OR p.bed_number LIKE ? ESCAPE '\\')"
    );
    const pattern = `%${escapeSqlLikePattern(search)}%`;
    params.push(pattern, pattern, pattern);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';
  const rows = db
    .prepare(
      `${PATIENT_SELECT}
       ${whereClause}
       ORDER BY p.id DESC
       LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);

  return rows.map(mapPatientRow);
}

export function getPatientById(patientId) {
  const db = getDatabase();
  const row = db
    .prepare(`${PATIENT_SELECT} WHERE p.id = ?`)
    .get(patientId);

  if (!row) {
    throw new AppError('Patient not found', {
      statusCode: 404,
      code: 'PATIENT_NOT_FOUND',
    });
  }

  return mapPatientRow(row);
}

export function createPatient(
  { patientCode, fullName, ward = 'General Ward', bedNumber = null, assignedDeviceId = null, notes = null },
  actor = null
) {
  const db = getDatabase();
  assertAssignableDevice(db, assignedDeviceId);

  try {
    const info = db
      .prepare(
        `INSERT INTO patients (
          patient_code, full_name, ward, bed_number, assigned_device_id, status, notes
        ) VALUES (?, ?, ?, ?, ?, 'active', ?)`
      )
      .run(
        patientCode.trim(),
        fullName.trim(),
        ward.trim(),
        bedNumber ? bedNumber.trim() : null,
        assignedDeviceId ?? null,
        notes ? notes.trim() : null
      );

    const created = getPatientById(info.lastInsertRowid);

    recordActivity({
      userId: actor?.userId ?? null,
      action: 'patient_created',
      entityType: 'patient',
      patientId: created.id,
      deviceId: created.assignedDeviceId,
      metadata: {
        patientCode: created.patientCode,
        ward: created.ward,
        bedNumber: created.bedNumber,
      },
      ipAddress: actor?.ipAddress ?? null,
    });

    return created;
  } catch (err) {
    handleSqliteConstraintError(err);
  }
}

export function updatePatient(patientId, updates, actor = null) {
  const db = getDatabase();
  const existing = db
    .prepare('SELECT id, full_name, ward, bed_number, assigned_device_id, status, notes FROM patients WHERE id = ?')
    .get(patientId);

  if (!existing) {
    throw new AppError('Patient not found', {
      statusCode: 404,
      code: 'PATIENT_NOT_FOUND',
    });
  }

  const nextDeviceId =
    updates.assignedDeviceId !== undefined ? updates.assignedDeviceId : existing.assigned_device_id;
  if (existing.status === 'active') {
    assertAssignableDevice(db, nextDeviceId, patientId);
  }

  const nextFullName = updates.fullName !== undefined ? updates.fullName.trim() : existing.full_name;
  const nextWard = updates.ward !== undefined ? updates.ward.trim() : existing.ward;
  const nextBed =
    updates.bedNumber !== undefined
      ? updates.bedNumber === null
        ? null
        : updates.bedNumber.trim()
      : existing.bed_number;
  const nextNotes =
    updates.notes !== undefined ? (updates.notes === null ? null : updates.notes.trim()) : existing.notes;

  try {
    db.prepare(
      `UPDATE patients
       SET full_name = ?,
           ward = ?,
           bed_number = ?,
           assigned_device_id = ?,
           notes = ?,
           updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
       WHERE id = ?`
    ).run(nextFullName, nextWard, nextBed, nextDeviceId, nextNotes, patientId);
  } catch (err) {
    handleSqliteConstraintError(err);
  }

  const updated = getPatientById(patientId);

  recordActivity({
    userId: actor?.userId ?? null,
    action: 'patient_updated',
    entityType: 'patient',
    patientId: updated.id,
    deviceId: updated.assignedDeviceId,
    metadata: {
      ward: updated.ward,
      bedNumber: updated.bedNumber,
      assignedDeviceId: updated.assignedDeviceId,
    },
    ipAddress: actor?.ipAddress ?? null,
  });

  return updated;
}

export function updatePatientStatus(patientId, nextStatus, actor = null) {
  const db = getDatabase();
  const existing = db
    .prepare('SELECT id, status, ward, bed_number, assigned_device_id FROM patients WHERE id = ?')
    .get(patientId);

  if (!existing) {
    throw new AppError('Patient not found', {
      statusCode: 404,
      code: 'PATIENT_NOT_FOUND',
    });
  }

  if (nextStatus === 'active' && existing.status !== 'active') {
    assertAssignableDevice(db, existing.assigned_device_id, patientId);
  }

  try {
    db.prepare(
      `UPDATE patients
       SET status = ?,
           discharged_at = CASE
             WHEN ? = 'discharged' THEN strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
             WHEN ? = 'active' THEN NULL
             ELSE discharged_at
           END,
           updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
       WHERE id = ?`
    ).run(nextStatus, nextStatus, nextStatus, patientId);
  } catch (err) {
    handleSqliteConstraintError(err);
  }

  const updated = getPatientById(patientId);

  recordActivity({
    userId: actor?.userId ?? null,
    action: 'patient_status_changed',
    entityType: 'patient',
    patientId: updated.id,
    metadata: {
      previousStatus: existing.status,
      newStatus: nextStatus,
    },
    ipAddress: actor?.ipAddress ?? null,
  });

  return updated;
}
