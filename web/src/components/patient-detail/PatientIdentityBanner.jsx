import { formatRelativeTime } from '../../utils/wardStatus.js';

function OverallStatusBadge({ status, isSignalStale }) {
  if (status === 'critical') {
    return (
      <span className="pd-banner-pill pd-banner-pill--critical">
        <span aria-hidden="true">▲</span>{' '}
        {isSignalStale ? 'Critical (Last Recorded)' : 'Critical'}
      </span>
    );
  }
  if (status === 'warning') {
    return (
      <span className="pd-banner-pill pd-banner-pill--warning">
        <span aria-hidden="true">!</span> Warning
      </span>
    );
  }
  if (status === 'normal' && !isSignalStale) {
    return (
      <span className="pd-banner-pill pd-banner-pill--normal">
        <span aria-hidden="true">✓</span> Normal
      </span>
    );
  }
  return (
    <span className="pd-banner-pill pd-banner-pill--no_signal">
      {isSignalStale ? 'Stale / No Recent Signal' : 'No Recent Signal'}
    </span>
  );
}

export function PatientIdentityBanner({
  patient,
  displayStatus,
  isSignalStale = false,
  nowMs = Date.now(),
}) {
  const hasAnySignal = Boolean(patient.latestVital?.recordedAt || patient.assignedDevice?.lastSeenAt);
  const lastSignalText = formatRelativeTime(
    patient.latestVital?.recordedAt || patient.assignedDevice?.lastSeenAt,
    nowMs
  );

  const signalDotClass = !isSignalStale
    ? 'pd-signal-dot pd-signal-dot--live'
    : hasAnySignal
      ? 'pd-signal-dot pd-signal-dot--amber'
      : 'pd-signal-dot pd-signal-dot--stale';

  const telemetryLabel = !hasAnySignal
    ? 'Telemetry Status : NO SIGNAL'
    : isSignalStale
      ? `Telemetry Status : STALE • Last Signal : ${lastSignalText}`
      : `Telemetry Status : LIVE • Last Signal : ${lastSignalText}`;

  return (
    <section className="pd-identity-banner" aria-label="Patient identity summary">
      <div className="pd-identity-banner__left">
        <div className="pd-identity-banner__avatar" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="38" height="38" fill="currentColor">
            <circle cx="12" cy="8.2" r="4" />
            <path d="M4.2 20.5c1.5-3.9 4.4-5.7 7.8-5.7s6.3 1.8 7.8 5.7" />
          </svg>
        </div>

        <div>
          <h2 className="pd-identity-banner__name">{patient.fullName}</h2>
          <div className="pd-identity-banner__id">Patient ID : {patient.patientCode}</div>
          <div className="pd-identity-banner__location">
            <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
              <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
              <circle cx="6.2" cy="10.5" r="1.3" fill="currentColor" stroke="none" />
            </svg>
            <span>
              {patient.bedNumber ? `Bed : ${patient.bedNumber}` : 'Bed : Unassigned'} &nbsp;|&nbsp;{' '}
              {patient.ward || '—'}
            </span>
          </div>
        </div>
      </div>

      <div className="pd-identity-banner__meta">
        <div className="pd-identity-banner__meta-row">
          <span className="pd-identity-banner__meta-label">Age :</span>
          <span>{patient.age ?? '—'}</span>
        </div>
        <div className="pd-identity-banner__meta-row">
          <span className="pd-identity-banner__meta-label">Sex :</span>
          <span>{patient.sex ?? '—'}</span>
        </div>
        <div className="pd-identity-banner__meta-row">
          <span className="pd-identity-banner__meta-label">Status :</span>
          <span>{patient.status}</span>
        </div>
      </div>

      <div className="pd-identity-banner__right">
        <OverallStatusBadge status={displayStatus} isSignalStale={isSignalStale} />
        <div className="pd-identity-banner__signal">
          <span className={signalDotClass} aria-hidden="true" />
          <span>{telemetryLabel}</span>
        </div>
      </div>
    </section>
  );
}
