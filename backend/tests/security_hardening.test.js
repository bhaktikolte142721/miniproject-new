import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import WebSocket from 'ws';

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const backendRoot = path.resolve(__dirname, '..');

async function startIsolatedServer(extraEnv = {}) {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-sec-test-'));
  const tempDbPath = path.join(tempDir, 'sec_test.db');
  const testPort = 4400 + Math.floor(Math.random() * 500);
  const baseUrl = `http://127.0.0.1:${testPort}`;
  const wsUrl = `ws://127.0.0.1:${testPort}/ws`;
  const jwtSecret = crypto.randomBytes(32).toString('hex');
  const adminPassword = `Adm-${crypto.randomBytes(12).toString('hex')}`;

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
    ...extraEnv,
  };

  await execFileAsync(process.execPath, ['src/db/createAdmin.js'], {
    cwd: backendRoot,
    env: {
      ...childEnv,
      ADMIN_USERNAME: 'sec_admin',
      ADMIN_PASSWORD: adminPassword,
      ADMIN_FULL_NAME: 'Security Test Admin',
    },
  });

  const proc = spawn(process.execPath, ['src/server.js'], {
    cwd: backendRoot,
    env: childEnv,
    stdio: ['ignore', 'pipe', 'pipe'],
  });

  await new Promise((resolve, reject) => {
    let stdout = '';
    let stderr = '';
    proc.stdout.on('data', (chunk) => {
      stdout += chunk.toString();
      if (stdout.includes('listening on')) resolve();
    });
    proc.stderr.on('data', (chunk) => {
      stderr += chunk.toString();
    });
    proc.on('exit', (code) => {
      reject(new Error(`Server exited early (${code}): ${stderr}`));
    });
  });

  async function request(urlPath, { method = 'GET', token = null, headers = {}, body = undefined } = {}) {
    const reqHeaders = { ...headers };
    if (token) reqHeaders.Authorization = `Bearer ${token}`;
    if (body !== undefined) reqHeaders['Content-Type'] = 'application/json';
    const res = await fetch(`${baseUrl}${urlPath}`, {
      method,
      headers: reqHeaders,
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    const json = text ? JSON.parse(text) : null;
    return { status: res.status, headers: res.headers, json, raw: text };
  }

  async function cleanup() {
    if (proc && !proc.killed) {
      proc.kill('SIGTERM');
      await new Promise((resolve) => proc.once('exit', resolve));
    }
    if (fs.existsSync(tempDir)) {
      fs.rmSync(tempDir, { recursive: true, force: true });
    }
  }

  return { baseUrl, wsUrl, tempDbPath, adminPassword, request, cleanup };
}

test('Active WebSocket sessions close immediately on logout revocation and admin deactivation', async () => {
  const srv = await startIsolatedServer();
  try {
    const adminLogin = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'sec_admin', password: srv.adminPassword },
    });
    assert.equal(adminLogin.status, 200);
    const adminToken = adminLogin.json.token;

    const nursePassword = `Nrs-${crypto.randomBytes(10).toString('hex')}`;
    const createNurse = await srv.request('/api/users', {
      method: 'POST',
      token: adminToken,
      body: {
        username: 'sec_nurse',
        fullName: 'Security Nurse',
        password: nursePassword,
        role: 'nurse',
      },
    });
    assert.equal(createNurse.status, 201);
    const nurseId = createNurse.json.user.id;

    // 1. Login and open WS, then logout -> WS closes cleanly with 4001
    const login1 = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'sec_nurse', password: nursePassword },
    });
    assert.equal(login1.status, 200);

    const ws1 = new WebSocket(srv.wsUrl, {
      headers: { Authorization: `Bearer ${login1.json.token}` },
    });
    await new Promise((resolve, reject) => {
      ws1.once('open', resolve);
      ws1.once('error', reject);
    });

    const close1Promise = new Promise((resolve) => {
      ws1.once('close', (code, reason) => resolve({ code, reason: reason.toString() }));
    });
    const logoutRes = await srv.request('/api/auth/logout', {
      method: 'POST',
      token: login1.json.token,
    });
    assert.equal(logoutRes.status, 200);
    const closed1 = await close1Promise;
    assert.equal(closed1.code, 4001);

    // 2. Login again and open WS, then admin deactivates user -> WS closes with 4003
    const login2 = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'sec_nurse', password: nursePassword },
    });
    assert.equal(login2.status, 200);

    const ws2 = new WebSocket(srv.wsUrl, {
      headers: { Authorization: `Bearer ${login2.json.token}` },
    });
    await new Promise((resolve, reject) => {
      ws2.once('open', resolve);
      ws2.once('error', reject);
    });

    const close2Promise = new Promise((resolve) => {
      ws2.once('close', (code, reason) => resolve({ code, reason: reason.toString() }));
    });
    const deactivateRes = await srv.request(`/api/users/${nurseId}/status`, {
      method: 'PATCH',
      token: adminToken,
      body: { isActive: false },
    });
    assert.equal(deactivateRes.status, 200);
    const closed2 = await close2Promise;
    assert.equal(closed2.code, 4003);
  } finally {
    await srv.cleanup();
  }
});

