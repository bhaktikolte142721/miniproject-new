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
let tempDbPath;
let serverProc;
let baseUrl;
let wsUrl;
let adminToken;
let nurseToken;
let nurseUserId;
let gatewayUid;
let nodeUid;
let patientId;

const adminUsername = 'alarm_admin';
const adminPassword = `Adm-${crypto.randomBytes(12).toString('hex')}`;
const nurseUsername = 'alarm_nurse';
const nursePassword = `Nrs-${crypto.randomBytes(12).toString('hex')}`;
const jwtSecret = crypto.randomBytes(32).toString('hex');
const gatewayIngestKey = crypto.randomBytes(24).toString('hex');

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
  return { status: res.status, json, raw: text };
}

async function ingestVital(payload) {
  return request('/api/telemetry/ingest', {
    method: 'POST',
    headers: { 'X-Device-Token': gatewayIngestKey },
    body: {
      gatewayUid,
      nodeUid,
      ...payload,
    },
  });
}

before(async () => {
  tempDir = fs.mkdtempSync(path.join(os.tmpdir(), 'sentinel-ward-alarm-test-'));
  tempDbPath = path.join(tempDir, 'alarm_test.db');
  const testPort = 3900 + Math.floor(Math.random() * 400);
  baseUrl = `http://127.0.0.1:${testPort}`;
  wsUrl = `ws://127.0.0.1:${testPort}/ws`;
  gatewayUid = 'ESP32-GW-ALARM-01';
  nodeUid = 'NODE-PM-ALARM-01';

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

  await execFileAsync(process.execPath, ['src/db/createAdmin.js'], {
    cwd: backendRoot,
    env: {
      ...childEnv,
      ADMIN_USERNAME: adminUsername,
      ADMIN_PASSWORD: adminPassword,
      ADMIN_FULL_NAME: 'Alarm Test Admin',
    },
  });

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
  });

  const adminLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: adminUsername, password: adminPassword },
  });
  assert.equal(adminLogin.status, 200);
  adminToken = adminLogin.json.token;

  const createNurse = await request('/api/users', {
    method: 'POST',
    token: adminToken,
    body: {
      username: nurseUsername,
      fullName: 'Alarm Test Nurse',
      password: nursePassword,
      role: 'nurse',
    },
  });
  assert.equal(createNurse.status, 201);
  nurseUserId = createNurse.json.user.id;

  const nurseLogin = await request('/api/auth/login', {
    method: 'POST',
    body: { username: nurseUsername, password: nursePassword },
  });
  assert.equal(nurseLogin.status, 200);
  nurseToken = nurseLogin.json.token;

  const gwRes = await request('/api/devices', {
    method: 'POST',
    token: adminToken,
    body: {
      deviceUid: gatewayUid,
      deviceName: 'Alarm Gateway',
      deviceType: 'esp32_gateway',
      status: 'online',
      ingestKey: gatewayIngestKey,
    },
  });
  assert.equal(gwRes.status, 201);

  const nodeRes = await request('/api/devices', {
    method: 'POST',
    token: adminToken,
    body: {
      deviceUid: nodeUid,
      deviceName: 'Alarm Node',
      deviceType: 'pro_mini_node',
      parentGatewayId: gwRes.json.device.id,
      status: 'online',
    },
  });
  assert.equal(nodeRes.status, 201);

  const patRes = await request('/api/patients', {
    method: 'POST',
    token: nurseToken,
    body: {
      patientCode: 'ALM-101',
      fullName: 'Alarm Verification Patient',
      ward: 'Ward 2',
      bedNumber: '09',
      assignedDeviceId: nodeRes.json.device.id,
    },
  });
  assert.equal(patRes.status, 201);
  patientId = patRes.json.patient.id;
});

after(async () => {
  if (serverProc && !serverProc.killed) {
    serverProc.kill('SIGTERM');
    await new Promise((resolve) => {
      serverProc.once('exit', resolve);
      setTimeout(resolve, 2000);
    });
  }
  if (tempDir && fs.existsSync(tempDir)) {
    fs.rmSync(tempDir, { recursive: true, force: true });
  }
});

