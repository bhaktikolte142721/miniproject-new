import { CLINICAL_THRESHOLDS } from '../config/clinical.js';
import { getDatabase } from '../db/connection.js';
import { recordActivity } from './activityService.js';
import { getAlertById } from './alertService.js';
import { getDeviceById } from './deviceService.js';
import { REALTIME_EVENTS } from './realtime.js';

const DEFAULT_MONITOR_INTERVAL_MS = 10_000;

/**
 * Check active monitored patients for silent telemetry dropouts (no packet arriving
 * within CLINICAL_THRESHOLDS.telemetry.staleAfterSeconds) and emit/persist warning
 * alerts plus device status updates without duplicating open episodes.
 */
export function runStaleTelemetrySweep({
  now = new Date(),
  realtime = null,
  ipAddress = null,
} = {}) {
  const db = getDatabase();
  const staleAfterMs = CLINICAL_THRESHOLDS.telemetry.staleAfterSeconds * 1000;
  const cutoffIso = new Date(now.getTime() - staleAfterMs).toISOString();

  const candidates = db
    .prepare(
      `SELECT
        p.id AS patientId,
        p.assigned_device_id AS assignedDeviceId,
        d.device_type AS assignedDeviceType,
        d.status AS assignedDeviceStatus,
        d.last_seen_at AS assignedDeviceLastSeenAt,
        lv.id AS latestVitalId,
        lv.device_id AS latestVitalDeviceId,
        lv.heart_rate AS latestHeartRate,
        lv.spo2 AS latestSpo2,
        lv.recorded_at AS latestRecordedAt
      FROM patients p
      LEFT JOIN devices d ON d.id = p.assigned_device_id
      LEFT JOIN patient_vitals lv ON lv.id = (
        SELECT pv.id
        FROM patient_vitals pv
        WHERE pv.patient_id = p.id
        ORDER BY pv.recorded_at DESC, pv.id DESC
        LIMIT 1
      )
      WHERE p.status = 'active'
        AND (p.assigned_device_id IS NOT NULL OR lv.id IS NOT NULL)`
    )
    .all();

  const txResult = db.transaction(() => {
    const triggeredAlertIds = [];
    const updatedDeviceIds = [];

    for (const row of candidates) {
      const hasVitalStale =
        typeof row.latestRecordedAt === 'string' && row.latestRecordedAt < cutoffIso;
      const hasOnlineDeviceTimedOut =
        row.assignedDeviceId !== null &&
        row.assignedDeviceStatus === 'online' &&
        typeof row.assignedDeviceLastSeenAt === 'string' &&
        row.assignedDeviceLastSeenAt < cutoffIso;

      if (!hasVitalStale && !hasOnlineDeviceTimedOut) {
        continue;
      }

      if (
        row.assignedDeviceId !== null &&
        row.assignedDeviceStatus === 'online' &&
        (hasOnlineDeviceTimedOut || hasVitalStale)
      ) {
        db.prepare(
          `UPDATE devices
           SET status = 'stale',
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ? AND status = 'online'`
        ).run(row.assignedDeviceId);
        updatedDeviceIds.push(row.assignedDeviceId);
      }

      const existingOpenStale = db
        .prepare(
          `SELECT id
           FROM alerts
           WHERE patient_id = ?
             AND alert_type IN ('telemetry_stale', 'telemetry_missing', 'device_offline')
             AND status IN ('active', 'acknowledged')
           LIMIT 1`
        )
        .get(row.patientId);

      if (existingOpenStale) {
        continue;
      }

      const sourceDeviceId = row.assignedDeviceId ?? row.latestVitalDeviceId ?? null;
      const message = `Telemetry reading is stale (older than ${CLINICAL_THRESHOLDS.telemetry.staleAfterSeconds}s)`;

      const alertInfo = db
        .prepare(
          `INSERT INTO alerts (
            patient_id, vital_reading_id, device_id, alert_type, severity, message, status
          ) VALUES (?, ?, ?, 'telemetry_stale', 'warning', ?, 'active')`
        )
        .run(row.patientId, row.latestVitalId ?? null, sourceDeviceId, message);

      const alertId = alertInfo.lastInsertRowid;
      triggeredAlertIds.push(alertId);

      recordActivity({
        userId: null,
        action: 'telemetry_alert_triggered',
        entityType: 'alert',
        patientId: row.patientId,
        alertId,
        deviceId: sourceDeviceId,
        metadata: {
          alertType: 'telemetry_stale',
          severity: 'warning',
          source: 'background_monitor',
          lastRecordedAt: row.latestRecordedAt ?? null,
        },
        ipAddress,
      });
    }

    return { triggeredAlertIds, updatedDeviceIds };
  })();

  const triggeredAlerts = txResult.triggeredAlertIds.map((id) => getAlertById(id));
  const updatedDevices = txResult.updatedDeviceIds.map((id) => getDeviceById(id));

  if (realtime) {
    for (const device of updatedDevices) {
      realtime.broadcast(REALTIME_EVENTS.DEVICE_STATUS, { device });
    }
    for (const alert of triggeredAlerts) {
      realtime.broadcast(REALTIME_EVENTS.CRITICAL_ALARM, { alert });
    }
  }

  return {
    checkedPatients: candidates.length,
    triggeredAlerts,
    updatedDevices,
  };
}

export function startTelemetryMonitor({
  getRealtime = () => null,
  intervalMs = DEFAULT_MONITOR_INTERVAL_MS,
} = {}) {
  const timer = setInterval(() => {
    try {
      runStaleTelemetrySweep({
        now: new Date(),
        realtime: getRealtime(),
      });
    } catch (err) {
      console.error('[telemetry-monitor] Sweep error:', err.message);
    }
  }, intervalMs);

  timer.unref();

  return {
    stop() {
      clearInterval(timer);
    },
  };
}
