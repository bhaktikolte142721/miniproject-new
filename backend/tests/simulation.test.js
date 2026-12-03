import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { after, before, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';
import WebSocket from 'ws';

const execFileAsync = promisify(execFile);
const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const backendRoot = path.resolve(__dirname, '..');

let tempDir;
let devProc;
let prodProc;
let devBaseUrl;
let devWsUrl;
let prodBaseUrl;
let nurseToken;
let adminToken;

const adminUsername = 'sim_admin';
const adminPassword = `Adm-${crypto.randomBytes(12).toString('hex')}`;
const nurseUsername = 'sim_nurse';
const nursePassword = `Nrs-${crypto.randomBytes(12).toString('hex')}`;
const jwtSecret = crypto.randomBytes(32).toString('hex');

async function jsonReq(baseUrl, urlPath, { method = 'GET', token = null, body = undefined } = {}) {
  const headers = {};
  if (token) headers.Authorization = `Bearer ${token}`;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const res = await fetch(`${baseUrl}${urlPath}`, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  return { status: res.status, json: text ? JSON.parse(text) : null };
}

function startBackendProcess(port, dbPath, nodeEnv) {
  return new Promise((resolve, reject) => {
    const proc = spawn(process.execPath, ['src/server.js'], {
      cwd: backendRoot,
      env: {
        ...process.env,
        NODE_ENV: nodeEnv,
        HOST: '127.0.0.1',
        PORT: String(port),
        DATABASE_PATH: dbPath,
        JWT_SECRET: jwtSecret,
        JWT_EXPIRES_IN: '1h',
        TELEMETRY_STALE_SECONDS: '30',
        CORS_ORIGIN: 'http://localhost:5173',
      },
      stdio: ['ignore', 'pipe', 'pipe'],
    });

    let stdout = '';
    let stderr = '';
    proc.stdout.on('data', (d) => {
      stdout += d.toString();
      if (stdout.includes('listening on')) resolve(proc);
    });
    proc.stderr.on('data', (d) => {
      stderr += d.toString();
    });
    proc.on('exit', (code) => {
      reject(new Error(`Server (${nodeEnv}) exited early (${code}): ${stderr}`));
    });
  });
}

before(async () => {
  tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-ward-sim-test-'));
  const devDbPath = path.join(tempDir, 'dev_sim.db');
  const prodDbPath = path.join(tempDir, 'prod_sim.db');
  const devPort = 4300 + Math.floor(Math.random() * 200);
  const prodPort = devPort + 1;
  devBaseUrl = `http://127.0.0.1:${devPort}`;
  devWsUrl = `ws://127.0.0.1:${devPort}/ws`;
  prodBaseUrl = `http://127.0.0.1:${prodPort}`;

  for (const dbPath of [devDbPath, prodDbPath]) {
    await execFileAsync(process.execPath, ['src/db/createAdmin.js'], {
      cwd: backendRoot,
      env: {
        ...process.env,
        DATABASE_PATH: dbPath,
        JWT_SECRET: jwtSecret,
        ADMIN_USERNAME: adminUsername,
        ADMIN_PASSWORD: adminPassword,
        ADMIN_FULL_NAME: 'Sim Admin',
      },
    });
  }

  devProc = await startBackendProcess(devPort, devDbPath, 'development');
  prodProc = await startBackendProcess(prodPort, prodDbPath, 'production');

  const adminLogin = await jsonReq(devBaseUrl, '/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: adminPassword },
  });
  adminToken = adminLogin.json.token;

  await jsonReq(devBaseUrl, '/api/users', {
    method: 'POST',
    token: adminToken,
    body: {
      username: nurseUsername,
      fullName: 'Sim Nurse',
      password: nursePassword,
      role: 'nurse',
    },
  });

  const nurseLogin = await jsonReq(devBaseUrl, '/api/auth/login', {
    method: 'POST',
    body: { username: nurseUsername, password: nursePassword },
  });
  nurseToken = nurseLogin.json.token;
});

after(async () => {
  for (const p of [devProc, prodProc]) {
    if (p && !p.killed) {
      p.kill('SIGTERM');
      await new Promise((res) => {
        p.once('exit', res);
        setTimeout(res, 1500);
      });
    }
  }
  if (tempDir && fs.existsSync(tempDir)) {
    try {
      fs.rmSync(tempDir, { recursive: true, force: true, maxRetries: 6, retryDelay: 200 });
    } catch {}
  }
});

test('Dev simulation scenarios, multi-alarm lifecycle, cleanup, and production disablement', async () => {
  // Unauthenticated access rejected even in development
  const unauth = await jsonReq(devBaseUrl, '/api/dev/simulation/status');
  assert.equal(unauth.status, 401);

  const statusRes = await jsonReq(devBaseUrl, '/api/dev/simulation/status', { token: nurseToken });
  assert.equal(statusRes.status, 200);
  assert.equal(statusRes.json.enabled, true);

  const setupRes = await jsonReq(devBaseUrl, '/api/dev/simulation/setup', {
    method: 'POST',
    token: nurseToken,
    body: {},
  });
  assert.equal(setupRes.status, 200);
  assert.equal(setupRes.json.patients.length, 3);
  const [patA, patB, patC] = setupRes.json.patients;
  assert.equal(patA.patientCode, 'SIM-P-101');
  assert.equal(patB.patientCode, 'SIM-P-102');
  assert.equal(patC.patientCode, 'SIM-P-103');

  // Verify Live Ward active patients list immediately includes all 3 ensured SIM patients
  const wardPatients = await jsonReq(devBaseUrl, '/api/patients?status=active&limit=50', { token: nurseToken });
  assert.equal(wardPatients.status, 200);
  const wardCodes = new Set(wardPatients.json.patients.map((p) => p.patientCode));
  assert.ok(wardCodes.has('SIM-P-101') && wardCodes.has('SIM-P-102') && wardCodes.has('SIM-P-103'));

  const wsEvents = [];
  const ws = new WebSocket(devWsUrl, {
    headers: { Authorization: `Bearer ${nurseToken}` },
  });
  await new Promise((res, rej) => {
    ws.once('open', res);
    ws.once('error', rej);
  });
  ws.on('message', (raw) => wsEvents.push(JSON.parse(raw.toString())));

  // 1. Normal vitals on Patient A
  const norm = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patA.id, heartRate: 72, spo2: 98 },
  });
  assert.equal(norm.status, 201);
  assert.equal(norm.json.vital.clinicalStatus, 'normal');
  assert.equal(norm.json.triggeredAlerts.length, 0);

  // 2. Critical High HR (125 / 98) on Patient B
  const highHr = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patB.id, heartRate: 125, spo2: 98 },
  });
  assert.equal(highHr.status, 201);
  assert.equal(highHr.json.vital.clinicalStatus, 'abnormal');
  assert.equal(highHr.json.triggeredAlerts[0].alertType, 'heart_rate_high');
  assert.equal(highHr.json.triggeredAlerts[0].severity, 'critical');
  const alertHighHrId = highHr.json.triggeredAlerts[0].id;

  // 3. Critical Low HR (45 / 98) on Patient A
  const lowHr = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patA.id, heartRate: 45, spo2: 98 },
  });
  assert.equal(lowHr.status, 201);
  assert.equal(lowHr.json.triggeredAlerts[0].alertType, 'heart_rate_low');
  assert.equal(lowHr.json.triggeredAlerts[0].severity, 'critical');
  const alertLowHrId = lowHr.json.triggeredAlerts[0].id;

  // Guarded resolve while HR=45 persists must fail (409); restoring normal vitals auto-resolves
  await jsonReq(devBaseUrl, `/api/alerts/${alertLowHrId}/acknowledge`, { method: 'POST', token: nurseToken, body: {} });
  const blockedLowHrResolve = await jsonReq(devBaseUrl, `/api/alerts/${alertLowHrId}/resolve`, {
    method: 'POST',
    token: nurseToken,
    body: {},
  });
  assert.equal(blockedLowHrResolve.status, 409);
  const recoverLowHr = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patA.id, heartRate: 72, spo2: 98 },
  });
  assert.equal(recoverLowHr.json.resolvedAlerts[0].id, alertLowHrId);
  assert.equal(recoverLowHr.json.resolvedAlerts[0].status, 'resolved');

  // 4. Critical Low SpO2 (78 / 87) on Patient A
  const lowSpo2 = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patA.id, heartRate: 78, spo2: 87 },
  });
  assert.equal(lowSpo2.status, 201);
  assert.equal(lowSpo2.json.triggeredAlerts[0].alertType, 'spo2_low');
  assert.equal(lowSpo2.json.triggeredAlerts[0].severity, 'critical');
  const alertSpo2Id = lowSpo2.json.triggeredAlerts[0].id;

  // 5. Stale telemetry (>30s) on Patient C -> Warning
  const stale = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: {
      patientId: patC.id,
      heartRate: 76,
      spo2: 97,
      telemetryStatus: 'stale',
      recordedAt: new Date(Date.now() - 45_000).toISOString(),
    },
  });
  assert.equal(stale.status, 201);
  assert.equal(stale.json.vital.clinicalStatus, 'unknown');
  assert.equal(stale.json.triggeredAlerts[0].alertType, 'telemetry_stale');
  assert.equal(stale.json.triggeredAlerts[0].severity, 'warning');
  const alertStaleId = stale.json.triggeredAlerts[0].id;

  // Multiple alarms active simultaneously: 2 Critical (alertSpo2Id, alertHighHrId) + 1 Warning (alertStaleId)
  const activeRes = await jsonReq(devBaseUrl, '/api/alerts?status=active&limit=20', { token: nurseToken });
  const activeCrit = activeRes.json.alerts.filter((a) => a.severity === 'critical');
  const activeWarn = activeRes.json.alerts.filter((a) => a.severity === 'warning');
  assert.equal(activeCrit.length, 2);
  assert.equal(activeWarn.length, 1);

  // Individual acknowledgement: acknowledging Patient A must NOT acknowledge Patient B or C,
  // and repeating SpO2=87 telemetry must NOT recreate alertSpo2Id
  await jsonReq(devBaseUrl, `/api/alerts/${alertSpo2Id}/acknowledge`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Ack A only' },
  });
  const repeatSpo2AfterAck = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patA.id, heartRate: 78, spo2: 87 },
  });
  assert.equal(repeatSpo2AfterAck.json.triggeredAlerts.length, 0);
  const afterAck = await jsonReq(devBaseUrl, '/api/alerts?status=active&limit=20', { token: nurseToken });
  const stillActiveIds = new Set(afterAck.json.alerts.map((a) => a.id));
  assert.equal(stillActiveIds.has(alertSpo2Id), false);
  assert.equal(stillActiveIds.has(alertHighHrId), true);
  assert.equal(stillActiveIds.has(alertStaleId), true);

  // Restore Normal on Patient A -> auto-resolves ONLY Patient A's alertSpo2Id
  const restoreA = await jsonReq(devBaseUrl, '/api/dev/simulation/telemetry', {
    method: 'POST',
    token: nurseToken,
    body: { patientId: patA.id, heartRate: 72, spo2: 98 },
  });
  assert.equal(restoreA.status, 201);
  assert.equal(restoreA.json.resolvedAlerts[0].id, alertSpo2Id);
  assert.equal(restoreA.json.resolvedAlerts[0].status, 'resolved');

  await new Promise((r) => setTimeout(r, 120));
  ws.close();

  const eventTypes = new Set(wsEvents.map((e) => e.type));
  assert.ok(eventTypes.has('critical_alarm'));
  assert.ok(eventTypes.has('vitals_update'));
  assert.ok(eventTypes.has('alarm_acknowledged'));
  assert.ok(eventTypes.has('alarm_resolved'));

  // Cleanup removes all SIM-* records cleanly
  const cleanRes = await jsonReq(devBaseUrl, '/api/dev/simulation/cleanup', {
    method: 'POST',
    token: nurseToken,
    body: {},
  });
  assert.equal(cleanRes.status, 200);
  assert.equal(cleanRes.json.removedPatients, 3);

  const afterCleanStatus = await jsonReq(devBaseUrl, '/api/dev/simulation/status', { token: nurseToken });
  assert.equal(afterCleanStatus.json.simPatients.length, 0);

  // Verify both localhost:5173 and localhost:5174 are explicitly allowed in development (never '*')
  for (const allowedOrigin of ['http://localhost:5173', 'http://localhost:5174']) {
    const preflight = await fetch(`${devBaseUrl}/api/auth/login`, {
      method: 'OPTIONS',
      headers: {
        Origin: allowedOrigin,
        'Access-Control-Request-Method': 'POST',
        'Access-Control-Request-Headers': 'content-type',
      },
    });
    assert.equal(preflight.status, 204);
    assert.equal(preflight.headers.get('access-control-allow-origin'), allowedOrigin);
    assert.equal(preflight.headers.get('access-control-allow-credentials'), 'true');
  }

  const login5174 = await fetch(`${devBaseUrl}/api/auth/login`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Origin: 'http://localhost:5174' },
    body: JSON.stringify({ username: nurseUsername, password: nursePassword }),
  });
  assert.equal(login5174.status, 200);
  assert.equal(login5174.headers.get('access-control-allow-origin'), 'http://localhost:5174');

  // Production server MUST disable /api/dev/simulation completely (404 unmounted)
  // and must NOT auto-allow localhost:5174 when not in production CORS_ORIGIN
  const prodBlocked5174 = await fetch(`${prodBaseUrl}/api/auth/login`, {
    method: 'OPTIONS',
    headers: {
      Origin: 'http://localhost:5174',
      'Access-Control-Request-Method': 'POST',
    },
  });
  assert.equal(prodBlocked5174.status, 403);
  assert.equal(prodBlocked5174.headers.get('access-control-allow-origin'), null);

  const prodAdminLogin = await jsonReq(prodBaseUrl, '/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: adminPassword },
  });
  const prodToken = prodAdminLogin.json.token;
  const prodStatus = await jsonReq(prodBaseUrl, '/api/dev/simulation/status', { token: prodToken });
  assert.equal(prodStatus.status, 404);
  const prodSetup = await jsonReq(prodBaseUrl, '/api/dev/simulation/setup', {
    method: 'POST',
    token: prodToken,
    body: {},
  });
  assert.equal(prodSetup.status, 404);
});
