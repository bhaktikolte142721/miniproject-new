import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import jwt from 'jsonwebtoken';
import WebSocket from 'ws';

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const backendRoot = path.resolve(__dirname, '..');

let tempDir;
let tempDbPath;
let serverProc;
let baseUrl;
let wsUrl;
let testPort;

// Ephemeral per-run test secrets generated at runtime (never hardcoded)
const adminUsername = 'test_admin';
const adminPassword = `Adm-${crypto.randomBytes(12).toString('hex')}`;
const nurseUsername = 'test_nurse';
const nursePassword = `Nrs-${crypto.randomBytes(12).toString('hex')}`;
const jwtSecret = crypto.randomBytes(32).toString('hex');
const gatewayIngestKey = crypto.randomBytes(24).toString('hex');

async function request(urlPath, { method = 'GET', token = null, headers = {}, body = undefined } = {}) {
  const reqHeaders = { ...headers };
  if (token) {
    reqHeaders.Authorization = `Bearer ${token}`;
  }
  if (body !== undefined) {
    reqHeaders['Content-Type'] = 'application/json';
  }
  const res = await fetch(`${baseUrl}${urlPath}`, {
    method,
    headers: reqHeaders,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  const json = text ? JSON.parse(text) : null;
  return { status: res.status, headers: res.headers, json, raw: text };
}

before(async () => {
  tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-ward-test-'));
  tempDbPath = path.join(tempDir, 'test_sentinel.db');
  testPort = 3400 + Math.floor(Math.random() * 500);
  baseUrl = `http://127.0.0.1:${testPort}`;
  wsUrl = `ws://127.0.0.1:${testPort}/ws`;

  const childEnv = {
    ...process.env,
    NODE_ENV: 'test',
    HOST: '127.0.0.1',
    PORT: String(testPort),
    DATABASE_PATH: tempDbPath,
    JWT_SECRET: jwtSecret,
    JWT_EXPIRES_IN: '1h',
    TELEMETRY_STALE_SECONDS: '30',
    CORS_ORIGIN: 'http://localhost:5173',
  };

  // Bootstrap initial admin via CLI helper against temporary DB
  await execFileAsync(process.execPath, ['src/db/createAdmin.js'], {
    cwd: backendRoot,
    env: {
      ...childEnv,
      ADMIN_USERNAME: adminUsername,
      ADMIN_PASSWORD: adminPassword,
      ADMIN_FULL_NAME: 'Test Administrator',
      ADMIN_EMAIL: 'admin@test.local',
    },
  });

  // Start backend server
  serverProc = spawn(process.execPath, ['src/server.js'], {
    cwd: backendRoot,
    env: childEnv,
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  await new Promise((resolve, reject) => {
    let stdout = '';
    let stderr = '';
    serverProc.stdout.on('data', (chunk) => {
      stdout += chunk.toString();
      if (stdout.includes('listening on')) resolve();
    });
    serverProc.stderr.on('data', (chunk) => {
      stderr += chunk.toString();
    });
    serverProc.on('exit', (code) => {
      reject(new Error(`Server exited early (${code}): ${stderr}`));
    });
    setTimeout(() => reject(new Error(`Server startup timeout. stderr=${stderr}`)), 8000);
  });
});

after(async () => {
  if (serverProc && !serverProc.killed) {
    serverProc.kill('SIGTERM');
    await new Promise((resolve) => serverProc.on('exit', resolve));
  }
  if (tempDir && fs.existsSync(tempDir)) {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test('End-to-end backend auth, RBAC, CRUD, telemetry, clinical logic, alerts, audit, and WebSocket events', async () => {
  // 1 & 2. Public health check returns minimal fields without internal disclosure
  const health = await request('/api/health', {
    headers: { Origin: 'http://localhost:5173' },
  });
  assert.equal(health.status, 200);
  assert.equal(health.headers.get('access-control-allow-origin'), 'http://localhost:5173');
  assert.equal(health.headers.get('x-content-type-options'), 'nosniff');
  assert.equal(health.headers.get('x-frame-options'), 'DENY');
  assert.equal(health.headers.get('referrer-policy'), 'no-referrer');
  assert.equal(health.headers.get('cross-origin-resource-policy'), 'cross-origin');
  assert.equal(
    health.headers.get('content-security-policy'),
    "default-src 'none'; frame-ancestors 'none'"
  );
  assert.equal(health.headers.get('x-powered-by'), null);
  assert.deepEqual(Object.keys(health.json).sort(), ['database', 'ok', 'service', 'status']);
  assert.equal(health.json.ok, true);
  assert.equal(health.json.status, 'healthy');
  assert.equal(health.json.service, 'sentinel-ward-backend');
  assert.deepEqual(health.json.database, { connected: true });
  assert.equal('environment' in health.json, false);
  assert.equal('uptimeSeconds' in health.json, false);
  assert.equal('timestamp' in health.json, false);
  assert.equal('realtime' in health.json, false);
  assert.equal('clinicalThresholds' in health.json, false);

  // Unauthenticated /api/health/details rejection
  const unauthHealthDetails = await request('/api/health/details');
  assert.equal(unauthHealthDetails.status, 401);

  // 5. Invalid login rejection
  const badLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: 'wrong-password' },
  });
  assert.equal(badLogin.status, 401);
  assert.equal(badLogin.json.error.code, 'INVALID_CREDENTIALS');

  // 6. Unauthenticated /api/auth/me rejection
  const unauthMe = await request('/api/auth/me');
  assert.equal(unauthMe.status, 401);

  // 4. Admin login success & no secret leakage
  const adminLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: adminPassword },
  });
  assert.equal(adminLogin.status, 200);
  assert.ok(adminLogin.json.token);
  assert.equal(adminLogin.json.user.role, 'admin');
  assert.equal('password_hash' in adminLogin.json.user, false);
  assert.equal('passwordHash' in adminLogin.json.user, false);
  const adminToken = adminLogin.json.token;

  // 6. Authenticated /api/auth/me and admin-only /api/health/details
  const adminMe = await request('/api/auth/me', { token: adminToken });
  assert.equal(adminMe.status, 200);
  assert.equal(adminMe.json.user.username, adminUsername);

  const adminHealthDetails = await request('/api/health/details', { token: adminToken });
  assert.equal(adminHealthDetails.status, 200);
  assert.equal(adminHealthDetails.json.ok, true);
  assert.equal(adminHealthDetails.json.database.connected, true);
  assert.equal(adminHealthDetails.json.database.foreignKeysEnabled, true);
  assert.equal(adminHealthDetails.json.database.appliedMigrationsCount, 4);
  assert.equal(
    adminHealthDetails.json.database.latestMigration,
    '004_push_registrations.sql'
  );
  assert.equal('databasePath' in adminHealthDetails.json.database, false);
  assert.ok(adminHealthDetails.json.realtime);
  assert.ok(adminHealthDetails.json.clinicalThresholds);

  // 3. Admin creates nurse user
  const createNurse = await request('/api/users', {
    method: 'POST',
    token: adminToken,
    body: {
      username: nurseUsername,
      fullName: 'Test Ward Nurse',
      email: 'nurse@test.local',
      password: nursePassword,
      role: 'nurse',
    },
  });
  assert.equal(createNurse.status, 201);
  assert.equal(createNurse.json.user.role, 'nurse');
  assert.equal(createNurse.raw.includes(nursePassword), false);
  assert.equal('password_hash' in createNurse.json.user, false);
  const nurseUserId = createNurse.json.user.id;

  // Nurse login
  const nurseLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: nurseUsername, password: nursePassword },
  });
  assert.equal(nurseLogin.status, 200);
  const nurseToken = nurseLogin.json.token;

  // 7. Role protection: nurse cannot access admin user creation or device registration
  const nurseCreateUserDenied = await request('/api/users', {
    method: 'POST',
    token: nurseToken,
    body: {
      username: 'blocked_user',
      fullName: 'Blocked',
      password: 'StrongPassword123',
      role: 'nurse',
    },
  });
  assert.equal(nurseCreateUserDenied.status, 403);
  assert.equal(nurseCreateUserDenied.json.error.code, 'FORBIDDEN_ROLE');

  const nurseHealthDetailsDenied = await request('/api/health/details', { token: nurseToken });
  assert.equal(nurseHealthDetailsDenied.status, 403);
  assert.equal(nurseHealthDetailsDenied.json.error.code, 'FORBIDDEN_ROLE');

  const nurseRegisterDeviceDenied = await request('/api/devices', {
    method: 'POST',
    token: nurseToken,
    body: {
      deviceUid: 'ESP32-DENIED',
      deviceName: 'Denied',
      deviceType: 'esp32_gateway',
    },
  });
  assert.equal(nurseRegisterDeviceDenied.status, 403);

  // Admin registers ESP32 gateway + Arduino Pro Mini node (ingest key never exposed)
  const gwRes = await request('/api/devices', {
    method: 'POST',
    token: adminToken,
    body: {
      deviceUid: 'ESP32-GW-01',
      deviceName: 'Ward A Gateway',
      deviceType: 'esp32_gateway',
      firmwareVersion: '1.0.0',
      ingestKey: gatewayIngestKey,
    },
  });
  assert.equal(gwRes.status, 201);
  assert.equal(gwRes.json.device.hasIngestKey, true);
  assert.equal(gwRes.raw.includes(gatewayIngestKey), false);
  assert.equal('ingest_key_hash' in gwRes.json.device, false);
  const gatewayId = gwRes.json.device.id;

  const nodeRes = await request('/api/devices', {
    method: 'POST',
    token: adminToken,
    body: {
      deviceUid: 'NODE-PM-01',
      deviceName: 'Bed A-01 Sensor Node',
      deviceType: 'pro_mini_node',
      parentGatewayId: gatewayId,
      firmwareVersion: '1.0.0',
    },
  });
  assert.equal(nodeRes.status, 201);
  const nodeId = nodeRes.json.device.id;

  // Nurse can list devices safely
  const devicesList = await request('/api/devices', { token: nurseToken });
  assert.equal(devicesList.status, 200);
  assert.equal(devicesList.json.devices.length, 2);
  assert.equal(devicesList.raw.includes(gatewayIngestKey), false);

  // 8. Patient CRUD
  const createPatientRes = await request('/api/patients', {
    method: 'POST',
    token: nurseToken,
    body: {
      patientCode: 'PAT-1001',
      fullName: 'Test Patient Alpha',
      ward: 'Ward A',
      bedNumber: 'A-01',
      assignedDeviceId: nodeId,
      notes: 'Initial observation',
    },
  });
  assert.equal(createPatientRes.status, 201);
  const patientId = createPatientRes.json.patient.id;

  const getPatientRes = await request(`/api/patients/${patientId}`, { token: nurseToken });
  assert.equal(getPatientRes.status, 200);
  assert.equal(getPatientRes.json.patient.assignedDevice.deviceUid, 'NODE-PM-01');

  const patchPatientRes = await request(`/api/patients/${patientId}`, {
    method: 'PATCH',
    token: nurseToken,
    body: { bedNumber: 'A-02', notes: 'Moved to bed A-02' },
  });
  assert.equal(patchPatientRes.status, 200);
  assert.equal(patchPatientRes.json.patient.bedNumber, 'A-02');

  // SQL LIKE wildcards in search are escaped literally
  const literalTargetRes = await request('/api/patients', {
    method: 'POST',
    token: nurseToken,
    body: {
      patientCode: 'PAT_2002',
      fullName: 'Literal 100% Check',
      ward: 'Ward A',
      bedNumber: 'A-09',
    },
  });
  assert.equal(literalTargetRes.status, 201);

  const percentSearch = await request('/api/patients?search=%25', { token: nurseToken });
  assert.equal(percentSearch.status, 200);
  assert.deepEqual(
    percentSearch.json.patients.map((p) => p.patientCode),
    ['PAT_2002']
  );

  const underscoreSearch = await request('/api/patients?search=_', { token: nurseToken });
  assert.equal(underscoreSearch.status, 200);
  assert.deepEqual(
    underscoreSearch.json.patients.map((p) => p.patientCode),
    ['PAT_2002']
  );

  // Clean up literal test patient status so downstream active-patient assertions remain focused
  await request(`/api/patients/${literalTargetRes.json.patient.id}/status`, {
    method: 'PATCH',
    token: nurseToken,
    body: { status: 'inactive' },
  });

  // 18. Invalid request rejection
  const badPatientId = await request('/api/patients/not-an-id', { token: nurseToken });
  assert.equal(badPatientId.status, 400);
  assert.equal(badPatientId.json.error.code, 'VALIDATION_ERROR');

  const badLimit = await request('/api/vitals?limit=9999', { token: nurseToken });
  assert.equal(badLimit.status, 400);

  const badDateRange = await request('/api/activity?from=not-a-date', { token: nurseToken });
  assert.equal(badDateRange.status, 400);

  // 13. Device authentication rejection checks
  const noDeviceToken = await request('/api/telemetry/ingest', {
    method: 'POST',
    body: { gatewayUid: 'ESP32-GW-01', nodeUid: 'NODE-PM-01', heartRate: 72, spo2: 98 },
  });
  assert.equal(noDeviceToken.status, 401);

  const wrongDeviceToken = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': 'wrong-token' },
    body: { gatewayUid: 'ESP32-GW-01', nodeUid: 'NODE-PM-01', heartRate: 72, spo2: 98 },
  });
  assert.equal(wrongDeviceToken.status, 401);

  const unknownGateway = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: { gatewayUid: 'ESP32-UNKNOWN', nodeUid: 'NODE-PM-01', heartRate: 72, spo2: 98 },
  });
  assert.equal(unknownGateway.status, 401);

  // 14. Telemetry validation rejection checks
  const invalidVitalRange = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: { gatewayUid: 'ESP32-GW-01', nodeUid: 'NODE-PM-01', heartRate: 450, spo2: 98 },
  });
  assert.equal(invalidVitalRange.status, 400);

  const unknownPatient = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: { gatewayUid: 'ESP32-GW-01', nodeUid: 'NODE-PM-01', patientId: 99999, heartRate: 75, spo2: 98 },
  });
  assert.equal(unknownPatient.status, 404);

  // 17. Connect authenticated WebSocket client to capture live events
  const wsEvents = [];
  const ws = new WebSocket(wsUrl, {
    headers: { Authorization: `Bearer ${nurseToken}` },
  });
  await new Promise((resolve, reject) => {
    ws.on('open', resolve);
    ws.on('error', reject);
  });
  ws.on('message', (data) => {
    wsEvents.push(JSON.parse(data.toString()));
  });

  // 15. Normal telemetry ingestion
  const normalIngest = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: {
      gatewayUid: 'ESP32-GW-01',
      nodeUid: 'NODE-PM-01',
      heartRate: 76,
      spo2: 98,
      signalQuality: 95,
    },
  });
  assert.equal(normalIngest.status, 201);
  assert.equal(normalIngest.json.vital.clinicalStatus, 'normal');
  assert.equal(normalIngest.json.triggeredAlerts.length, 0);

  // 15 & 16. Abnormal telemetry ingestion (HR < 50 & SpO2 < 92, plus HR > 100) triggers critical alerts
  const abnormalIngest = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: {
      gatewayUid: 'ESP32-GW-01',
      nodeUid: 'NODE-PM-01',
      heartRate: 44,
      spo2: 88,
      signalQuality: 90,
    },
  });
  assert.equal(abnormalIngest.status, 201);
  assert.equal(abnormalIngest.json.vital.clinicalStatus, 'abnormal');
  assert.equal(abnormalIngest.json.triggeredAlerts.length, 2);
  const alertTypes = abnormalIngest.json.triggeredAlerts.map((a) => a.alertType).sort();
  assert.deepEqual(alertTypes, ['heart_rate_low', 'spo2_low']);

  const highHrIngest = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: {
      gatewayUid: 'ESP32-GW-01',
      nodeUid: 'NODE-PM-01',
      heartRate: 118,
      spo2: 96,
      signalQuality: 92,
    },
  });
  assert.equal(highHrIngest.status, 201);
  assert.equal(highHrIngest.json.vital.clinicalStatus, 'abnormal');
  assert.equal(highHrIngest.json.triggeredAlerts.length, 1);
  assert.equal(highHrIngest.json.triggeredAlerts[0].alertType, 'heart_rate_high');

  // Missing/stale telemetry must NOT be treated as normal
  const missingIngest = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: {
      gatewayUid: 'ESP32-GW-01',
      nodeUid: 'NODE-PM-01',
      heartRate: null,
      spo2: 97,
    },
  });
  assert.equal(missingIngest.status, 201);
  assert.equal(missingIngest.json.vital.telemetryStatus, 'partial');
  assert.equal(missingIngest.json.vital.clinicalStatus, 'unknown');
  assert.notEqual(missingIngest.json.vital.clinicalStatus, 'normal');

  const staleIngest = await request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: {
      gatewayUid: 'ESP32-GW-01',
      nodeUid: 'NODE-PM-01',
      heartRate: 74,
      spo2: 98,
      recordedAt: new Date(Date.now() - 120_000).toISOString(),
    },
  });
  assert.equal(staleIngest.status, 201);
  assert.equal(staleIngest.json.vital.telemetryStatus, 'stale');
  assert.equal(staleIngest.json.vital.clinicalStatus, 'unknown');

  // 9. Vital history retrieval
  const patientVitals = await request(`/api/patients/${patientId}/vitals?limit=10`, {
    token: nurseToken,
  });
  assert.equal(patientVitals.status, 200);
  assert.equal(patientVitals.json.vitals.length, 5);

  const filteredVitals = await request('/api/vitals?clinicalStatus=abnormal&limit=10', {
    token: nurseToken,
  });
  assert.equal(filteredVitals.status, 200);
  assert.equal(filteredVitals.json.vitals.length, 2);

  // 10 & 11. Alert acknowledgement and resolution
  const alertsRes = await request(`/api/alerts?patientId=${patientId}&status=active`, {
    token: nurseToken,
  });
  assert.equal(alertsRes.status, 200);
  assert.ok(alertsRes.json.alerts.length >= 2);
  const targetAlertId = alertsRes.json.alerts[0].id;

  const ackRes = await request(`/api/alerts/${targetAlertId}/acknowledge`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Nurse checking bedside monitor' },
  });
  assert.equal(ackRes.status, 200);
  assert.equal(ackRes.json.alert.status, 'acknowledged');
  assert.equal(ackRes.json.alert.acknowledgedBy, nurseUserId);

  const resolveRes = await request(`/api/alerts/${targetAlertId}/resolve`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Patient stabilized and sensor repositioned' },
  });
  assert.equal(resolveRes.status, 200);
  assert.equal(resolveRes.json.alert.status, 'resolved');
  assert.equal(resolveRes.json.alert.resolvedBy, nurseUserId);

  // Update device status as admin -> emits device_status WS event
  const devPatchRes = await request(`/api/devices/${nodeId}`, {
    method: 'PATCH',
    token: adminToken,
    body: { status: 'maintenance' },
  });
  assert.equal(devPatchRes.status, 200);

  // Allow brief tick for WebSocket delivery
  await new Promise((resolve) => setTimeout(resolve, 100));
  ws.close();

  // 17. Verify all WebSocket event types arrived
  const receivedTypes = new Set(wsEvents.map((e) => e.type));
  assert.equal(receivedTypes.has('connection_ack'), true);
  assert.equal(receivedTypes.has('vitals_update'), true);
  assert.equal(receivedTypes.has('critical_alarm'), true);
  assert.equal(receivedTypes.has('alarm_acknowledged'), true);
  assert.equal(receivedTypes.has('alarm_resolved'), true);
  assert.equal(receivedTypes.has('device_status'), true);

  // 12 & 19. Verify persistent nurse_activity audit logs & zero secret leakage
  const activityRes = await request('/api/activity?limit=50', { token: nurseToken });
  assert.equal(activityRes.status, 200);
  const actions = new Set(activityRes.json.activity.map((a) => a.action));
  assert.equal(actions.has('login'), true);
  assert.equal(actions.has('patient_created'), true);
  assert.equal(actions.has('patient_updated'), true);
  assert.equal(actions.has('alert_acknowledged'), true);
  assert.equal(actions.has('alert_resolved'), true);
  assert.equal(actions.has('device_registered'), true);
  assert.equal(actions.has('telemetry_alert_triggered'), true);
  assert.equal(activityRes.raw.includes(adminPassword), false);
  assert.equal(activityRes.raw.includes(nursePassword), false);
  assert.equal(activityRes.raw.includes(gatewayIngestKey), false);
  assert.equal(activityRes.raw.includes(jwtSecret), false);

  // Patient status change (discharge)
  const dischargeRes = await request(`/api/patients/${patientId}/status`, {
    method: 'PATCH',
    token: nurseToken,
    body: { status: 'discharged' },
  });
  assert.equal(dischargeRes.status, 200);
  assert.equal(dischargeRes.json.patient.status, 'discharged');

  // 5 & 6. Logout revokes token immediately & inactive users are rejected
  const logoutRes = await request('/api/auth/logout', {
    method: 'POST',
    token: nurseToken,
  });
  assert.equal(logoutRes.status, 200);

  const revokedMeRes = await request('/api/auth/me', { token: nurseToken });
  assert.equal(revokedMeRes.status, 401);
  assert.equal(revokedMeRes.json.error.code, 'TOKEN_REVOKED');

  const deactivateRes = await request(`/api/users/${nurseUserId}/status`, {
    method: 'PATCH',
    token: adminToken,
    body: { isActive: false },
  });
  assert.equal(deactivateRes.status, 200);
  assert.equal(deactivateRes.json.user.isActive, false);

  const inactiveLoginRes = await request('/api/auth/login', {
    method: 'POST',
    body: { username: nurseUsername, password: nursePassword },
  });
  assert.equal(inactiveLoginRes.status, 401);
  assert.equal(inactiveLoginRes.json.error.code, 'INVALID_CREDENTIALS');
  assert.equal(inactiveLoginRes.json.error.message, 'Invalid username or password.');
});