test('Authenticated /api/health/thresholds, minimal public /api/health, and failed-login audit trail', async () => {
  const srv = await startIsolatedServer();
  try {
    const publicHealth = await srv.request('/api/health');
    assert.equal(publicHealth.status, 200);
    assert.equal(publicHealth.json.clinicalThresholds, undefined);

    const unauthThresholds = await srv.request('/api/health/thresholds');
    assert.equal(unauthThresholds.status, 401);

    const adminLogin = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'sec_admin', password: srv.adminPassword },
    });
    const adminToken = adminLogin.json.token;

    const nursePassword = `Nrs-${crypto.randomBytes(10).toString('hex')}`;
    await srv.request('/api/users', {
      method: 'POST',
      token: adminToken,
      body: {
        username: 'thresh_nurse',
        fullName: 'Threshold Nurse',
        password: nursePassword,
        role: 'nurse',
      },
    });
    const nurseLogin = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'thresh_nurse', password: nursePassword },
    });
    assert.equal(nurseLogin.status, 200);

    const nurseThresholds = await srv.request('/api/health/thresholds', {
      token: nurseLogin.json.token,
    });
    assert.equal(nurseThresholds.status, 200);
    assert.equal(nurseThresholds.json.clinicalThresholds.telemetry.staleAfterSeconds, 30);

    const nurseDetails = await srv.request('/api/health/details', {
      token: nurseLogin.json.token,
    });
    assert.equal(nurseDetails.status, 403);

    // Failed login should log audit record without leaking secrets
    const wrongPass = 'Wrong-Pass-999';
    const badLogin = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'thresh_nurse', password: wrongPass },
    });
    assert.equal(badLogin.status, 401);

    const audit = await srv.request('/api/activity?action=login_failed', {
      token: adminToken,
    });
    assert.equal(audit.status, 200);
    assert.equal(audit.json.activity.length >= 1, true);
    assert.equal(audit.raw.includes(wrongPass), false);
    assert.equal(audit.json.activity[0].metadata.reason, 'invalid_password');
  } finally {
    await srv.cleanup();
  }
});

