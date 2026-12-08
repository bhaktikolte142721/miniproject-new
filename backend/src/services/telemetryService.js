import { CLINICAL_THRESHOLDS, evaluateClinicalStatus } from '../config/clinical.js';
import { getDatabase } from '../db/connection.js';
import { AppError } from '../middleware/errorHandler.js';
import { recordActivity } from './activityService.js';
import { getAlertById } from './alertService.js';
import { getDeviceById } from './deviceService.js';
import { REALTIME_EVENTS } from './realtime.js';

function resolveSensorNode(db, nodeUid, gatewayId) {
  if (!nodeUid) return null;

  const node = db
    .prepare(
      `SELECT id, device_uid, device_name, device_type, parent_gateway_id, status
       FROM devices
       WHERE device_uid = ?`
    )
    .get(nodeUid.trim());

  if (!node) {
    throw new AppError(`Unknown sensor node: ${nodeUid}`, {
      statusCode: 404,
      code: 'NODE_NOT_FOUND',
    });
  }

  if (node.device_type !== 'pro_mini_node') {
    throw new AppError(`Device ${nodeUid} is not a sensor node`, {
      statusCode: 400,
      code: 'INVALID_NODE_TYPE',
    });
  }

  if (node.status === 'decommissioned' || node.status === 'maintenance') {
    throw new AppError(`Sensor node ${nodeUid} is ${node.status}`, {
      statusCode: 403,
      code: 'NODE_DISABLED',
    });
  }

  if (node.parent_gateway_id !== null && node.parent_gateway_id !== gatewayId) {
    throw new AppError(`Sensor node ${nodeUid} belongs to a different gateway`, {
      statusCode: 403,
      code: 'GATEWAY_NODE_MISMATCH',
    });
  }

  return node;
}

function resolveTargetPatient(db, { patientId, patientCode, nodeDevice }) {
  let patient = null;

  if (patientId !== undefined && patientId !== null) {
    patient = db
      .prepare('SELECT id, patient_code, full_name, ward, bed_number, assigned_device_id, status FROM patients WHERE id = ?')
      .get(patientId);
  } else if (patientCode) {
    patient = db
      .prepare('SELECT id, patient_code, full_name, ward, bed_number, assigned_device_id, status FROM patients WHERE patient_code = ?')
      .get(patientCode.trim());
  } else if (nodeDevice) {
    patient = db
      .prepare(
        `SELECT id, patient_code, full_name, ward, bed_number, assigned_device_id, status
         FROM patients
         WHERE assigned_device_id = ? AND status = 'active'`
      )
      .get(nodeDevice.id);
  } else {
    throw new AppError('Telemetry must identify an active patient via patientId, patientCode, or assigned nodeUid', {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
    });
  }

  if (!patient) {
    throw new AppError('Target patient not found', {
      statusCode: 404,
      code: 'PATIENT_NOT_FOUND',
    });
  }

  if (patient.status !== 'active') {
    throw new AppError(`Target patient is ${patient.status} and cannot receive live telemetry`, {
      statusCode: 409,
      code: 'PATIENT_NOT_ACTIVE',
    });
  }

  if (nodeDevice && patient.assigned_device_id !== null && patient.assigned_device_id !== nodeDevice.id) {
    throw new AppError('Patient is assigned to a different monitoring device', {
      statusCode: 409,
      code: 'PATIENT_DEVICE_MISMATCH',
    });
  }

  if (nodeDevice) {
    const otherActive = db
      .prepare(
        `SELECT id FROM patients
         WHERE assigned_device_id = ? AND status = 'active' AND id != ?`
      )
      .get(nodeDevice.id, patient.id);

    if (otherActive) {
      throw new AppError('Sensor node is currently assigned to a different active patient', {
        statusCode: 409,
        code: 'PATIENT_DEVICE_MISMATCH',
      });
    }
  }

  return patient;
}