test('WebSocket /ws enforces JWT authentication at HTTP upgrade boundary', async () => {
  async function expectRejectedUpgrade(url, protocolsOrOptions) {
    const events = [];
    const statusCode = await new Promise((resolve, reject) => {
      const socket = Array.isArray(protocolsOrOptions)
        ? new WebSocket(url, protocolsOrOptions)
        : new WebSocket(url, protocolsOrOptions);
      let settled = false;
      socket.on('message', (data) => events.push(data.toString()));
      socket.once('open', () => {
        if (!settled) {
          settled = true;
          socket.close();
          reject(new Error('Expected WebSocket upgrade to be rejected, but it opened'));
        }
      });
      socket.once('unexpected-response', (_req, res) => {
        if (!settled) {
          settled = true;
          res.resume();
          resolve(res.statusCode);
        }
      });
      socket.once('error', (err) => {
        if (!settled) {
          settled = true;
          reject(err);
        }
      });
    });
    assert.equal(events.length, 0);
    return statusCode;
  }

  // Create a fresh active nurse for isolated WS auth tests
  const wsNurseUsername = 'ws_auth_nurse';
  const wsNursePassword = `WsN-${crypto.randomBytes(10).toString('hex')}`;
  const adminLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: adminPassword },
  });
  assert.equal(adminLogin.status, 200);
  const activeAdminToken = adminLogin.json.token;

  const createWsNurse = await request('/api/users', {
    method: 'POST',
    token: activeAdminToken,
    body: {
      username: wsNurseUsername,
      fullName: 'WS Auth Nurse',
      password: wsNursePassword,
      role: 'nurse',
    },
  });
  assert.equal(createWsNurse.status, 201);
  const wsNurseId = createWsNurse.json.user.id;

  const nurseLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: wsNurseUsername, password: wsNursePassword },
  });
  assert.equal(nurseLogin.status, 200);
  const activeNurseToken = nurseLogin.json.token;

  // 1. Unauthenticated connection -> rejected 401
  assert.equal(await expectRejectedUpgrade(wsUrl), 401);

  // 2. Token passed in URL query string without auth header/subprotocol -> rejected 401
  assert.equal(await expectRejectedUpgrade(`${wsUrl}?token=${activeNurseToken}`), 401);

  // 3. Invalid JWT -> rejected 401
  assert.equal(
    await expectRejectedUpgrade(wsUrl, { headers: { Authorization: 'Bearer not.a.valid.jwt' } }),
    401
  );

  // 4. Expired JWT -> rejected 401
  const expiredToken = jwt.sign(
    { sub: String(wsNurseId), username: wsNurseUsername, role: 'nurse' },
    jwtSecret,
    { expiresIn: -10, jwtid: crypto.randomUUID() }
  );
  assert.equal(
    await expectRejectedUpgrade(wsUrl, { headers: { Authorization: `Bearer ${expiredToken}` } }),
    401
  );

  // Legacy browser credentials in the subprotocol are no longer accepted.
  assert.equal(
    await expectRejectedUpgrade(wsUrl, ['sentinel-auth', `sentinel-bearer.${activeNurseToken}`]),
    401
  );

  // 6. Admin Bearer header auth -> accepted & receives connection_ack
  const adminWs = new WebSocket(wsUrl, {
    headers: { Authorization: `Bearer ${activeAdminToken}` },
  });
  const adminAck = await new Promise((resolve, reject) => {
    adminWs.once('error', reject);
    adminWs.once('message', (raw) => resolve(JSON.parse(raw.toString())));
  });
  assert.equal(adminAck.type, 'connection_ack');
  adminWs.close();

  // 7. Revoked JWT after logout -> rejected 401
  const wsNurseLogout = await request('/api/auth/logout', {
    method: 'POST',
    token: activeNurseToken,
  });
  assert.equal(wsNurseLogout.status, 200);
  assert.equal(
    await expectRejectedUpgrade(wsUrl, { headers: { Authorization: `Bearer ${activeNurseToken}` } }),
    401
  );
  assert.equal(
    await expectRejectedUpgrade(wsUrl, ['sentinel-auth', `sentinel-bearer.${activeNurseToken}`]),
    401
  );

  // 8. Inactive user with otherwise valid JWT -> rejected 403
  const nurseLogin2 = await request('/api/auth/login', {
    method: 'POST',
    body: { username: wsNurseUsername, password: wsNursePassword },
  });
  assert.equal(nurseLogin2.status, 200);
  const tokenBeforeDisable = nurseLogin2.json.token;

  const disableRes = await request(`/api/users/${wsNurseId}/status`, {
    method: 'PATCH',
    token: activeAdminToken,
    body: { isActive: false },
  });
  assert.equal(disableRes.status, 200);
  assert.equal(
    await expectRejectedUpgrade(wsUrl, {
      headers: { Authorization: `Bearer ${tokenBeforeDisable}` },
    }),
    403
  );
});