test('Telemetry future clock skew, out-of-order delayed normal suppression, ingest rate limiting, and silent-drop stale monitor', async () => {
  const srv = await startIsolatedServer({
    TELEMETRY_RATE_LIMIT_MAX: '5',
    TELEMETRY_IP_RATE_LIMIT_MAX: '20',
    TELEMETRY_RATE_LIMIT_WINDOW_MS: '10000',
  });
  try {
    const adminLogin = await srv.request('/api/auth/login', {
      method: 'POST',
      body: { username: 'sec_admin', password: srv.adminPassword },
    });
    const adminToken = adminLogin.json.token;

    const gatewayKey = crypto.randomBytes(24).toString('hex');
    const gwRes = await srv.request('/api/devices', {
      method: 'POST',
      token: adminToken,
      body: {
        deviceUid: 'ESP32-SEC-GW-01',
        deviceName: 'Sec Test Gateway',
        deviceType: 'esp32_gateway',
        ingestKey: gatewayKey,
      },
    });
    assert.equal(gwRes.status, 201);

    const nodeRes = await srv.request('/api/devices', {
      method: 'POST',
      token: adminToken,
      body: {
        deviceUid: 'NODE-SEC-01',
        deviceName: 'Sec Test Node',
        deviceType: 'pro_mini_node',
        parentGatewayId: gwRes.json.device.id,
      },
    });
    assert.equal(nodeRes.status, 201);

    const patRes = await srv.request('/api/patients', {
      method: 'POST',
      token: adminToken,
      body: {
        patientCode: 'SEC-PT-01',
        fullName: 'Telemetry Guard Patient',
        ward: 'Ward 2',
        bedNumber: '99',
        assignedDeviceId: nodeRes.json.device.id,
      },
    });
    assert.equal(patRes.status, 201);
    const patientId = patRes.json.patient.id;

    // 1. Future recordedAt (> 60s skew) must be rejected
    const futureRes = await srv.request('/api/telemetry/ingest', {
      method: 'POST',
      headers: { 'X-Device-Token': gatewayKey },
      body: {
        gatewayUid: 'ESP32-SEC-GW-01',
        nodeUid: 'NODE-SEC-01',
        heartRate: 74,
        spo2: 98,
        recordedAt: new Date(Date.now() + 180_000).toISOString(),
      },
    });
    assert.equal(futureRes.status, 400);
    assert.equal(futureRes.json.error.code, 'FUTURE_TIMESTAMP_NOT_ALLOWED');

    // 2. Current critical reading creates active heart_rate_high alarm
    const tNow = Date.now();
    const critRes = await srv.request('/api/telemetry/ingest', {
      method: 'POST',
      headers: { 'X-Device-Token': gatewayKey },
      body: {
        gatewayUid: 'ESP32-SEC-GW-01',
        nodeUid: 'NODE-SEC-01',
        heartRate: 138,
        spo2: 96,
        recordedAt: new Date(tNow).toISOString(),
      },
    });
    assert.equal(critRes.status, 201);
    assert.equal(critRes.json.triggeredAlerts.length, 1);
    const critAlertId = critRes.json.triggeredAlerts[0].id;

    // 3. Delayed out-of-order normal packet (tNow - 10s, not stale) must NOT resolve active critical alarm
    const delayedNormal = await srv.request('/api/telemetry/ingest', {
      method: 'POST',
      headers: { 'X-Device-Token': gatewayKey },
      body: {
        gatewayUid: 'ESP32-SEC-GW-01',
        nodeUid: 'NODE-SEC-01',
        heartRate: 72,
        spo2: 98,
        recordedAt: new Date(tNow - 10_000).toISOString(),
      },
    });
    assert.equal(delayedNormal.status, 201);
    assert.equal(delayedNormal.json.outOfOrder, true);
    assert.equal(delayedNormal.json.resolvedAlerts.length, 0);

    const alertCheck = await srv.request(`/api/alerts/${critAlertId}`, {
      token: adminToken,
    });
    assert.equal(alertCheck.status, 200);
    assert.equal(alertCheck.json.alert.status, 'active');

    const patCheck = await srv.request(`/api/patients/${patientId}`, {
      token: adminToken,
    });
    assert.equal(patCheck.json.patient.latestVital.heartRate, 138);

    // 4. Additional ingest requests hit telemetry rate limit cleanly (limit=5, 3 consumed so far)
    await srv.request('/api/telemetry/ingest', {
      method: 'POST',
      headers: { 'X-Device-Token': gatewayKey },
      body: { gatewayUid: 'ESP32-SEC-GW-01', nodeUid: 'NODE-SEC-01', heartRate: 136, spo2: 96 },
    });
    await srv.request('/api/telemetry/ingest', {
      method: 'POST',
      headers: { 'X-Device-Token': gatewayKey },
      body: { gatewayUid: 'ESP32-SEC-GW-01', nodeUid: 'NODE-SEC-01', heartRate: 135, spo2: 96 },
    });
    const throttled = await srv.request('/api/telemetry/ingest', {
      method: 'POST',
      headers: { 'X-Device-Token': gatewayKey },
      body: { gatewayUid: 'ESP32-SEC-GW-01', nodeUid: 'NODE-SEC-01', heartRate: 134, spo2: 96 },
    });
    assert.equal(throttled.status, 429);
    assert.equal(throttled.json.error.code, 'TOO_MANY_TELEMETRY_REQUESTS');
    assert.ok(Number.parseInt(throttled.headers.get('retry-after') || '0', 10) >= 1);
  } finally {
    await srv.cleanup();
  }
});