function buildAlertSpecs({ evaluation, heartRate, spo2 }) {
  const specs = [];

  for (const anomaly of evaluation.anomalies) {
    if (anomaly === 'heart_rate_low') {
      specs.push({
        alertType: 'heart_rate_low',
        severity: 'critical',
        message: `Heart rate below ${CLINICAL_THRESHOLDS.heartRate.minNormalBpm} bpm (${heartRate} bpm)`,
      });
    } else if (anomaly === 'heart_rate_high') {
      specs.push({
        alertType: 'heart_rate_high',
        severity: 'critical',
        message: `Heart rate above ${CLINICAL_THRESHOLDS.heartRate.maxNormalBpm} bpm (${heartRate} bpm)`,
      });
    } else if (anomaly === 'spo2_low') {
      specs.push({
        alertType: 'spo2_low',
        severity: 'critical',
        message: `SpO2 below ${CLINICAL_THRESHOLDS.spo2.minNormalPercent}% (${spo2}%)`,
      });
    }
  }

  if (evaluation.isStale) {
    specs.push({
      alertType: 'telemetry_stale',
      severity: 'warning',
      message: `Telemetry reading is stale (older than ${CLINICAL_THRESHOLDS.telemetry.staleAfterSeconds}s)`,
    });
  } else if (evaluation.isMissing) {
    specs.push({
      alertType: 'telemetry_missing',
      severity: 'warning',
      message: 'Telemetry reading is missing or incomplete',
    });
  }

  return specs;
}

const MAX_FUTURE_CLOCK_SKEW_MS = 60_000;