test('POST /api/auth/login enforces rate limiting and prevents account-status enumeration', async () => {
  const rlDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-ward-login-rl-'));
  const rlDbPath = path.join(rlDir, 'rl_test.db');
  const rlPort = 4300 + Math.floor(Math.random() * 400);
  const rlBaseUrl = `http://127.0.0.1:${rlPort}`;
  const rlSecret = crypto.randomBytes(32).toString('hex');
  const rlAdminUser = 'rl_admin';
  const rlAdminPass = `RlAdm-${crypto.randomBytes(10).toString('hex')}`;
  const rlNurseUser = 'rl_nurse';
  const rlNursePass = `RlNrs-${crypto.randomBytes(10).toString('hex')}`;
  const rlInactiveUser = 'rl_inactive';
  const rlInactivePass = `RlIna-${crypto.randomBytes(10).toString('hex')}`;

  const rlEnv = {
    ...process.env,
    NODE_ENV: 'test',
    HOST: '127.0.0.1',
    PORT: String(rlPort),
    DATABASE_PATH: rlDbPath,
    JWT_SECRET: rlSecret,
    JWT_EXPIRES_IN: '1h',
    CORS_ORIGIN: 'http://localhost:5173',
    LOGIN_RATE_LIMIT_WINDOW_MS: '1500',
    LOGIN_RATE_LIMIT_MAX_ATTEMPTS: '3',
    LOGIN_RATE_LIMIT_IP_MAX_ATTEMPTS: '6',
  };

  await execFileAsync(process.execPath, ['src/db/createAdmin.js'], {
    cwd: backendRoot,
    env: {
      ...rlEnv,
      ADMIN_USERNAME: rlAdminUser,
      ADMIN_PASSWORD: rlAdminPass,
      ADMIN_FULL_NAME: 'Rate Limit Admin',
    },
  });

  const proc = spawn(process.execPath, ['src/server.js'], {
    cwd: backendRoot,
    env: rlEnv,
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  try {
    await new Promise((resolve, reject) => {
      let stderr = '';
      const timer = setTimeout(() => reject(new Error(`Timed out starting RL test server: ${stderr}`)), 10000);
      proc.stdout.on('data', (chunk) => {
        if (chunk.toString().includes('listening on http://')) {
          clearTimeout(timer);
          resolve();
        }
      });
      proc.stderr.on('data', (chunk) => {
        stderr += chunk.toString();
      });
      proc.once('exit', (code) => {
        clearTimeout(timer);
        reject(new Error(`RL server exited early (${code}): ${stderr}`));
      });
    });

    async function rlReq(urlPath, { method = 'GET', token = null, body = undefined } = {}) {
      const headers = {};
      if (token) headers.Authorization = `Bearer ${token}`;
      if (body !== undefined) headers['Content-Type'] = 'application/json';
      const res = await fetch(`${rlBaseUrl}${urlPath}`, {
        method,
        headers,
        body: body !== undefined ? JSON.stringify(body) : undefined,
      });
      const raw = await res.text();
      return {
        status: res.status,
        headers: res.headers,
        json: raw ? JSON.parse(raw) : null,
        raw,
      };
    }

    // Seed active & inactive nurse accounts
    const adminLogin = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: rlAdminUser, password: rlAdminPass },
    });
    assert.equal(adminLogin.status, 200);
    const adminTok = adminLogin.json.token;

    const createActive = await rlReq('/api/users', {
      method: 'POST',
      token: adminTok,
      body: { username: rlNurseUser, fullName: 'Active Nurse', password: rlNursePass, role: 'nurse' },
    });
    assert.equal(createActive.status, 201);

    const createInactive = await rlReq('/api/users', {
      method: 'POST',
      token: adminTok,
      body: { username: rlInactiveUser, fullName: 'Inactive Nurse', password: rlInactivePass, role: 'nurse' },
    });
    assert.equal(createInactive.status, 201);

    const disableInactive = await rlReq(`/api/users/${createInactive.json.user.id}/status`, {
      method: 'PATCH',
      token: adminTok,
      body: { isActive: false },
    });
    assert.equal(disableInactive.status, 200);

    // 1. Wrong password, unknown username, and inactive username return identical generic 401
    const wrongPw = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: rlNurseUser, password: 'not-the-password' },
    });
    const unknownUser = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: 'does_not_exist_user', password: 'not-the-password' },
    });
    const inactiveValidPw = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: rlInactiveUser, password: rlInactivePass },
    });

    assert.equal(wrongPw.status, 401);
    assert.equal(unknownUser.status, 401);
    assert.equal(inactiveValidPw.status, 401);
    assert.deepEqual(wrongPw.json, unknownUser.json);
    assert.deepEqual(inactiveValidPw.json, unknownUser.json);
    assert.equal(inactiveValidPw.json.error.code, 'INVALID_CREDENTIALS');
    assert.equal(inactiveValidPw.json.error.message, 'Invalid username or password.');

    // Wait for short 1500ms window to reset cleanly before account rate-limit test
    await new Promise((r) => setTimeout(r, 1600));

    // 2. Repeated per-account login attempts -> 4th attempt returns 429 Too Many Requests
    for (let i = 0; i < 3; i += 1) {
      const attempt = await rlReq('/api/auth/login', {
        method: 'POST',
        body: { username: rlNurseUser, password: 'bad-password' },
      });
      assert.equal(attempt.status, 401);
    }
    const accountLimited = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: rlNurseUser, password: rlNursePass },
    });
    assert.equal(accountLimited.status, 429);
    assert.equal(accountLimited.json.error.code, 'TOO_MANY_LOGIN_ATTEMPTS');
    assert.ok(accountLimited.headers.get('retry-after'));
    assert.equal(accountLimited.raw.includes(rlNursePass), false);

    // 3. Repeated attempts from same IP across distinct usernames -> hits IP limit (429)
    for (let i = 0; i < 2; i += 1) {
      await rlReq('/api/auth/login', {
        method: 'POST',
        body: { username: `spray_user_${i}`, password: 'bad-password' },
      });
    }
    const ipLimited = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: 'spray_user_extra', password: 'bad-password' },
    });
    assert.equal(ipLimited.status, 429);
    assert.equal(ipLimited.json.error.code, 'TOO_MANY_LOGIN_ATTEMPTS');

    // 4. After rate-limit window expires, valid login succeeds and protected route + logout/JTI revocation work
    await new Promise((r) => setTimeout(r, 1600));
    const recoveredLogin = await rlReq('/api/auth/login', {
      method: 'POST',
      body: { username: rlNurseUser, password: rlNursePass },
    });
    assert.equal(recoveredLogin.status, 200);
    assert.ok(recoveredLogin.json.token);

    const meBeforeLogout = await rlReq('/api/auth/me', { token: recoveredLogin.json.token });
    assert.equal(meBeforeLogout.status, 200);
    assert.equal(meBeforeLogout.json.user.username, rlNurseUser);

    const logoutRes = await rlReq('/api/auth/logout', {
      method: 'POST',
      token: recoveredLogin.json.token,
    });
    assert.equal(logoutRes.status, 200);

    const meAfterLogout = await rlReq('/api/auth/me', { token: recoveredLogin.json.token });
    assert.equal(meAfterLogout.status, 401);
    assert.equal(meAfterLogout.json.error.code, 'TOKEN_REVOKED');
  } finally {
    proc.kill('SIGTERM');
    await new Promise((resolve) => proc.once('exit', resolve));
    if (fs.existsSync(rlDir)) {
      fs.rmSync(rlDir, { recursive: true, force: true });
    }
  }
});

