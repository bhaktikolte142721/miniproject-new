import { getDatabase } from '../db/connection.js';
import { AppError } from '../middleware/errorHandler.js';

export function listVitals({
  patientId = null,
  deviceId = null,
  clinicalStatus = null,
  telemetryStatus = null,
  from = null,
  to = null,
  ward = null,
  limit = 50,
  offset = 0,
} = {}) {
  const db = getDatabase();

  if (patientId !== null) {
    const patient = db.prepare('SELECT ward FROM patients WHERE id = ?').get(patientId);
    if (!patient || (ward !== null && patient.ward !== ward)) {
      throw new AppError('Patient not found', {
        statusCode: 404,
        code: 'PATIENT_NOT_FOUND',
      });
    }
  }

  const conditions = [];
  const params = [];
  if (ward !== null) {
    conditions.push('p.ward = ?');
    params.push(ward);
  }

  if (patientId !== null) {
    conditions.push('pv.patient_id = ?');
    params.push(patientId);
  }
  if (deviceId !== null) {
    conditions.push('pv.device_id = ?');
    params.push(deviceId);
  }
  if (clinicalStatus) {
    conditions.push('pv.clinical_status = ?');
    params.push(clinicalStatus);
  }
  if (telemetryStatus) {
    conditions.push('pv.telemetry_status = ?');
    params.push(telemetryStatus);
  }
  if (from) {
    conditions.push('pv.recorded_at >= ?');
    params.push(from);
  }
  if (to) {
    conditions.push('pv.recorded_at <= ?');
    params.push(to);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  return db
    .prepare(
      `SELECT
        pv.id,
        pv.patient_id AS patientId,
        p.patient_code AS patientCode,
        p.full_name AS patientName,
        p.ward,
        p.bed_number AS bedNumber,
        pv.device_id AS deviceId,
        d.device_uid AS deviceUid,
        pv.gateway_device_id AS gatewayDeviceId,
        gw.device_uid AS gatewayDeviceUid,
        pv.heart_rate AS heartRate,
        pv.spo2,
        pv.signal_quality AS signalQuality,
        pv.telemetry_status AS telemetryStatus,
        pv.clinical_status AS clinicalStatus,
        pv.recorded_at AS recordedAt,
        pv.received_at AS receivedAt
      FROM patient_vitals pv
      INNER JOIN patients p ON p.id = pv.patient_id
      LEFT JOIN devices d ON d.id = pv.device_id
      LEFT JOIN devices gw ON gw.id = pv.gateway_device_id
      ${whereClause}
      ORDER BY pv.recorded_at DESC, pv.id DESC
      LIMIT ? OFFSET ?`
    )
    .all(...params, limit, offset);
}