test('Complete clinical alarm lifecycle: thresholds, dedup, staleness, WS broadcasts, ack/resolve, and audit', async () => {
  const wsEvents = [];
  const ws = new WebSocket(wsUrl, {
    headers: { Authorization: `Bearer ${nurseToken}` },
  });
  await new Promise((resolve, reject) => {
    ws.once('open', resolve);
    ws.once('error', reject);
  });
  ws.on('message', (raw) => {
    wsEvents.push(JSON.parse(raw.toString()));
  });

  // 1. HR = 78, SpO2 = 98 -> normal, no alert
  const normal = await ingestVital({ heartRate: 78, spo2: 98, signalQuality: 96 });
  assert.equal(normal.status, 201);
  assert.equal(normal.json.vital.clinicalStatus, 'normal');
  assert.equal(normal.json.triggeredAlerts.length, 0);

  // 2. HR = 120, SpO2 = 96 -> heart_rate_high critical alert
  const highHr = await ingestVital({ heartRate: 120, spo2: 96, signalQuality: 94 });
  assert.equal(highHr.status, 201);
  assert.equal(highHr.json.vital.clinicalStatus, 'abnormal');
  assert.equal(highHr.json.triggeredAlerts.length, 1);
  assert.equal(highHr.json.triggeredAlerts[0].alertType, 'heart_rate_high');
  assert.equal(highHr.json.triggeredAlerts[0].severity, 'critical');
  const highHrAlertId = highHr.json.triggeredAlerts[0].id;

  // 6. Repeated critical telemetry (HR = 124, HR = 128) -> updates active alert, NO duplicate active alert rows
  const repeat1 = await ingestVital({ heartRate: 124, spo2: 96, signalQuality: 94 });
  assert.equal(repeat1.status, 201);
  assert.equal(repeat1.json.triggeredAlerts.length, 0);
  assert.equal(repeat1.json.activeAlerts.length, 1);
  assert.equal(repeat1.json.activeAlerts[0].id, highHrAlertId);

  const repeat2 = await ingestVital({ heartRate: 128, spo2: 96, signalQuality: 93 });
  assert.equal(repeat2.status, 201);
  assert.equal(repeat2.json.triggeredAlerts.length, 0);

  const activeHighHrAlerts = await request(`/api/alerts?patientId=${patientId}&alertType=heart_rate_high&status=active`, {
    token: nurseToken,
  });
  assert.equal(activeHighHrAlerts.status, 200);
  assert.equal(activeHighHrAlerts.json.alerts.length, 1);
  assert.ok(activeHighHrAlerts.json.alerts[0].message.includes('128 bpm'));

  // 3. HR = 45, SpO2 = 95 -> heart_rate_low alert
  const lowHr = await ingestVital({ heartRate: 45, spo2: 95, signalQuality: 92 });
  assert.equal(lowHr.status, 201);
  assert.equal(lowHr.json.vital.clinicalStatus, 'abnormal');
  assert.equal(lowHr.json.triggeredAlerts.length, 1);
  assert.equal(lowHr.json.triggeredAlerts[0].alertType, 'heart_rate_low');
  assert.equal(lowHr.json.triggeredAlerts[0].severity, 'critical');

  // 4. SpO2 = 88 (HR = 80) -> spo2_low critical alert
  const lowSpo2 = await ingestVital({ heartRate: 80, spo2: 88, signalQuality: 90 });
  assert.equal(lowSpo2.status, 201);
  assert.equal(lowSpo2.json.vital.clinicalStatus, 'abnormal');
  assert.equal(lowSpo2.json.triggeredAlerts.length, 1);
  assert.equal(lowSpo2.json.triggeredAlerts[0].alertType, 'spo2_low');
  assert.equal(lowSpo2.json.triggeredAlerts[0].severity, 'critical');
  const spo2AlertId = lowSpo2.json.triggeredAlerts[0].id;

  // 5. Stale telemetry -> telemetryStatus = 'stale', clinicalStatus = 'unknown' (NEVER 'normal'), warning alert
  const stale = await ingestVital({
    heartRate: 76,
    spo2: 97,
    recordedAt: new Date(Date.now() - 180_000).toISOString(),
  });
  assert.equal(stale.status, 201);
  assert.equal(stale.json.vital.telemetryStatus, 'stale');
  assert.equal(stale.json.vital.clinicalStatus, 'unknown');
  assert.notEqual(stale.json.vital.clinicalStatus, 'normal');
  assert.equal(stale.json.triggeredAlerts.length, 1);
  assert.equal(stale.json.triggeredAlerts[0].alertType, 'telemetry_stale');
  assert.equal(stale.json.triggeredAlerts[0].severity, 'warning');

  // 7. Alert acknowledgement
  const ack = await request(`/api/alerts/${spo2AlertId}/acknowledge`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Applying supplemental O2' },
  });
  assert.equal(ack.status, 200);
  assert.equal(ack.json.alert.status, 'acknowledged');
  assert.equal(ack.json.alert.acknowledgedBy, nurseUserId);

  // 8. Resolving while SpO2=88 persists must be blocked; recovery to SpO2=96 resolves & preserves history
  const blockedResolve = await request(`/api/alerts/${spo2AlertId}/resolve`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Premature resolve while SpO2 is still 88' },
  });
  assert.equal(blockedResolve.status, 409);
  assert.equal(blockedResolve.json.error.code, 'CONDITION_STILL_ACTIVE');

  const recovered = await ingestVital({ heartRate: 78, spo2: 96, signalQuality: 96 });
  assert.equal(recovered.status, 201);
  assert.equal(recovered.json.vital.clinicalStatus, 'normal');
  assert.ok(recovered.json.resolvedAlerts.some((a) => a.id === spo2AlertId && a.status === 'resolved'));

  const resolvedHistory = await request(`/api/alerts?patientId=${patientId}&status=resolved`, {
    token: nurseToken,
  });
  assert.equal(resolvedHistory.status, 200);
  assert.ok(resolvedHistory.json.alerts.some((a) => a.id === spo2AlertId));

  // Allow brief tick for WS delivery
  await new Promise((resolveTick) => setTimeout(resolveTick, 100));
  ws.close();

  // 9. Verify critical_alarm, vitals_update, alarm_acknowledged, alarm_resolved WS events
  const criticalAlarmEvents = wsEvents.filter((e) => e.type === 'critical_alarm');
  // 4 distinct alert creations: heart_rate_high (not 3 duplicates!), heart_rate_low, spo2_low, telemetry_stale
  assert.equal(criticalAlarmEvents.length, 4);
  assert.ok(criticalAlarmEvents.some((e) => e.payload?.alert?.id === spo2AlertId));
  assert.ok(wsEvents.some((e) => e.type === 'vitals_update'));
  assert.ok(wsEvents.some((e) => e.type === 'alarm_acknowledged' && e.payload?.alert?.id === spo2AlertId));
  assert.ok(wsEvents.some((e) => e.type === 'alarm_resolved' && e.payload?.alert?.id === spo2AlertId));

  // 10. Audit activity verification
  const activity = await request(`/api/activity?patientId=${patientId}&limit=50`, { token: nurseToken });
  assert.equal(activity.status, 200);
  const actions = activity.json.activity.map((a) => a.action);
  assert.ok(actions.includes('telemetry_alert_triggered'));
  assert.ok(actions.includes('alert_acknowledged'));
  assert.ok(actions.includes('alert_resolved'));
  assert.equal(activity.raw.includes(gatewayIngestKey), false);
  assert.equal(activity.raw.includes(nursePassword), false);
});