test('Background runStaleTelemetrySweep detects silent dropouts and deduplicates open stale alerts', async () => {
  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-sweep-test-'));
  const tempDbPath = path.join(tempDir, 'sweep_test.db');
  process.env.DATABASE_PATH = tempDbPath;

  const { getDatabase, closeDatabase } = await import('../src/db/connection.js');
  const { runMigrations } = await import('../src/db/migrate.js');
  const { registerDevice } = await import('../src/services/deviceService.js');
  const { createPatient } = await import('../src/services/patientService.js');
  const { ingestTelemetry } = await import('../src/services/telemetryService.js');
  const { runStaleTelemetrySweep } = await import('../src/services/telemetryMonitor.js');

  try {
    const db = getDatabase();
    runMigrations(db);

    const gw = registerDevice({
      deviceUid: 'ESP32-SWP-GW',
      deviceName: 'Sweep Gateway',
      deviceType: 'esp32_gateway',
    });
    const node = registerDevice({
      deviceUid: 'NODE-SWP-01',
      deviceName: 'Sweep Node',
      deviceType: 'pro_mini_node',
      parentGatewayId: gw.id,
    });
    const patient = createPatient({
      patientCode: 'SWP-01',
      fullName: 'Sweep Patient',
      ward: 'Ward 2',
      bedNumber: '88',
      assignedDeviceId: node.id,
    });

    ingestTelemetry(
      {
        nodeUid: 'NODE-SWP-01',
        patientId: patient.id,
        heartRate: 76,
        spo2: 98,
      },
      gw
    );

    const emitted = [];
    const fakeRealtime = {
      broadcast(type, payload) {
        emitted.push({ type, payload });
      },
    };

    // Simulate 45 seconds passing with NO new telemetry arriving
    const sweep1 = runStaleTelemetrySweep({
      now: new Date(Date.now() + 45_000),
      realtime: fakeRealtime,
    });
    assert.equal(sweep1.triggeredAlerts.length, 1);
    assert.equal(sweep1.triggeredAlerts[0].alertType, 'telemetry_stale');
    assert.equal(sweep1.updatedDevices.length, 1);
    assert.equal(sweep1.updatedDevices[0].status, 'stale');
    assert.ok(emitted.some((e) => e.type === 'critical_alarm' && e.payload.alert.alertType === 'telemetry_stale'));
    assert.ok(emitted.some((e) => e.type === 'device_status' && e.payload.device.status === 'stale'));

    // Second sweep must NOT duplicate the open telemetry_stale alert
    const sweep2 = runStaleTelemetrySweep({
      now: new Date(Date.now() + 90_000),
      realtime: fakeRealtime,
    });
    assert.equal(sweep2.triggeredAlerts.length, 0);
  } finally {
    closeDatabase();
    if (fs.existsSync(tempDir)) {
      fs.rmSync(tempDir, { recursive: true, force: true });
    }
  }
});