test('HTTP method restrictions on / and /api reject unsupported methods with 405 while preserving API CORS and endpoints', async () => {
  for (const endpoint of ['/', '/api']) {
    const getRes = await request(endpoint);
    assert.equal(getRes.status, 200);
    assert.equal(getRes.headers.get('allow'), 'GET, HEAD, OPTIONS');
    assert.deepEqual(getRes.json, { ok: true, service: 'sentinel-ward-backend' });

    const optNoOrigin = await request(endpoint, { method: 'OPTIONS' });
    assert.equal(optNoOrigin.status, 204);
    assert.equal(optNoOrigin.headers.get('allow'), 'GET, HEAD, OPTIONS');
    const acamNoOrigin = optNoOrigin.headers.get('access-control-allow-methods') || '';
    assert.equal(/\b(POST|PUT|PATCH|DELETE)\b/.test(acamNoOrigin), false);

    for (const method of ['POST', 'PUT', 'PATCH', 'DELETE']) {
      const denied = await request(endpoint, {
        method,
        body: { probe: true },
      });
      assert.equal(denied.status, 405, `${method} ${endpoint} should return 405`);
      assert.equal(denied.headers.get('allow'), 'GET, HEAD, OPTIONS');
      assert.equal(denied.json.error.code, 'METHOD_NOT_ALLOWED');
    }
  }

  // Allowed origin OPTIONS on /api advertises only GET,HEAD,OPTIONS
  const apiOptAllowed = await request('/api', {
    method: 'OPTIONS',
    headers: { Origin: 'http://localhost:5173' },
  });
  assert.equal(apiOptAllowed.status, 204);
  assert.equal(apiOptAllowed.headers.get('access-control-allow-origin'), 'http://localhost:5173');
  assert.equal(apiOptAllowed.headers.get('access-control-allow-methods'), 'GET,HEAD,OPTIONS');

  // Disallowed origin OPTIONS on /api is rejected by CORS
  const apiOptBlocked = await request('/api', {
    method: 'OPTIONS',
    headers: { Origin: 'https://untrusted.example' },
  });
  assert.equal(apiOptBlocked.status, 403);
  assert.equal(apiOptBlocked.json.error.code, 'CORS_ORIGIN_FORBIDDEN');

  // Legitimate API CORS preflight preserves GET,POST,PATCH,OPTIONS and excludes PUT/DELETE
  const patientsOpt = await request('/api/patients', {
    method: 'OPTIONS',
    headers: { Origin: 'http://localhost:5173' },
  });
  assert.equal(patientsOpt.status, 204);
  assert.equal(patientsOpt.headers.get('access-control-allow-origin'), 'http://localhost:5173');
  assert.equal(patientsOpt.headers.get('access-control-allow-methods'), 'GET,POST,PATCH,OPTIONS');

  // Unsupported PUT/DELETE on actual resource routes never execute or mutate state
  const adminLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: adminPassword },
  });
  assert.equal(adminLogin.status, 200);
  const token = adminLogin.json.token;

  for (const method of ['PUT', 'DELETE']) {
    const res = await request('/api/patients/1', { method, token });
    assert.equal(res.status, 404);
  }
  const verifyPatient = await request('/api/patients/1', { token });
  assert.equal(verifyPatient.status, 200);
});