test('Continuous episode deduplication, resolve guard, auto-recovery, and new episode creation', async () => {
  const newNodeUid = 'NODE-PM-EPISODE-01';
  const latestGateway = await request('/api/devices?deviceType=esp32_gateway', { token: adminToken });
  assert.equal(latestGateway.status, 200);
  const newNode = await request('/api/devices', {
    method: 'POST',
    token: adminToken,
    body: {
      deviceUid: newNodeUid,
      deviceName: 'Episode sensor node',
      deviceType: 'pro_mini_node',
      parentGatewayId: latestGateway.json.devices[0].id,
    },
  });
  assert.equal(newNode.status, 201);
  const patRes = await request('/api/patients', {
    method: 'POST',
    token: nurseToken,
    body: {
      patientCode: 'ALM-EP-201',
      fullName: 'Continuous Episode Test Patient',
      ward: 'Ward 2',
      bedNumber: '19',
      assignedDeviceId: newNode.json.device.id,
    },
  });
  assert.equal(patRes.status, 201);
  const epPatientId = patRes.json.patient.id;

  const epWsEvents = [];
  const epWs = new WebSocket(wsUrl, {
    headers: { Authorization: `Bearer ${nurseToken}` },
  });
  await new Promise((resolve, reject) => {
    epWs.once('open', resolve);
    epWs.once('error', reject);
  });
  epWs.on('message', (raw) => {
    epWsEvents.push(JSON.parse(raw.toString()));
  });

  // 1. Normal telemetry -> no alert
  const t1 = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 72, spo2: 98 });
  assert.equal(t1.status, 201);
  assert.equal(t1.json.triggeredAlerts.length, 0);

  // 2. First HR 125 -> one critical alert (Episode 1)
  const t2 = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 125, spo2: 98 });
  assert.equal(t2.status, 201);
  assert.equal(t2.json.triggeredAlerts.length, 1);
  const episode1Id = t2.json.triggeredAlerts[0].id;
  assert.equal(t2.json.triggeredAlerts[0].status, 'active');

  // 3. Repeated HR 125 -> still only one ACTIVE alert, zero new triggered alerts
  const t3 = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 125, spo2: 98 });
  assert.equal(t3.status, 201);
  assert.equal(t3.json.triggeredAlerts.length, 0);
  assert.equal(t3.json.activeAlerts.length, 1);
  assert.equal(t3.json.activeAlerts[0].id, episode1Id);

  // 4. Acknowledge -> status becomes acknowledged, zero duplicate alerts
  const ackRes = await request(`/api/alerts/${episode1Id}/acknowledge`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Monitoring patient' },
  });
  assert.equal(ackRes.status, 200);
  assert.equal(ackRes.json.alert.status, 'acknowledged');

  // 5. Repeated HR 125 after acknowledgement -> stays acknowledged, NO new active alert
  const t5a = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 125, spo2: 98 });
  const t5b = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 125, spo2: 98 });
  assert.equal(t5a.json.triggeredAlerts.length, 0);
  assert.equal(t5b.json.triggeredAlerts.length, 0);
  assert.equal(t5a.json.activeAlerts.length, 0);
  const afterRepeatAck = await request(`/api/alerts?patientId=${epPatientId}`, { token: nurseToken });
  assert.equal(afterRepeatAck.json.alerts.length, 1);
  assert.equal(afterRepeatAck.json.alerts[0].id, episode1Id);
  assert.equal(afterRepeatAck.json.alerts[0].status, 'acknowledged');

  // 6. Attempt manual resolve while HR is still 125 -> rejected (409 CONDITION_STILL_ACTIVE)
  const blockedResolve = await request(`/api/alerts/${episode1Id}/resolve`, {
    method: 'POST',
    token: nurseToken,
    body: { note: 'Premature resolve attempt' },
  });
  assert.equal(blockedResolve.status, 409);
  assert.equal(blockedResolve.json.error.code, 'CONDITION_STILL_ACTIVE');

  // 7. HR returns to 72 -> existing alert auto-resolves cleanly
  const t7 = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 72, spo2: 98 });
  assert.equal(t7.status, 201);
  assert.equal(t7.json.vital.clinicalStatus, 'normal');
  assert.equal(t7.json.resolvedAlerts.length, 1);
  assert.equal(t7.json.resolvedAlerts[0].id, episode1Id);
  assert.equal(t7.json.resolvedAlerts[0].status, 'resolved');

  // 8. HR remains normal -> no new alert
  const t8 = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 74, spo2: 98 });
  assert.equal(t8.json.triggeredAlerts.length, 0);
  assert.equal(t8.json.resolvedAlerts.length, 0);

  // 9. HR becomes 125 again after recovery -> creates ONE NEW alert episode
  const t9 = await ingestVital({ nodeUid: newNodeUid, patientId: epPatientId, heartRate: 125, spo2: 98 });
  assert.equal(t9.status, 201);
  assert.equal(t9.json.triggeredAlerts.length, 1);
  const episode2Id = t9.json.triggeredAlerts[0].id;
  assert.notEqual(episode2Id, episode1Id);
  assert.equal(t9.json.triggeredAlerts[0].status, 'active');

  await new Promise((r) => setTimeout(r, 120));
  epWs.close();

  // 10. WebSocket emitted critical_alarm ONLY twice (Episode 1 start + Episode 2 start), zero duplicates
  const epCritWs = epWsEvents.filter(
    (e) => e.type === 'critical_alarm' && e.payload?.alert?.patientId === epPatientId
  );
  assert.equal(epCritWs.length, 2);
  assert.deepEqual(
    epCritWs.map((e) => e.payload.alert.id),
    [episode1Id, episode2Id]
  );
  assert.ok(
    epWsEvents.some(
      (e) => e.type === 'alarm_resolved' && e.payload?.alert?.id === episode1Id
    )
  );
});