export function ingestTelemetry(
  payload, gatewayDevice, { ipAddress = null, enforceDeviceBinding = false } = {}, realtime = null
) {
  const db = getDatabase();
  const now = new Date();

  const heartRate = payload.heartRate ?? null;
  const spo2 = payload.spo2 ?? null;
  const signalQuality = payload.signalQuality ?? null;

  let recordedDate = now;
  if (payload.recordedAt) {
    recordedDate = new Date(payload.recordedAt);
    if (recordedDate.getTime() - now.getTime() > MAX_FUTURE_CLOCK_SKEW_MS) {
      throw new AppError(
        'Telemetry recordedAt timestamp cannot be more than 60 seconds in the future',
        {
          statusCode: 400,
          code: 'FUTURE_TIMESTAMP_NOT_ALLOWED',
        }
      );
    }
  }
  const recordedAt = recordedDate.toISOString();

  let requestedTelemetryStatus = payload.telemetryStatus;
  if (!requestedTelemetryStatus) {
    if (heartRate !== null && spo2 !== null) {
      requestedTelemetryStatus = 'valid';
    } else if (heartRate !== null || spo2 !== null) {
      requestedTelemetryStatus = 'partial';
    } else {
      requestedTelemetryStatus = 'missing';
    }
  } else if (requestedTelemetryStatus === 'valid' && (heartRate === null || spo2 === null)) {
    throw new AppError('telemetryStatus "valid" requires both heartRate and spo2', {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
    });
  }

  const nodeDevice = resolveSensorNode(db, payload.nodeUid, gatewayDevice.id);
  const patient = resolveTargetPatient(db, {
    patientId: payload.patientId,
    patientCode: payload.patientCode,
    nodeDevice,
  });

  if (enforceDeviceBinding &&
      (!nodeDevice || nodeDevice.parent_gateway_id !== gatewayDevice.id ||
       patient.assigned_device_id !== nodeDevice.id ||
       (payload.patientCode && payload.patientCode.trim() !== patient.patient_code))) {
    throw new AppError('Telemetry must come from the sensor assigned to this patient and gateway', {
      statusCode: 403,
      code: 'TELEMETRY_BINDING_REQUIRED',
    });
  }

  const evaluation = evaluateClinicalStatus({
    heartRate,
    spo2,
    telemetryStatus: requestedTelemetryStatus,
    recordedAt,
  });

  const storedTelemetryStatus =
    evaluation.isStale && requestedTelemetryStatus === 'valid'
      ? 'stale'
      : requestedTelemetryStatus;

  const sourceDeviceId = nodeDevice ? nodeDevice.id : gatewayDevice.id;
  const nextNodeStatus = evaluation.isStale
    ? 'stale'
    : requestedTelemetryStatus === 'missing' || requestedTelemetryStatus === 'sensor_error'
      ? 'offline'
      : 'online';

  const alertSpecs = buildAlertSpecs({ evaluation, heartRate, spo2 });

  const txResult = db.transaction(() => {
    const existingLatest = db
      .prepare(
        `SELECT id, recorded_at
         FROM patient_vitals
         WHERE patient_id = ?
         ORDER BY recorded_at DESC, id DESC
         LIMIT 1`
      )
      .get(patient.id);

    const isLatestReading = !existingLatest || recordedAt >= existingLatest.recorded_at;
    const shouldProcessOutOfOrderStale = !isLatestReading && evaluation.isStale;
    const isOutOfOrderSuppressed = !isLatestReading && !shouldProcessOutOfOrderStale;

    const gatewayStatusChanged = gatewayDevice.status !== 'online';
    db.prepare(
      `UPDATE devices
       SET status = 'online',
           last_seen_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
           updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
       WHERE id = ?`
    ).run(gatewayDevice.id);

    let nodeStatusChanged = false;
    if (nodeDevice && (isLatestReading || shouldProcessOutOfOrderStale)) {
      nodeStatusChanged = nodeDevice.status !== nextNodeStatus;
      db.prepare(
        `UPDATE devices
         SET status = ?,
             last_seen_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
             updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
         WHERE id = ?`
      ).run(nextNodeStatus, nodeDevice.id);
    }

    const vitalInfo = db
      .prepare(
        `INSERT INTO patient_vitals (
          patient_id, device_id, gateway_device_id, heart_rate, spo2, signal_quality,
          telemetry_status, clinical_status, recorded_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`
      )
      .run(
        patient.id,
        sourceDeviceId,
        gatewayDevice.id,
        heartRate,
        spo2,
        signalQuality,
        storedTelemetryStatus,
        evaluation.clinicalStatus,
        recordedAt
      );

    const vitalId = vitalInfo.lastInsertRowid;
    const triggeredAlertIds = [];
    const activeAlertIds = [];
    const resolvedAlertIds = [];

    if (isOutOfOrderSuppressed) {
      return {
        vitalId,
        outOfOrder: true,
        gatewayStatusChanged,
        nodeStatusChanged: false,
        triggeredAlertIds,
        activeAlertIds,
        resolvedAlertIds,
      };
    }

    const effectiveAlertSpecs = isLatestReading
      ? alertSpecs
      : alertSpecs.filter(
          (spec) => spec.alertType === 'telemetry_stale' || spec.alertType === 'telemetry_missing'
        );

    // 1. Deduplicate across all open episodes ('active' OR 'acknowledged'):
    //    never create a duplicate alert or re-trigger alarms while an ongoing episode continues.
    for (const spec of effectiveAlertSpecs) {
      const existingOpen = db
        .prepare(
          `SELECT id, status FROM alerts
           WHERE patient_id = ? AND alert_type = ? AND status IN ('active', 'acknowledged')
           ORDER BY id DESC LIMIT 1`
        )
        .get(patient.id, spec.alertType);

      if (existingOpen) {
        db.prepare(
          `UPDATE alerts
           SET vital_reading_id = ?,
               message = ?,
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ?`
        ).run(vitalId, spec.message, existingOpen.id);

        if (existingOpen.status === 'active') {
          activeAlertIds.push(existingOpen.id);
        }
      } else {
        const alertInfo = db
          .prepare(
            `INSERT INTO alerts (
              patient_id, vital_reading_id, device_id, alert_type, severity, message, status
            ) VALUES (?, ?, ?, ?, ?, ?, 'active')`
          )
          .run(
            patient.id,
            vitalId,
            sourceDeviceId,
            spec.alertType,
            spec.severity,
            spec.message
          );

        const alertId = alertInfo.lastInsertRowid;
        triggeredAlertIds.push(alertId);
        activeAlertIds.push(alertId);

        recordActivity({
          userId: null,
          action: 'telemetry_alert_triggered',
          entityType: 'alert',
          patientId: patient.id,
          alertId,
          deviceId: sourceDeviceId,
          metadata: {
            alertType: spec.alertType,
            severity: spec.severity,
            heartRate,
            spo2,
            telemetryStatus: storedTelemetryStatus,
          },
          ipAddress,
        });
      }
    }

    // 2. Clinical recovery: only when fresh valid telemetry arrives IN ORDER, resolve any open
    //    episodes whose underlying abnormal or stale condition has returned to normal.
    const isFreshValidTelemetry =
      isLatestReading &&
      storedTelemetryStatus === 'valid' &&
      !evaluation.isStale &&
      !evaluation.isMissing;

    if (isFreshValidTelemetry) {
      const openAlerts = db
        .prepare(
          `SELECT id, alert_type, severity, status
           FROM alerts
           WHERE patient_id = ? AND status IN ('active', 'acknowledged')`
        )
        .all(patient.id);

      for (const open of openAlerts) {
        const recovered =
          open.alert_type === 'telemetry_stale' ||
          open.alert_type === 'telemetry_missing' ||
          open.alert_type === 'device_offline'
            ? true
            : !evaluation.anomalies.includes(open.alert_type);

        if (!recovered) continue;

        const resolutionNote =
          open.severity === 'critical'
            ? 'Auto-resolved: vital returned within configured normal range'
            : 'Auto-resolved: fresh valid telemetry received';

        db.prepare(
          `UPDATE alerts
           SET status = 'resolved',
               resolved_by = NULL,
               resolved_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now'),
               resolution_note = ?,
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ? AND status IN ('active', 'acknowledged')`
        ).run(resolutionNote, open.id);

        resolvedAlertIds.push(open.id);

        recordActivity({
          userId: null,
          action: 'alert_resolved',
          entityType: 'alert',
          patientId: patient.id,
          alertId: open.id,
          deviceId: sourceDeviceId,
          metadata: {
            autoResolved: true,
            previousStatus: open.status,
            alertType: open.alert_type,
            severity: open.severity,
            heartRate,
            spo2,
            note: resolutionNote,
          },
          ipAddress,
        });
      }
    }

    return {
      vitalId,
      outOfOrder: false,
      gatewayStatusChanged,
      nodeStatusChanged,
      triggeredAlertIds,
      activeAlertIds,
      resolvedAlertIds,
    };
  })();

  const storedVital = db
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
      WHERE pv.id = ?`
    )
    .get(txResult.vitalId);

  const triggeredAlerts = txResult.triggeredAlertIds.map((id) => getAlertById(id));
  const activeAlerts = txResult.activeAlertIds.map((id) => getAlertById(id));
  const resolvedAlerts = txResult.resolvedAlertIds.map((id) => getAlertById(id));

  if (realtime) {
    if (txResult.gatewayStatusChanged) {
      realtime.broadcast(REALTIME_EVENTS.DEVICE_STATUS, {
        device: getDeviceById(gatewayDevice.id),
      });
    }
    if (nodeDevice && txResult.nodeStatusChanged) {
      realtime.broadcast(REALTIME_EVENTS.DEVICE_STATUS, {
        device: getDeviceById(nodeDevice.id),
      });
    }

    if (!txResult.outOfOrder) {
      realtime.broadcast(REALTIME_EVENTS.VITALS_UPDATE, {
        vital: storedVital,
        evaluation,
      });
    }

    for (const alert of triggeredAlerts) {
      realtime.broadcast(REALTIME_EVENTS.CRITICAL_ALARM, { alert });
    }

    for (const alert of resolvedAlerts) {
      realtime.broadcast(REALTIME_EVENTS.ALARM_RESOLVED, { alert });
    }
  }

  return {
    vital: storedVital,
    evaluation,
    outOfOrder: txResult.outOfOrder,
    triggeredAlerts,
    activeAlerts,
    resolvedAlerts,
  };
}
