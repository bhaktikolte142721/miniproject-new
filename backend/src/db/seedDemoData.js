import { pathToFileURL } from 'node:url';
import { evaluateClinicalStatus } from '../config/clinical.js';
import { closeDatabase, getDatabase } from './connection.js';
import { runMigrations } from './migrate.js';
import { recordActivity } from '../services/activityService.js';
import { acknowledgeAlert, resolveAlert } from '../services/alertService.js';
import { registerDevice } from '../services/deviceService.js';
import { createPatient, updatePatient } from '../services/patientService.js';
import { ingestTelemetry } from '../services/telemetryService.js';

const DEMO_WARD = 'Ward 2';
const DEMO_GATEWAY_UID = 'DEMO-GW-01';

const DEMO_NODES = [
  { deviceUid: 'DEMO-NODE-01', deviceName: 'Demo Bed 01 Node', status: 'online' },
  { deviceUid: 'DEMO-NODE-02', deviceName: 'Demo Bed 02 Node', status: 'online' },
  { deviceUid: 'DEMO-NODE-03', deviceName: 'Demo Bed 03 Node', status: 'online' },
  { deviceUid: 'DEMO-NODE-04', deviceName: 'Demo Bed 04 Node', status: 'online' },
  { deviceUid: 'DEMO-NODE-05', deviceName: 'Demo Bed 05 Node', status: 'online' },
  { deviceUid: 'DEMO-NODE-06', deviceName: 'Demo Bed 06 Node', status: 'stale' },
  { deviceUid: 'DEMO-NODE-07', deviceName: 'Demo Bed 07 Node', status: 'online' },
  { deviceUid: 'DEMO-NODE-08', deviceName: 'Demo Unassigned Bed 08 Node', status: 'offline' },
];

const MINUTE_MS = 60_000;
const HOUR_MS = 3600_000;

function isoAgo(offsetMs) {
  return new Date(Date.now() - offsetMs).toISOString();
}

const DEMO_ALERT_DEFINITIONS = Object.freeze({
  DEMO103_HIGH_HR: {
    patientCode: 'DEMO-103',
    alertType: 'heart_rate_high',
    severity: 'critical',
    message: 'Heart rate above 100 bpm (112 bpm)',
  },
  DEMO104_LOW_HR: {
    patientCode: 'DEMO-104',
    alertType: 'heart_rate_low',
    severity: 'critical',
    message: 'Heart rate below 50 bpm (44 bpm)',
  },
  DEMO104_LOW_SPO2: {
    patientCode: 'DEMO-104',
    alertType: 'spo2_low',
    severity: 'critical',
    message: 'SpO2 below 92% (88%)',
  },
  DEMO106_STALE: {
    patientCode: 'DEMO-106',
    alertType: 'telemetry_stale',
    severity: 'warning',
    message: 'No recent telemetry signal received from bedside sensor',
  },
});

