import { apiRequest } from './apiClient.js';

export const IS_DEV_SIMULATION_ENABLED = import.meta.env.DEV === true;

export const SIMULATION_SCENARIOS = Object.freeze({
  normal: {
    id: 'normal',
    buttonLabel: 'Normal Vitals',
    title: 'Normal Vitals',
    heartRate: 72,
    spo2: 98,
    telemetryStatus: 'valid',
    expectedSeverity: 'normal',
    expectedAlertType: null,
    repeatIntervalMs: 4000,
  },
  critical_high_hr: {
    id: 'critical_high_hr',
    buttonLabel: 'Critical: High HR',
    title: 'Critical High HR',
    heartRate: 125,
    spo2: 98,
    telemetryStatus: 'valid',
    expectedSeverity: 'critical',
    expectedAlertType: 'heart_rate_high',
    repeatIntervalMs: 4000,
  },
  critical_low_hr: {
    id: 'critical_low_hr',
    buttonLabel: 'Critical: Low HR',
    title: 'Critical Low HR',
    heartRate: 45,
    spo2: 98,
    telemetryStatus: 'valid',
    expectedSeverity: 'critical',
    expectedAlertType: 'heart_rate_low',
    repeatIntervalMs: 4000,
  },
  critical_low_spo2: {
    id: 'critical_low_spo2',
    buttonLabel: 'Critical: Low SpO₂',
    title: 'Critical Low SpO₂',
    heartRate: 78,
    spo2: 87,
    telemetryStatus: 'valid',
    expectedSeverity: 'critical',
    expectedAlertType: 'spo2_low',
    repeatIntervalMs: 4000,
  },
  warning_stale: {
    id: 'warning_stale',
    buttonLabel: 'Warning: Stale Telemetry',
    title: 'Warning: Stale Telemetry (>30s)',
    heartRate: 76,
    spo2: 97,
    telemetryStatus: 'stale',
    staleOffsetMs: 45_000,
    expectedSeverity: 'warning',
    expectedAlertType: 'telemetry_stale',
    repeatIntervalMs: 0,
  },
});

function assertDevSimulationEnabled() {
  if (!import.meta.env.DEV) {
    throw new Error('DEMO / SIMULATION MODE is disabled in production builds.');
  }
}

export async function fetchDevSimulationStatus() {
  assertDevSimulationEnabled();
  return apiRequest('/api/dev/simulation/status');
}

export async function setupDevSimulationPatients() {
  assertDevSimulationEnabled();
  return apiRequest('/api/dev/simulation/setup', {
    method: 'POST',
    body: {},
  });
}

export async function sendDevSimulatedTelemetry({
  patientId,
  patientCode,
  heartRate,
  spo2,
  signalQuality = 95,
  telemetryStatus = 'valid',
  recordedAt = undefined,
}) {
  assertDevSimulationEnabled();
  return apiRequest('/api/dev/simulation/telemetry', {
    method: 'POST',
    body: {
      patientId,
      patientCode,
      heartRate,
      spo2,
      signalQuality,
      telemetryStatus,
      ...(recordedAt ? { recordedAt } : {}),
    },
  });
}

export async function cleanupDevSimulationData() {
  assertDevSimulationEnabled();
  return apiRequest('/api/dev/simulation/cleanup', {
    method: 'POST',
    body: {},
  });
}
