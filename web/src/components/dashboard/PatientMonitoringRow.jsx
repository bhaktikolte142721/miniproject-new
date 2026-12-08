import { formatRelativeTime, isTelemetryStale } from '../../utils/wardStatus.js';
import { VitalSparkline } from './VitalSparkline.jsx';

function StatusBadge({ status, signalMode }) {
  if (status === 'critical') {
    return (
      <span className="dash-status-pill dash-status-pill--critical">
        <span aria-hidden="true">▲</span> CRITICAL
      </span>
    );
  }
  if (signalMode === 'stale' || status === 'warning') {
    return (
      <span className="dash-status-pill dash-status-pill--warning">
        <span aria-hidden="true">!</span> STALE
      </span>
    );
  }
  if (status === 'normal') {
    return (
      <span className="dash-status-pill dash-status-pill--normal">
        <span aria-hidden="true">✓</span> NORMAL
      </span>
    );
  }
  return (
    <span className="dash-status-pill dash-status-pill--no-signal">
      <span aria-hidden="true">&times;</span> NO RECENT SIGNAL
    </span>
  );
}

export function PatientMonitoringRow({
  patient,
  displayStatus,
  patientAlerts = [],
  staleAfterSeconds = 30,
  hrHistory = [],
  spo2History = [],
  onSelectPatient,
  nowMs = Date.now(),
}) {
  const latestVital = patient.latestVital;
  const isNoSignal =
    displayStatus === 'no_signal' || isTelemetryStale(latestVital, staleAfterSeconds, nowMs);

  const hasStaleAlert = patientAlerts.some((a) => a.alertType === 'telemetry_stale');
  const recordedAgeSec = latestVital?.recordedAt
    ? (nowMs - Date.parse(latestVital.recordedAt)) / 1000
    : Infinity;
  const isStaleSignal =
    isNoSignal &&
    Boolean(latestVital) &&
    (latestVital.telemetryStatus === 'stale' ||
      hasStaleAlert ||
      (Number.isFinite(recordedAgeSec) && recordedAgeSec > staleAfterSeconds));

  const signalMode = !isNoSignal ? 'live' : isStaleSignal ? 'stale' : 'no_signal';

  const hasDeviceConnectionProblem =
    patient.assignedDevice?.status === 'offline' ||
    patient.assignedDevice?.status === 'maintenance' ||
    patient.assignedDevice?.status === 'decommissioned' ||
    latestVital?.telemetryStatus === 'sensor_error' ||
    patientAlerts.some((a) => a.alertType === 'device_offline');

  const noSignalNote = hasDeviceConnectionProblem
    ? 'Device connection requires attention'
    : signalMode === 'stale'
      ? 'Telemetry is stale'
      : 'No recent telemetry';

  const hrValue =
    !isNoSignal && latestVital?.heartRate !== null && latestVital?.heartRate !== undefined
      ? Math.round(latestVital.heartRate)
      : null;

  const spo2Value =
    !isNoSignal && latestVital?.spo2 !== null && latestVital?.spo2 !== undefined
      ? Math.round(latestVital.spo2)
      : null;

  const hasHrAlert = patientAlerts.some(
    (a) => a.alertType === 'heart_rate_high' || a.alertType === 'heart_rate_low'
  );
  const hasSpo2Alert = patientAlerts.some((a) => a.alertType === 'spo2_low');
  const hasSpecificVitalAlert = hasHrAlert || hasSpo2Alert;

  const hrTone =
    hrValue === null
      ? 'no_signal'
      : hasHrAlert || (!hasSpecificVitalAlert && displayStatus === 'critical')
        ? 'critical'
        : displayStatus === 'warning'
          ? 'warning'
          : 'normal';

  const spo2Tone =
    spo2Value === null
      ? 'no_signal'
      : hasSpo2Alert || (!hasSpecificVitalAlert && displayStatus === 'critical')
        ? 'critical'
        : displayStatus === 'warning'
          ? 'warning'
          : 'normal';

  const timeLabel = latestVital?.recordedAt
    ? isNoSignal
      ? `Last signal ${formatRelativeTime(latestVital.recordedAt, nowMs)}`
      : `Updated ${formatRelativeTime(latestVital.recordedAt, nowMs)}`
    : 'No telemetry recorded';

  const rowClassName =
    displayStatus === 'critical'
      ? 'dash-patient-row dash-patient-row--critical'
      : signalMode === 'stale'
        ? 'dash-patient-row dash-patient-row--stale'
        : isNoSignal
          ? 'dash-patient-row dash-patient-row--no-signal'
          : 'dash-patient-row';

  return (
    <article className={rowClassName}>
      <button
        type="button"
        className="dash-patient-row__trigger"
        onClick={() => onSelectPatient(patient.id)}
      >
        <div className="dash-patient-row__bed-badge">
          <svg viewBox="0 0 24 24" width="21" height="21" fill="#f2b334" aria-hidden="true">
            <path d="M2 7v11h2v-3h16v3h2v-6a4 4 0 0 0-4-4H9v4H4V7H2z" />
            <circle cx="6.5" cy="9.5" r="1.5" />
          </svg>
          <span>{patient.bedNumber ? `Bed ${patient.bedNumber}` : 'No Bed'}</span>
        </div>

        <div className="dash-patient-row__identity">
          <div className="dash-patient-row__name">{patient.fullName}</div>
          <div className="dash-patient-row__code">
            {patient.patientCode} &bull; {patient.ward}
          </div>
          {isNoSignal && (
            <div className="dash-patient-row__conn-note">
              {noSignalNote}
            </div>
          )}
        </div>

        <div className="dash-patient-row__metric">
          <div className="dash-patient-row__metric-top">
            <svg
              viewBox="0 0 24 24"
              width="15"
              height="15"
              fill={
                hrTone === 'critical'
                  ? '#c8372d'
                  : hrTone === 'warning'
                    ? '#c58816'
                    : hrTone === 'no_signal'
                      ? '#64748b'
                      : '#248f52'
              }
              aria-hidden="true"
            >
              <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
            </svg>
            <span className="dash-patient-row__metric-label">HR</span>
          </div>
          <div className={`dash-patient-row__metric-val dash-patient-row__metric-val--${hrTone}`}>
            {hrValue !== null ? (
              <>
                {hrValue} <span>bpm</span>
              </>
            ) : (
              '--'
            )}
            {hrTone === 'critical' && (
              <span className="dash-metric-tag dash-metric-tag--critical">CRITICAL</span>
            )}
            {hrTone === 'warning' && (
              <span className="dash-metric-tag dash-metric-tag--warning">WARNING</span>
            )}
            {hrTone === 'normal' && (
              <span className="dash-metric-tag dash-metric-tag--normal">NORMAL</span>
            )}
          </div>
          <VitalSparkline values={hrHistory} tone={hrTone} isNoSignal={isNoSignal} />
        </div>

        <div className="dash-patient-row__metric">
          <div className="dash-patient-row__metric-top">
            <svg
              viewBox="0 0 24 24"
              width="15"
              height="15"
              fill="none"
              stroke={
                spo2Tone === 'critical'
                  ? '#c8372d'
                  : spo2Tone === 'warning'
                    ? '#c58816'
                    : spo2Tone === 'no_signal'
                      ? '#64748b'
                      : '#248f52'
              }
              strokeWidth="1.9"
              aria-hidden="true"
            >
              <path d="M12 4v7" strokeLinecap="round" />
              <path d="M12 10c-2-1.5-5.5-2.2-7.2.4C3.5 12.4 3 16.2 4 18.8c.7 1.7 3.5 1.8 5.2.6 1.2-.8 1.8-2.4 1.8-4.4V10z" />
              <path d="M12 10c2-1.5 5.5-2.2 7.2.4 1.3 2 1.8 5.8.8 8.4-.7 1.7-3.5 1.8-5.2.6-1.2-.8-1.8-2.4-1.8-4.4V10z" />
            </svg>
            <span className="dash-patient-row__metric-label">
              SpO<sub>2</sub>
            </span>
          </div>
          <div className={`dash-patient-row__metric-val dash-patient-row__metric-val--${spo2Tone}`}>
            {spo2Value !== null ? `${spo2Value}%` : '--'}
            {spo2Tone === 'critical' && (
              <span className="dash-metric-tag dash-metric-tag--critical">CRITICAL</span>
            )}
            {spo2Tone === 'warning' && (
              <span className="dash-metric-tag dash-metric-tag--warning">WARNING</span>
            )}
            {spo2Tone === 'normal' && (
              <span className="dash-metric-tag dash-metric-tag--normal">NORMAL</span>
            )}
          </div>
          <VitalSparkline values={spo2History} tone={spo2Tone} isNoSignal={isNoSignal} />
        </div>

        <div className="dash-patient-row__status-col">
          <StatusBadge status={displayStatus} signalMode={signalMode} />
          <div className={`dash-signal-line dash-signal-line--${signalMode}`}>
            <span className="dash-signal-line__dot" aria-hidden="true" />
            <span>
              {signalMode === 'live'
                ? 'LIVE'
                : signalMode === 'stale'
                  ? 'STALE'
                  : 'NO RECENT SIGNAL'}
            </span>
            {latestVital?.recordedAt && (
              <>
                <span className="dash-signal-line__sep" aria-hidden="true">&bull;</span>
                <span className="dash-patient-row__time">{timeLabel}</span>
              </>
            )}
          </div>
          <span className="dash-patient-row__view-cue">VIEW &rarr;</span>
        </div>
      </button>
    </article>
  );
}