const DEMO_PATIENT_SPECS = [
  {
    patientCode: 'DEMO-101',
    fullName: 'Aarav Sharma (Demo)',
    ward: DEMO_WARD,
    bedNumber: '01',
    nodeUid: 'DEMO-NODE-01',
    notes: '[DEMO] Stable post-observation vitals.',
    readings: [
      { agoMs: 18 * HOUR_MS, hr: 76, spo2: 98, sq: 95 },
      { agoMs: 12 * HOUR_MS, hr: 79, spo2: 97, sq: 96 },
      { agoMs: 6 * HOUR_MS, hr: 80, spo2: 97, sq: 96 },
      { agoMs: 3 * HOUR_MS, hr: 77, spo2: 98, sq: 97 },
      { agoMs: 45 * MINUTE_MS, hr: 78, spo2: 97, sq: 97 },
      { agoMs: 5_000, hr: 78, spo2: 97, sq: 98 },
    ],
  },
  {
    patientCode: 'DEMO-102',
    fullName: 'Meera Nair (Demo)',
    ward: DEMO_WARD,
    bedNumber: '02',
    nodeUid: 'DEMO-NODE-02',
    notes: '[DEMO] Routine cardiac telemetry, within normal limits.',
    readings: [
      { agoMs: 16 * HOUR_MS, hr: 81, spo2: 98, sq: 94 },
      { agoMs: 9 * HOUR_MS, hr: 84, spo2: 97, sq: 95 },
      { agoMs: 5 * HOUR_MS, hr: 80, spo2: 98, sq: 96 },
      { agoMs: 2 * HOUR_MS, hr: 83, spo2: 98, sq: 96 },
      { agoMs: 30 * MINUTE_MS, hr: 82, spo2: 98, sq: 97 },
      { agoMs: 6_000, hr: 82, spo2: 98, sq: 98 },
    ],
  },
  {
    patientCode: 'DEMO-103',
    fullName: 'Devika Kulkarni (Demo)',
    ward: DEMO_WARD,
    bedNumber: '03',
    nodeUid: 'DEMO-NODE-03',
    notes: '[DEMO] Mild tachycardia monitored; SpO2 acceptable.',
    readings: [
      { agoMs: 14 * HOUR_MS, hr: 84, spo2: 97, sq: 95 },
      { agoMs: 6 * HOUR_MS, hr: 91, spo2: 96, sq: 94 },
      { agoMs: 2 * HOUR_MS, hr: 98, spo2: 96, sq: 94 },
      { agoMs: 40 * MINUTE_MS, hr: 105, spo2: 95, sq: 93 },
      { agoMs: 15 * MINUTE_MS, hr: 109, spo2: 95, sq: 93 },
      { agoMs: 4_000, hr: 112, spo2: 95, sq: 94 },
    ],
  },
  {
    patientCode: 'DEMO-104',
    fullName: 'Rohan Patil (Demo)',
    ward: DEMO_WARD,
    bedNumber: '04',
    nodeUid: 'DEMO-NODE-04',
    notes: '[DEMO] Critical bradycardia and hypoxemia escalation.',
    readings: [
      { agoMs: 20 * HOUR_MS, hr: 68, spo2: 95, sq: 94 },
      { agoMs: 10 * HOUR_MS, hr: 62, spo2: 94, sq: 93 },
      { agoMs: 4 * HOUR_MS, hr: 56, spo2: 93, sq: 91 },
      { agoMs: 90 * MINUTE_MS, hr: 49, spo2: 91, sq: 90 },
      { agoMs: 20 * MINUTE_MS, hr: 46, spo2: 89, sq: 89 },
      { agoMs: 3_000, hr: 44, spo2: 88, sq: 88 },
    ],
  },
  {
    patientCode: 'DEMO-105',
    fullName: 'Sneha Joshi (Demo)',
    ward: DEMO_WARD,
    bedNumber: '05',
    nodeUid: 'DEMO-NODE-05',
    notes: '[DEMO] Earlier transient SpO2 dip resolved; currently stable.',
    readings: [
      { agoMs: 15 * HOUR_MS, hr: 79, spo2: 96, sq: 94 },
      { agoMs: 8 * HOUR_MS, hr: 92, spo2: 90, sq: 90 },
      { agoMs: 4 * HOUR_MS, hr: 81, spo2: 95, sq: 95 },
      { agoMs: 90 * MINUTE_MS, hr: 76, spo2: 97, sq: 96 },
      { agoMs: 25 * MINUTE_MS, hr: 75, spo2: 98, sq: 97 },
      { agoMs: 5_000, hr: 74, spo2: 99, sq: 98 },
    ],
  },
  {
    patientCode: 'DEMO-106',
    fullName: 'Vikram Shah (Demo)',
    ward: DEMO_WARD,
    bedNumber: '06',
    nodeUid: 'DEMO-NODE-06',
    notes: '[DEMO] Wearable sensor signal stale for testing No Signal state.',
    readings: [
      { agoMs: 12 * HOUR_MS, hr: 76, spo2: 96, sq: 92 },
      { agoMs: 5 * HOUR_MS, hr: 75, spo2: 96, sq: 91 },
      { agoMs: 2 * HOUR_MS, hr: 74, spo2: 95, sq: 88 },
      { agoMs: 8 * MINUTE_MS, hr: 74, spo2: 96, sq: 85 },
    ],
  },
  {
    patientCode: 'DEMO-107',
    fullName: 'Kavya More (Demo)',
    ward: DEMO_WARD,
    bedNumber: '07',
    nodeUid: 'DEMO-NODE-07',
    notes: '[DEMO] Elevated HR acknowledged by ward nurse during shift.',
    readings: [
      { agoMs: 10 * HOUR_MS, hr: 82, spo2: 97, sq: 95 },
      { agoMs: 3 * HOUR_MS, hr: 95, spo2: 96, sq: 94 },
      { agoMs: 45 * MINUTE_MS, hr: 104, spo2: 95, sq: 94 },
      { agoMs: 7_000, hr: 106, spo2: 95, sq: 95 },
    ],
  },
];

