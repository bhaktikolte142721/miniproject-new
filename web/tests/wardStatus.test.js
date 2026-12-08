import assert from 'node:assert/strict';
import test from 'node:test';
import { derivePatientDisplayStatus, isTelemetryStale } from '../src/utils/wardStatus.js';

const nowMs = Date.parse('2026-12-08T15:00:00.000Z');
const historicalCritical = {
  latestVital: {
    clinicalStatus: 'abnormal',
    telemetryStatus: 'valid',
    recordedAt: '2026-12-07T09:29:07.122Z',
  },
};

test('an old abnormal reading does not keep a disconnected bed marked as live', () => {
  assert.equal(derivePatientDisplayStatus(historicalCritical, [], 30, nowMs), 'no_signal');
});

test('a fresh abnormal reading still displays as critical', () => {
  const patient = {
    latestVital: { ...historicalCritical.latestVital, recordedAt: new Date(nowMs - 3000).toISOString() },
  };
  assert.equal(derivePatientDisplayStatus(patient, [], 30, nowMs), 'critical');
});

test('an active critical alert is preserved even when its bed stops reporting', () => {
  assert.equal(isTelemetryStale(historicalCritical.latestVital, 30, nowMs), true);
  assert.equal(derivePatientDisplayStatus(historicalCritical, [{ severity: 'critical' }], 30, nowMs), 'critical');
});