test('Browser sessions use a protected cookie, enforce origin checks and revoke on logout', async () => {
  const srv = await startIsolatedServer({ NODE_ENV: 'production' });
  const origin = 'http://localhost:5173';
  try {
    const login = await srv.request('/api/auth/login', {
      method: 'POST',
      headers: { Origin: origin },
      body: { username: 'sec_admin', password: srv.adminPassword, rememberMe: true },
    });
    assert.equal(login.status, 200);
    assert.equal(login.json.token, undefined);
    assert.equal(login.headers.get('cache-control'), 'no-store');
    const setCookie = login.headers.get('set-cookie');
    assert.match(setCookie, /^__Host-sentinel_session=/);
    for (const attr of [/; HttpOnly/i, /; Secure/i, /; SameSite=Strict/i, /; Path=\//i, /; Expires=/i]) {
      assert.match(setCookie, attr);
    }
    const Cookie = setCookie.split(';', 1)[0];
    const authHeaders = { Origin: origin, Cookie };
    assert.equal((await srv.request('/api/auth/me', { headers: authHeaders })).status, 200);
    assert.equal((await srv.request('/api/auth/logout', { method: 'POST', headers: { Cookie } })).status, 403);

    const socket = new WebSocket(srv.wsUrl, { headers: authHeaders });
    await new Promise((resolve, reject) => {
      socket.once('open', resolve);
      socket.once('error', reject);
    });

    const untrustedStatus = await new Promise((resolve, reject) => {
      const untrusted = new WebSocket(srv.wsUrl, {
        headers: { Cookie, Origin: 'https://untrusted.example' },
      });
      untrusted.once('unexpected-response', (_request, response) => {
        response.resume();
        resolve(response.statusCode);
      });
      untrusted.once('open', () => {
        untrusted.close();
        reject(new Error('Untrusted browser origin was accepted'));
      });
      untrusted.once('error', reject);
    });
    assert.equal(untrustedStatus, 403);

    const closed = new Promise((resolve) => socket.once('close', resolve));
    const logout = await srv.request('/api/auth/logout', { method: 'POST', headers: authHeaders });
    assert.equal(logout.status, 200);
    assert.match(logout.headers.get('set-cookie'), /^__Host-sentinel_session=;/);
    assert.equal(await closed, 4001);
    assert.equal((await srv.request('/api/auth/me', { headers: authHeaders })).status, 401);
  } finally {
    await srv.cleanup();
  }
});

test('Ward scope separates nurse access and telemetry requires a uniquely keyed gateway and assigned sensor', async () => {
  const legacyKey = crypto.randomBytes(32).toString('hex');
  const srv = await startIsolatedServer({
    ENFORCE_WARD_SCOPE: 'true',
    DEVICE_INGEST_TOKEN: legacyKey,
  });
  try {
    async function login(username, password) {
      const response = await srv.request('/api/auth/login', { method: 'POST', body: { username, password } });
      assert.equal(response.status, 200);
      return response.json.token;
    }

    const admin = await login('sec_admin', srv.adminPassword);
    const nursePassword = crypto.randomBytes(20).toString('hex');
    const nurse = await srv.request('/api/users', {
      method: 'POST', token: admin,
      body: { username: 'scope_nurse', fullName: 'Scoped Nurse', role: 'nurse', password: nursePassword, ward: 'Ward A' },
    });
    assert.equal(nurse.status, 201);
    const token = await login('scope_nurse', nursePassword);

    const key = crypto.randomBytes(32).toString('hex');
    const gatewayRegistration = {
      deviceUid: 'SEC-GATEWAY', deviceName: 'Security Gateway', deviceType: 'esp32_gateway', ingestKey: key,
    };
    const gateway = await srv.request('/api/devices', { method: 'POST', token: admin, body: gatewayRegistration });
    assert.equal(gateway.status, 201);
    assert.equal((await srv.request('/api/devices', {
      method: 'POST', token: admin, body: { ...gatewayRegistration, deviceUid: 'SEC-DUPLICATE' },
    })).status, 409);

    async function createMonitoredPatient(ward, suffix) {
      const nodeUid = 'SEC-SENSOR-' + suffix;
      const sensor = await srv.request('/api/devices', {
        method: 'POST', token: admin,
        body: {
          deviceUid: nodeUid, deviceName: 'Security Sensor ' + suffix, deviceType: 'pro_mini_node',
          parentGatewayId: gateway.json.device.id,
        },
      });
      assert.equal(sensor.status, 201);
      const patient = await srv.request('/api/patients', {
        method: 'POST', token: admin,
        body: { patientCode: 'SEC-P-' + suffix, fullName: 'Fixture Patient', ward, assignedDeviceId: sensor.json.device.id },
      });
      assert.equal(patient.status, 201);
      return { nodeUid, id: patient.json.patient.id, deviceId: sensor.json.device.id };
    }

    const own = await createMonitoredPatient('Ward A', 'A');
    const other = await createMonitoredPatient('Ward B', 'B');
    const patients = await srv.request('/api/patients', { token });
    assert.deepEqual(patients.json.patients.map((patient) => patient.id), [own.id]);
    assert.equal((await srv.request('/api/patients/' + other.id, { token })).status, 404);
    assert.equal((await srv.request('/api/patients/' + other.id + '/vitals', { token })).status, 404);
    assert.equal((await srv.request('/api/devices/' + other.deviceId, { token })).status, 404);
    assert.equal((await srv.request('/api/patients/' + own.id, {
      method: 'PATCH', token, body: { ward: 'Ward B' },
    })).status, 403);

    const socket = new WebSocket(srv.wsUrl, { headers: { Authorization: 'Bearer ' + token } });
    const seen = [];
    let receiveOwnVital;
    const ownVital = new Promise((resolve) => { receiveOwnVital = resolve; });
    socket.on('message', (raw) => {
      const event = JSON.parse(raw.toString());
      seen.push(event);
      if (event.type === 'vitals_update' && event.payload.vital.patientId === own.id) receiveOwnVital();
    });
    await new Promise((resolve, reject) => {
      socket.once('open', resolve);
      socket.once('error', reject);
    });

    function ingest(body, deviceKey = key) {
      return srv.request('/api/telemetry/ingest', {
        method: 'POST',
        headers: { 'X-Device-Token': deviceKey },
        body: { gatewayUid: 'SEC-GATEWAY', heartRate: 120, spo2: 98, ...body },
      });
    }
    assert.equal((await ingest({ nodeUid: own.nodeUid }, legacyKey)).status, 401);
    assert.equal((await ingest({ patientId: own.id })).status, 400);
    assert.equal((await ingest({ nodeUid: own.nodeUid, patientId: other.id })).status, 409);
    const otherReading = await ingest({ nodeUid: other.nodeUid });
    assert.equal(otherReading.status, 201);
    assert.equal((await ingest({ nodeUid: own.nodeUid }, key)).status, 201);
    await ownVital;
    assert.equal(seen.some((event) => event.payload?.vital?.patientId === other.id), false);

    const otherAlert = otherReading.json.triggeredAlerts[0].id;
    const alerts = await srv.request('/api/alerts', { token });
    assert.deepEqual(alerts.json.alerts.map((alert) => alert.patientId), [own.id]);
    assert.equal((await srv.request('/api/alerts/' + otherAlert + '/acknowledge', {
      method: 'POST', token, body: {},
    })).status, 404);

    const closed = new Promise((resolve) => socket.once('close', resolve));
    const assignment = await srv.request('/api/users/' + nurse.json.user.id + '/ward', {
      method: 'PATCH', token: admin, body: { ward: 'Ward B' },
    });
    assert.equal(assignment.status, 200);
    assert.equal(await closed, 4003);
    const afterMove = await srv.request('/api/patients', { token });
    assert.deepEqual(afterMove.json.patients.map((patient) => patient.id), [other.id]);
  } finally {
    await srv.cleanup();
  }
});

test('Admin hardware-bed registration is atomic and safe to retry', async () => {
  const srv = await startIsolatedServer();
  const endpoint = '/api/patients/hardware-bed';
  try {
    const login = await srv.request('/api/auth/login', {
      method: 'POST', body: { username: 'sec_admin', password: srv.adminPassword },
    });
    assert.equal(login.status, 200);
    const admin = login.json.token;
    const nursePassword = crypto.randomBytes(16).toString('hex');
    const nurse = await srv.request('/api/users', {
      method: 'POST', token: admin,
      body: { username: 'bed_setup_nurse', password: nursePassword, fullName: 'Fixture Nurse', role: 'nurse' },
    });
    assert.equal(nurse.status, 201);
    const nurseLogin = await srv.request('/api/auth/login', {
      method: 'POST', body: { username: 'bed_setup_nurse', password: nursePassword },
    });
    assert.equal(nurseLogin.status, 200);

    const bedGatewayKey = crypto.randomBytes(32).toString('hex');
    const gateway = await srv.request('/api/devices', {
      method: 'POST', token: admin,
      body: { deviceUid: 'BED-GATEWAY', deviceName: 'Fixture gateway', deviceType: 'esp32_gateway', ingestKey: bedGatewayKey },
    });
    assert.equal(gateway.status, 201);
    const body = {
      gatewayId: gateway.json.device.id,
      nodeUid: 'BED-NODE-02',
      patientCode: 'FIXTURE-09',
      fullName: 'Fixture Bed Patient',
      ward: 'Ward Setup',
      bedNumber: 'B-09',
    };
    assert.equal((await srv.request(endpoint, { method: 'POST', token: nurseLogin.json.token, body })).status, 403);
    const first = await srv.request(endpoint, { method: 'POST', token: admin, body });
    assert.equal(first.status, 201);
    assert.equal(first.json.patient.bedNumber, 'B-09');
    assert.equal(first.json.patient.assignedDeviceId, first.json.device.id);
    assert.equal(first.json.device.parentGatewayId, body.gatewayId);

    const retry = await srv.request(endpoint, { method: 'POST', token: admin, body });
    assert.equal(retry.status, 200);
    assert.equal(retry.json.patient.id, first.json.patient.id);

    const occupied = await srv.request(endpoint, {
      method: 'POST', token: admin,
      body: { ...body, nodeUid: 'BED-UNSAVED-NODE', patientCode: 'FIXTURE-OTHER' },
    });
    assert.equal(occupied.status, 409);
    const devices = await srv.request('/api/devices', { token: admin });
    assert.equal(devices.json.devices.some((device) => device.deviceUid === 'BED-UNSAVED-NODE'), false);

    const otherBed = await srv.request(endpoint, {
      method: 'POST', token: admin,
      body: { ...body, bedNumber: 'B-08', nodeUid: 'BED-NODE-01', patientCode: 'FIXTURE-08' },
    });
    assert.equal(otherBed.status, 201);
    function sendBedTelemetry(reading) {
      return srv.request('/api/telemetry/ingest', {
        method: 'POST',
        headers: { 'X-Device-Token': bedGatewayKey },
        body: { gatewayUid: 'BED-GATEWAY', ...reading },
      });
    }
    const unavailable = await sendBedTelemetry({ nodeUid: 'BED-NODE-02', telemetryStatus: 'sensor_error' });
    assert.equal(unavailable.status, 201);
    assert.equal(unavailable.json.vital.patientId, first.json.patient.id);
    assert.equal(unavailable.json.vital.telemetryStatus, 'sensor_error');
    assert.equal(unavailable.json.vital.heartRate, null);
    const working = await sendBedTelemetry({ nodeUid: 'BED-NODE-01', heartRate: 74, spo2: 98 });
    assert.equal(working.status, 201);
    assert.equal(working.json.vital.patientId, otherBed.json.patient.id);
    const recovered = await sendBedTelemetry({ nodeUid: 'BED-NODE-02', heartRate: 81, spo2: 97 });
    assert.equal(recovered.status, 201);
    assert.equal(recovered.json.vital.patientId, first.json.patient.id);
    assert.equal(recovered.json.vital.telemetryStatus, 'valid');
    assert.ok(recovered.json.resolvedAlerts.some((alert) => alert.alertType === 'telemetry_missing'));
  } finally {
    await srv.cleanup();
  }
});
