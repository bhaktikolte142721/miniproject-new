import { acknowledgeWardAlert, resolveWardAlert } from './wardService.js';

const ALERT_TITLES = {
  heart_rate_high: 'High Heart Rate',
  heart_rate_low: 'Low Heart Rate',
  spo2_low: 'SpO₂ Dangerously Low',
  telemetry_stale: 'No Recent Telemetry Signal',
  telemetry_missing: 'Missing Telemetry Signal',
  device_offline: 'Sensor Device Offline',
};

export function formatAlarmTitle(alert) {
  if (!alert) return 'Clinical Alert';
  return ALERT_TITLES[alert.alertType] || alert.alertType || 'Clinical Alert';
}

export function extractAlarmVitalSummary(alert, patient = null) {
  if (!alert) return '';
  const latest = patient?.latestVital;
  if (latest && latest.telemetryStatus === 'valid') {
    if (alert.alertType === 'spo2_low' && typeof latest.spo2 === 'number') {
      return `SpO₂ ${Math.round(latest.spo2)}%`;
    }
    if (
      (alert.alertType === 'heart_rate_high' || alert.alertType === 'heart_rate_low') &&
      typeof latest.heartRate === 'number'
    ) {
      return `HR ${Math.round(latest.heartRate)} bpm`;
    }
  }
  return alert.message || '';
}

export function sortAlarmsByClinicalPriority(alarms = []) {
  return [...alarms].sort((a, b) => {
    const sevRankA = a.severity === 'critical' ? 0 : 1;
    const sevRankB = b.severity === 'critical' ? 0 : 1;
    if (sevRankA !== sevRankB) return sevRankA - sevRankB;
    const timeA = Date.parse(a.triggeredAt || '') || 0;
    const timeB = Date.parse(b.triggeredAt || '') || 0;
    return timeB - timeA;
  });
}

export function acknowledgeAlarmViaApi(alertId, note = null) {
  return acknowledgeWardAlert(alertId, note);
}

export function resolveAlarmViaApi(alertId, note = null) {
  return resolveWardAlert(alertId, note);
}
