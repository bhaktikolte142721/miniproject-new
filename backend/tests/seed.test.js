import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, test } from 'node:test';

const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-seed-test-'));
const dbPath = path.join(tempDir, 'seed_test.db');

process.env.NODE_ENV = 'development';
process.env.DATABASE_PATH = dbPath;

const { closeDatabase, getDatabase } = await import('../src/db/connection.js');
const { runMigrations } = await import('../src/db/migrate.js');
const { seedDemoData } = await import('../src/db/seedDemoData.js');
const { createUser } = await import('../src/services/authService.js');

before(async () => {
  const db = getDatabase();
  runMigrations(db);
  await createUser({
    username: 'demo.nurse',
    fullName: 'Demo Nurse',
    password: 'DemoPassword123!',
    role: 'nurse',
  });
});

after(() => {
  closeDatabase();
  fs.rmSync(tempDir, { recursive: true, force: true });
});

test('seedDemoData creates controlled demo ward records idempotently without duplicates', () => {
  const first = seedDemoData();
  assert.equal(first.skipped, false);
  assert.equal(first.patientsCreated, 7);
  assert.ok(first.vitalsInserted >= 30);
  assert.ok(first.alertsTotal >= 3);

  const db = getDatabase();
  const patientCountAfterFirst = db.prepare('SELECT COUNT(*) AS c FROM patients').get().c;
  const vitalCountAfterFirst = db.prepare('SELECT COUNT(*) AS c FROM patient_vitals').get().c;
  const alertCountAfterFirst = db.prepare('SELECT COUNT(*) AS c FROM alerts').get().c;
  const activityCountAfterFirst = db.prepare('SELECT COUNT(*) AS c FROM nurse_activity').get().c;

  // Verify normal, critical, and stale clinical classifications match clinical rules
  const normalPatient = db
    .prepare(
      `SELECT pv.heart_rate, pv.spo2, pv.clinical_status, pv.telemetry_status
       FROM patients p
       JOIN patient_vitals pv ON pv.patient_id = p.id
       WHERE p.patient_code = 'DEMO-101'
       ORDER BY pv.recorded_at DESC, pv.id DESC LIMIT 1`
    )
    .get();
  assert.equal(normalPatient.clinical_status, 'normal');
  assert.equal(normalPatient.telemetry_status, 'valid');

  const criticalPatient = db
    .prepare(
      `SELECT pv.heart_rate, pv.spo2, pv.clinical_status, pv.telemetry_status
       FROM patients p
       JOIN patient_vitals pv ON pv.patient_id = p.id
       WHERE p.patient_code = 'DEMO-104'
       ORDER BY pv.recorded_at DESC, pv.id DESC LIMIT 1`
    )
    .get();
  assert.equal(criticalPatient.clinical_status, 'abnormal');
  assert.equal(criticalPatient.heart_rate < 50, true);
  assert.equal(criticalPatient.spo2 < 92, true);

  const stalePatient = db
    .prepare(
      `SELECT pv.clinical_status, pv.telemetry_status
       FROM patients p
       JOIN patient_vitals pv ON pv.patient_id = p.id
       WHERE p.patient_code = 'DEMO-106'
       ORDER BY pv.recorded_at DESC, pv.id DESC LIMIT 1`
    )
    .get();
  assert.equal(stalePatient.clinical_status, 'unknown');
  assert.equal(stalePatient.telemetry_status, 'stale');

  // Verify alert lifecycle coverage (active, acknowledged, resolved)
  const statuses = db
    .prepare('SELECT DISTINCT status FROM alerts')
    .all()
    .map((r) => r.status);
  assert.ok(statuses.includes('active'));
  assert.ok(statuses.includes('acknowledged'));
  assert.ok(statuses.includes('resolved'));

  // Re-running seedDemoData must be completely idempotent
  const second = seedDemoData();
  assert.equal(second.skipped, true);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM patients').get().c, patientCountAfterFirst);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM patient_vitals').get().c, vitalCountAfterFirst);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM alerts').get().c, alertCountAfterFirst);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM nurse_activity').get().c, activityCountAfterFirst);

  // Refresh mode updates timestamps without duplicating patients, vitals, or alerts
  const refreshed = seedDemoData({ refresh: true });
  assert.equal(refreshed.refreshed, true);
  assert.equal(refreshed.patientsCreated, 0);
  assert.equal(refreshed.vitalsInserted, 0);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM patients').get().c, patientCountAfterFirst);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM patient_vitals').get().c, vitalCountAfterFirst);
  assert.equal(db.prepare('SELECT COUNT(*) AS c FROM alerts').get().c, alertCountAfterFirst);
});