function refreshExistingDemoTelemetry(db, nurseUsername) {
  let vitalsRefreshed = 0;
  let alertsRestored = 0;

  const findPatientStmt = db.prepare(
    'SELECT id, assigned_device_id FROM patients WHERE patient_code = ? LIMIT 1'
  );
  const findLatestVitalStmt = db.prepare(
    'SELECT id FROM patient_vitals WHERE patient_id = ? ORDER BY recorded_at DESC, id DESC LIMIT 1'
  );
  const updateVitalStmt = db.prepare(
    `UPDATE patient_vitals
     SET heart_rate = ?,
         spo2 = ?,
         signal_quality = ?,
         telemetry_status = ?,
         clinical_status = ?,
         recorded_at = ?,
         received_at = ?
     WHERE id = ?`
  );
  const updateDeviceStmt = db.prepare(
    `UPDATE devices
     SET status = ?,
         last_seen_at = ?,
         updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
     WHERE id = ?`
  );
  const findActiveAlertStmt = db.prepare(
    "SELECT id FROM alerts WHERE patient_id = ? AND alert_type = ? AND status = 'active' LIMIT 1"
  );

  const tx = db.transaction(() => {
    const patientsByCode = new Map();

    for (const spec of DEMO_PATIENT_SPECS) {
      const patient = findPatientStmt.get(spec.patientCode);
      if (!patient) continue;
      patientsByCode.set(spec.patientCode, patient);

      const targetReading = spec.readings[spec.readings.length - 1];
      const recordedAt = isoAgo(targetReading.agoMs);
      const evaluation = evaluateClinicalStatus({
        heartRate: targetReading.hr,
        spo2: targetReading.spo2,
        telemetryStatus: 'valid',
        recordedAt,
      });
      const storedTelemetryStatus = evaluation.isStale ? 'stale' : 'valid';
      const latestVital = findLatestVitalStmt.get(patient.id);

      if (latestVital) {
        updateVitalStmt.run(
          targetReading.hr,
          targetReading.spo2,
          targetReading.sq,
          storedTelemetryStatus,
          evaluation.clinicalStatus,
          recordedAt,
          recordedAt,
          latestVital.id
        );
        vitalsRefreshed += 1;
      }

      if (patient.assigned_device_id) {
        updateDeviceStmt.run(
          evaluation.isStale ? 'stale' : 'online',
          recordedAt,
          patient.assigned_device_id
        );
      }
    }

    for (const alertDef of Object.values(DEMO_ALERT_DEFINITIONS)) {
      const patient = patientsByCode.get(alertDef.patientCode);
      if (!patient) continue;
      const existingActive = findActiveAlertStmt.get(patient.id, alertDef.alertType);
      if (existingActive) continue;

      const latestVital = findLatestVitalStmt.get(patient.id);
      const info = db
        .prepare(
          `INSERT INTO alerts (
            patient_id, vital_reading_id, device_id, alert_type, severity, message, status, triggered_at
          ) VALUES (?, ?, ?, ?, ?, ?, 'active', ?)`
        )
        .run(
          patient.id,
          latestVital?.id || null,
          patient.assigned_device_id || null,
          alertDef.alertType,
          alertDef.severity,
          alertDef.message,
          isoAgo(alertDef.patientCode === 'DEMO-106' ? 7 * MINUTE_MS : 4_000)
        );

      recordActivity({
        userId: null,
        action: 'telemetry_alert_triggered',
        entityType: 'alert',
        patientId: patient.id,
        alertId: info.lastInsertRowid,
        deviceId: patient.assigned_device_id || null,
        metadata: {
          alertType: alertDef.alertType,
          severity: alertDef.severity,
          demo: true,
          refreshed: true,
        },
        ipAddress: '127.0.0.1',
      });
      alertsRestored += 1;
    }
  });

  tx();

  const alertsCountRow = db
    .prepare(
      `SELECT COUNT(*) AS count FROM alerts a
       INNER JOIN patients p ON p.id = a.patient_id
       WHERE p.patient_code LIKE 'DEMO-%'`
    )
    .get();

  return {
    skipped: false,
    refreshed: true,
    patientsCreated: 0,
    patientsRefreshed: DEMO_PATIENT_SPECS.length,
    unassignedDemoNodes: 1,
    vitalsInserted: 0,
    vitalsRefreshed,
    alertsRestored,
    alertsTotal: alertsCountRow?.count || 0,
    attributedStaffUsername: nurseUsername,
  };
}

