import { env } from './env.js';

/**
 * Centralized clinical thresholds and telemetry evaluation logic.
 * All threshold checks across services and alerts must read from this module.
 */
export const CLINICAL_THRESHOLDS = Object.freeze({
  heartRate: Object.freeze({
    minNormalBpm: 50,
    maxNormalBpm: 100,
  }),
  spo2: Object.freeze({
    minNormalPercent: 92,
  }),
  telemetry: Object.freeze({
    staleAfterSeconds: env.telemetryStaleSeconds,
  }),
});

/**
 * Evaluate a vital signs sample against centralized clinical rules.
 * Missing or stale telemetry is never classified as 'normal'.
 *
 * @param {object} params
 * @param {number|null|undefined} params.heartRate
 * @param {number|null|undefined} params.spo2
 * @param {string} [params.telemetryStatus='valid']
 * @param {Date|string|number|null} [params.recordedAt]
 * @param {Date} [params.now]
 * @returns {{ clinicalStatus: 'normal'|'abnormal'|'unknown', isStale: boolean, isMissing: boolean, anomalies: string[] }}
 */
export function evaluateClinicalStatus({
  heartRate,
  spo2,
  telemetryStatus = 'valid',
  recordedAt = null,
  now = new Date(),
}) {
  const anomalies = [];
  const hasHeartRate = typeof heartRate === 'number' && Number.isFinite(heartRate);
  const hasSpo2 = typeof spo2 === 'number' && Number.isFinite(spo2);

  let isStale = telemetryStatus === 'stale';
  if (!isStale && recordedAt !== null && recordedAt !== undefined) {
    const recordedMs = new Date(recordedAt).getTime();
    if (!Number.isNaN(recordedMs)) {
      const ageSeconds = (now.getTime() - recordedMs) / 1000;
      if (ageSeconds > CLINICAL_THRESHOLDS.telemetry.staleAfterSeconds) {
        isStale = true;
      }
    }
  }

  const isMissing =
    telemetryStatus === 'missing' ||
    telemetryStatus === 'sensor_error' ||
    !hasHeartRate ||
    !hasSpo2;

  if (hasHeartRate) {
    if (heartRate < CLINICAL_THRESHOLDS.heartRate.minNormalBpm) {
      anomalies.push('heart_rate_low');
    } else if (heartRate > CLINICAL_THRESHOLDS.heartRate.maxNormalBpm) {
      anomalies.push('heart_rate_high');
    }
  }

  if (hasSpo2 && spo2 < CLINICAL_THRESHOLDS.spo2.minNormalPercent) {
    anomalies.push('spo2_low');
  }

  if (anomalies.length > 0) {
    return { clinicalStatus: 'abnormal', isStale, isMissing, anomalies };
  }

  if (isStale || isMissing || telemetryStatus !== 'valid') {
    return { clinicalStatus: 'unknown', isStale, isMissing, anomalies };
  }

  return { clinicalStatus: 'normal', isStale: false, isMissing: false, anomalies: [] };
}
