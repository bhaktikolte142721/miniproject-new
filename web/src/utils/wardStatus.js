/**
 * Pure display-status helpers derived strictly from backend clinicalStatus,
 * telemetryStatus, alerts, and backend-configured staleAfterSeconds.
 * Never duplicates backend clinical vital threshold math.
 */

export function formatRelativeTime(isoString, nowMs = Date.now()) {
  if (!isoString) return 'No telemetry yet';
  const ts = Date.parse(isoString);
  if (Number.isNaN(ts)) return 'Unknown time';

  const diffSec = Math.max(0, Math.floor((nowMs - ts) / 1000));
  if (diffSec < 5) return 'just now';
  if (diffSec < 60) return `${diffSec} sec ago`;

  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) return `${diffMin} min ago`;

  const diffHr = Math.floor(diffMin / 60);
  if (diffHr < 24) return `${diffHr} hr ago`;

  const diffDays = Math.floor(diffHr / 24);
  return `${diffDays}d ago`;
}

export function isTelemetryStale(latestVital, staleAfterSeconds, nowMs = Date.now()) {
  if (!latestVital) return true;
  if (latestVital.telemetryStatus && latestVital.telemetryStatus !== 'valid') {
    return true;
  }
  if (!latestVital.recordedAt) return true;

  const recordedMs = Date.parse(latestVital.recordedAt);
  if (Number.isNaN(recordedMs)) return true;

  if (typeof staleAfterSeconds === 'number' && staleAfterSeconds > 0) {
    return (nowMs - recordedMs) / 1000 > staleAfterSeconds;
  }

  return false;
}

/**
 * Derive visual status bucket for a patient row strictly from backend fields.
 * Missing or stale telemetry is never treated as 'normal'.
 *
 * @returns {'critical' | 'warning' | 'no_signal' | 'normal'}
 */
export function derivePatientDisplayStatus(
  patient,
  patientAlerts = [],
  staleAfterSeconds = 30,
  nowMs = Date.now()
) {
  const hasCriticalAlert = patientAlerts.some((a) => a.severity === 'critical');
  const latestVital = patient?.latestVital || null;
  const staleOrMissing = isTelemetryStale(latestVital, staleAfterSeconds, nowMs);

  if (hasCriticalAlert) {
    return 'critical';
  }

  if (
    !latestVital ||
    staleOrMissing ||
    latestVital.clinicalStatus === 'unknown' ||
    patientAlerts.some(
      (a) => a.alertType === 'telemetry_stale' || a.alertType === 'telemetry_missing' || a.alertType === 'device_offline'
    )
  ) {
    return 'no_signal';
  }

  if (latestVital.clinicalStatus === 'abnormal') {
    return 'critical';
  }

  if (patientAlerts.length > 0) {
    return 'warning';
  }

  if (latestVital.clinicalStatus === 'normal') {
    return 'normal';
  }

  return 'no_signal';
}