function getOrCreateDemoDevice(db, spec, parentGatewayId = null, actor = null) {
  const existing = db
    .prepare('SELECT id, device_uid AS deviceUid, device_type AS deviceType, status FROM devices WHERE device_uid = ?')
    .get(spec.deviceUid);

  if (existing) {
    return { device: existing, created: false };
  }

  const created = registerDevice(
    {
      deviceUid: spec.deviceUid,
      deviceName: spec.deviceName,
      deviceType: spec.deviceType,
      parentGatewayId,
      status: spec.status || 'offline',
      firmwareVersion: '1.0.0-demo',
    },
    actor
  );

  return { device: created, created: true };
}

/**
 * Populate idempotent DEMO/DEVELOPMENT data into SQLite using backend services
 * and centralized clinical threshold evaluation rules. Never modifies existing
 * non-demo records or stores credentials/secrets.
 */
export function seedDemoData({ allowProductionDemo = false, refresh = false } = {}) {
  const isProd = process.env.NODE_ENV === 'production';
  if (isProd && !allowProductionDemo && process.env.CONFIRM_DEMO_SEED !== 'yes') {
    throw new Error(
      'Refusing to seed demo data when NODE_ENV=production without CONFIRM_DEMO_SEED=yes'
    );
  }

  const db = getDatabase();
  runMigrations(db);

  // Use existing staff account(s) for audit attribution; never create hardcoded credentials.
  const users = db
    .prepare('SELECT id, username, role FROM users WHERE is_active = 1 ORDER BY id ASC')
    .all();
  const adminUser = users.find((u) => u.role === 'admin') || users[0] || null;
  const nurseUser = users.find((u) => u.role === 'nurse') || adminUser || null;
  const actorAdmin = adminUser ? { userId: adminUser.id, ipAddress: '127.0.0.1' } : null;
  const actorNurse = nurseUser ? { userId: nurseUser.id, ipAddress: '127.0.0.1' } : null;

  // Idempotency guard: if DEMO-101 already exists, do not duplicate seed data.
  const alreadySeeded = db
    .prepare("SELECT id FROM patients WHERE patient_code = 'DEMO-101' LIMIT 1")
    .get();
  if (alreadySeeded && !refresh) {
    return {
      skipped: true,
      refreshed: false,
      reason: 'Demo dataset (DEMO-101..DEMO-107) already exists in database.',
      patientsCreated: 0,
      vitalsInserted: 0,
      alertsTotal: 0,
    };
  }

  if (alreadySeeded && refresh) {
    return refreshExistingDemoTelemetry(db, nurseUser?.username || adminUser?.username || null);
  }

  const { device: gateway } = getOrCreateDemoDevice(
    db,
    {
      deviceUid: DEMO_GATEWAY_UID,
      deviceName: 'Demo Ward 2 ESP32 Gateway',
      deviceType: 'esp32_gateway',
      status: 'online',
    },
    null,
    actorAdmin
  );

  const nodeMap = new Map();
  for (const nodeSpec of DEMO_NODES) {
    const { device } = getOrCreateDemoDevice(
      db,
      { ...nodeSpec, deviceType: 'pro_mini_node' },
      gateway.id,
      actorAdmin
    );
    nodeMap.set(nodeSpec.deviceUid, device);
  }

  // Record realistic login audit trail only if an active staff user already exists.
  if (adminUser) {
    recordActivity({
      userId: adminUser.id,
      action: 'login',
      entityType: 'user',
      metadata: { username: adminUser.username, role: adminUser.role, demo: true },
      ipAddress: '127.0.0.1',
    });
  }
  if (nurseUser && nurseUser.id !== adminUser?.id) {
    recordActivity({
      userId: nurseUser.id,
      action: 'login',
      entityType: 'user',
      metadata: { username: nurseUser.username, role: nurseUser.role, demo: true },
      ipAddress: '127.0.0.1',
    });
  }

  const createdPatients = new Map();
  let vitalsInserted = 0;

  for (const spec of DEMO_PATIENT_SPECS) {
    // Avoid colliding with real patients if a non-demo patient already holds that bed.
    const bedTaken = db
      .prepare("SELECT id FROM patients WHERE ward = ? AND bed_number = ? AND status = 'active'")
      .get(spec.ward, spec.bedNumber);
    const wardToUse = bedTaken ? 'Demo Ward' : spec.ward;

    const node = nodeMap.get(spec.nodeUid);
    const patient = createPatient(
      {
        patientCode: spec.patientCode,
        fullName: spec.fullName,
        ward: wardToUse,
        bedNumber: spec.bedNumber,
        assignedDeviceId: node.id,
        notes: spec.notes,
      },
      actorNurse
    );
    createdPatients.set(spec.patientCode, patient);

    for (const reading of spec.readings) {
      ingestTelemetry(
        {
          nodeUid: spec.nodeUid,
          heartRate: reading.hr,
          spo2: reading.spo2,
          signalQuality: reading.sq,
          recordedAt: isoAgo(reading.agoMs),
        },
        gateway
      );
      vitalsInserted += 1;
    }
  }

  // Update notes on DEMO-104 to generate an authentic patient_updated audit record.
  const demo104 = createdPatients.get('DEMO-104');
  updatePatient(
    demo104.id,
    { notes: '[DEMO] Critical bradycardia and low SpO2 under active nurse review.' },
    actorNurse
  );

  // Lifecycle alerts:
  // - DEMO-105 had a transient low SpO2 reading at 8h ago -> resolve it cleanly if active.
  // - DEMO-107 has an elevated HR warning -> acknowledge it cleanly so Alert History has acknowledged rows.
  // - DEMO-106 has stale telemetry -> record stale warning alert consistent with clinical rules.
  const effectiveActor = actorNurse || { userId: null, ipAddress: '127.0.0.1' };
  const findLatestAlertFor = (patientId, status = 'active') =>
    db
      .prepare('SELECT id, alert_type AS alertType FROM alerts WHERE patient_id = ? AND status = ? ORDER BY id DESC LIMIT 1')
      .get(patientId, status);

  const demo105 = createdPatients.get('DEMO-105');
  const demo105Alert = findLatestAlertFor(demo105.id, 'active');
  if (demo105Alert) {
    resolveAlert(
      demo105Alert.id,
      { note: '[DEMO] SpO2 returned within normal clinical range (>= 92%).' },
      effectiveActor
    );
  }

  const demo107 = createdPatients.get('DEMO-107');
  const demo107Alert = findLatestAlertFor(demo107.id, 'active');
  if (demo107Alert) {
    acknowledgeAlert(
      demo107Alert.id,
      { note: '[DEMO] Nurse assessing mild sinus tachycardia.' },
      effectiveActor
    );
  }

  // Ensure DEMO-106 has a persistent telemetry_stale warning alert in alerts table
  const demo106 = createdPatients.get('DEMO-106');
  const existingStaleAlert = findLatestAlertFor(demo106.id, 'active');
  if (!existingStaleAlert) {
    const latestVital106 = db
      .prepare('SELECT id FROM patient_vitals WHERE patient_id = ? ORDER BY recorded_at DESC, id DESC LIMIT 1')
      .get(demo106.id);
    const staleNode = nodeMap.get('DEMO-NODE-06');
    const info = db
      .prepare(
        `INSERT INTO alerts (
          patient_id, vital_reading_id, device_id, alert_type, severity, message, status, triggered_at
        ) VALUES (?, ?, ?, 'telemetry_stale', 'warning', 'No recent telemetry signal received from bedside sensor', 'active', ?)`
      )
      .run(demo106.id, latestVital106?.id || null, staleNode.id, isoAgo(7 * MINUTE_MS));

    recordActivity({
      userId: null,
      action: 'telemetry_alert_triggered',
      entityType: 'alert',
      patientId: demo106.id,
      alertId: info.lastInsertRowid,
      deviceId: staleNode.id,
      metadata: { alertType: 'telemetry_stale', severity: 'warning', demo: true },
      ipAddress: '127.0.0.1',
    });
  }

  const alertsCountRow = db
    .prepare(
      `SELECT COUNT(*) AS count FROM alerts a
       INNER JOIN patients p ON p.id = a.patient_id
       WHERE p.patient_code LIKE 'DEMO-%'`
    )
    .get();

  return {
    skipped: false,
    patientsCreated: createdPatients.size,
    unassignedDemoNodes: 1,
    vitalsInserted,
    alertsTotal: alertsCountRow?.count || 0,
    attributedStaffUsername: nurseUser?.username || adminUser?.username || null,
  };
}

