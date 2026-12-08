import { evaluateClinicalStatus } from '../config/clinical.js';
import { getDatabase } from '../db/connection.js';
import { AppError } from '../middleware/errorHandler.js';
import { recordActivity } from './activityService.js';

const ALERT_SELECT = `
  SELECT
    a.id,
    a.patient_id AS patientId,
    p.patient_code AS patientCode,
    p.full_name AS patientName,
    p.ward,
    p.bed_number AS bedNumber,
    a.vital_reading_id AS vitalReadingId,
    a.device_id AS deviceId,
    d.device_uid AS deviceUid,
    a.alert_type AS alertType,
    a.severity,
    a.message,
    a.status,
    a.triggered_at AS triggeredAt,
    a.acknowledged_by AS acknowledgedBy,
    ack_u.username AS acknowledgedByUsername,
    ack_u.full_name AS acknowledgedByName,
    a.acknowledged_at AS acknowledgedAt,
    a.acknowledgement_note AS acknowledgementNote,
    a.resolved_by AS resolvedBy,
    res_u.username AS resolvedByUsername,
    res_u.full_name AS resolvedByName,
    a.resolved_at AS resolvedAt,
    a.resolution_note AS resolutionNote,
    a.created_at AS createdAt,
    a.updated_at AS updatedAt
  FROM alerts a
  INNER JOIN patients p ON p.id = a.patient_id
  LEFT JOIN devices d ON d.id = a.device_id
  LEFT JOIN users ack_u ON ack_u.id = a.acknowledged_by
  LEFT JOIN users res_u ON res_u.id = a.resolved_by
`;

export function listAlerts({
  status = null,
  severity = null,
  patientId = null,
  alertType = null,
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

  if (status) {
    conditions.push('a.status = ?');
    params.push(status);
  }
  if (severity) {
    conditions.push('a.severity = ?');
    params.push(severity);
  }
  if (patientId !== null) {
    conditions.push('a.patient_id = ?');
    params.push(patientId);
  }
  if (alertType) {
    conditions.push('a.alert_type = ?');
    params.push(alertType);
  }
  if (from) {
    conditions.push('a.triggered_at >= ?');
    params.push(from);
  }
  if (to) {
    conditions.push('a.triggered_at <= ?');
    params.push(to);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  return db
    .prepare(
      `${ALERT_SELECT}
       ${whereClause}
       ORDER BY a.triggered_at DESC, a.id DESC
       LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);
}

export function getAlertById(alertId) {
  const db = getDatabase();
  const row = db
    .prepare(`${ALERT_SELECT} WHERE a.id = ?`)
    .get(alertId);

  if (!row) {
    throw new AppError('Alert not found', {
      statusCode: 404,
      code: 'ALERT_NOT_FOUND',
    });
  }

  return row;
}

export function acknowledgeAlert(alertId, { note = null } = {}, actor, realtime = null) {
  const db = getDatabase();
  const existing = db
    .prepare('SELECT id, patient_id, device_id, alert_type, severity, status FROM alerts WHERE id = ?')
    .get(alertId);

  if (!existing) {
    throw new AppError('Alert not found', {
      statusCode: 404,
      code: 'ALERT_NOT_FOUND',
    });
  }

  if (existing.status === 'resolved') {
    throw new AppError('Resolved alerts cannot be acknowledged', {
      statusCode: 409,
      code: 'ALERT_ALREADY_RESOLVED',
    });
  }

  if (existing.status === 'acknowledged') {
    throw new AppError('Alert is already acknowledged', {
      statusCode: 409,
      code: 'ALERT_ALREADY_ACKNOWLEDGED',
    });
  }

  const cleanNote = note ? note.trim() : null;

  db.prepare(
    `UPDATE alerts
     SET status = 'acknowledged',
         acknowledged_by = ?,
         acknowledged_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
         acknowledgement_note = ?,
         updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
     WHERE id = ?`
  ).run(actor.userId, cleanNote, alertId);

  const updated = getAlertById(alertId);

  recordActivity({
    userId: actor.userId,
    action: 'alert_acknowledged',
    entityType: 'alert',
    patientId: updated.patientId,
    alertId: updated.id,
    deviceId: updated.deviceId,
    metadata: {
      alertType: updated.alertType,
      severity: updated.severity,
      note: cleanNote,
    },
    ipAddress: actor.ipAddress ?? null,
  });

  if (realtime) {
    realtime.broadcast('alarm_acknowledged', { alert: updated });
  }

  return updated;
}

export function resolveAlert(alertId, { note = null } = {}, actor, realtime = null) {
  const db = getDatabase();
  const existing = db
    .prepare('SELECT id, patient_id, device_id, alert_type, severity, status FROM alerts WHERE id = ?')
    .get(alertId);

  if (!existing) {
    throw new AppError('Alert not found', {
      statusCode: 404,
      code: 'ALERT_NOT_FOUND',
    });
  }

  if (existing.status === 'resolved') {
    throw new AppError('Alert is already resolved', {
      statusCode: 409,
      code: 'ALERT_ALREADY_RESOLVED',
    });
  }

  // Prevent falsely resolving an ongoing critical physiological episode while latest vitals remain abnormal
  if (
    existing.alert_type === 'heart_rate_high' ||
    existing.alert_type === 'heart_rate_low' ||
    existing.alert_type === 'spo2_low'
  ) {
    const latestVital = db
      .prepare(
        `SELECT heart_rate, spo2, telemetry_status, recorded_at
         FROM patient_vitals
         WHERE patient_id = ?
         ORDER BY recorded_at DESC, id DESC
         LIMIT 1`
      )
      .get(existing.patient_id);

    if (latestVital) {
      const latestEval = evaluateClinicalStatus({
        heartRate: latestVital.heart_rate,
        spo2: latestVital.spo2,
        telemetryStatus: latestVital.telemetry_status,
        recordedAt: latestVital.recorded_at,
      });
      if (latestEval.anomalies.includes(existing.alert_type)) {
        throw new AppError(
          `Cannot resolve alert while ${existing.alert_type.replace(/_/g, ' ')} condition persists. Restore normal vitals before resolving.`,
          {
            statusCode: 409,
            code: 'CONDITION_STILL_ACTIVE',
          }
        );
      }
    }
  }

  const cleanNote = note ? note.trim() : null;

  db.prepare(
    `UPDATE alerts
     SET status = 'resolved',
         resolved_by = ?,
         resolved_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
         resolution_note = ?,
         updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
     WHERE id = ?`
  ).run(actor.userId, cleanNote, alertId);

  const updated = getAlertById(alertId);

  recordActivity({
    userId: actor.userId,
    action: 'alert_resolved',
    entityType: 'alert',
    patientId: updated.patientId,
    alertId: updated.id,
    deviceId: updated.deviceId,
    metadata: {
      alertType: updated.alertType,
      severity: updated.severity,
      previousStatus: existing.status,
      note: cleanNote,
    },
    ipAddress: actor.ipAddress ?? null,
  });

  if (realtime) {
    realtime.broadcast('alarm_resolved', { alert: updated });
  }

  return updated;
}