const isDirectExecution =
  process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href;

if (isDirectExecution) {
  const allowProdFlag = process.argv.includes('--allow-production-demo');
  const refreshFlag = process.argv.includes('--refresh');
  try {
    const summary = seedDemoData({
      allowProductionDemo: allowProdFlag,
      refresh: refreshFlag,
    });
    if (summary.skipped) {
      console.log(`[demo-seed] ${summary.reason}`);
    } else if (summary.refreshed) {
      console.log(
        `[demo-seed] Refreshed ${summary.patientsRefreshed} demo patients (${summary.vitalsRefreshed} latest vitals updated, ${summary.alertsRestored} active alerts restored, ${summary.alertsTotal} total demo alerts).`
      );
    } else {
      console.log(
        `[demo-seed] Seeded ${summary.patientsCreated} demo patients (+${summary.unassignedDemoNodes} unassigned node), ${summary.vitalsInserted} historical vitals, and ${summary.alertsTotal} clinical alerts.`
      );
      if (!summary.attributedStaffUsername) {
        console.log(
          '[demo-seed] Note: No active user existed yet; create an admin with "npm run create-admin" to sign in.'
        );
      }
    }
  } catch (err) {
    console.error('[demo-seed] Failed:', err.message);
    process.exitCode = 1;
  } finally {
    closeDatabase();
  }
}
