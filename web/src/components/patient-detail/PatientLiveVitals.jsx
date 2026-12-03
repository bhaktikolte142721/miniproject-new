import { formatRelativeTime } from '../../utils/wardStatus.js';
import { VitalSparkline } from '../dashboard/VitalSparkline.jsx';

export function PatientLiveVitals({
  patient,
  displayStatus,
  isSignalStale = false,
  staleAfterSeconds = 30,
  alerts = [],
  hrHistory = [],
  spo2History = [],
  nowMs = Date.now(),
}) {
  const latestVital = patient.latestVital;
  const hasLatestVital = Boolean(latestVital);
  const isLiveTelemetry = hasLatestVital && !isSignalStale && displayStatus !== 'no_signal';

  const hasHrAlert = alerts.some(
    (a) => a.status === 'active' && (a.alertType === 'heart_rate_high' || a.alertType === 'heart_rate_low')
  );
  const hasSpo2Alert = alerts.some(
    (a) => a.status === 'active' && a.alertType === 'spo2_low'
  );

  // Preserve the actual last recorded values even when telemetry is stale (do not hide history)
  const hrValue = latestVital?.heartRate != null ? Math.round(latestVital.heartRate) : null;
  const spo2Value = latestVital?.spo2 != null ? Math.round(latestVital.spo2) : null;

  // Derived strictly from backend alertType, clinicalStatus, and telemetry freshness
  const hrTone = !hasLatestVital || hrValue === null
    ? 'no_signal'
    : !isLiveTelemetry
      ? 'stale'
      : hasHrAlert || latestVital?.clinicalStatus === 'abnormal'
        ? 'critical'
        : 'normal';

  const spo2Tone = !hasLatestVital || spo2Value === null
    ? 'no_signal'
    : !isLiveTelemetry
      ? 'stale'
      : hasSpo2Alert || latestVital?.clinicalStatus === 'abnormal'
        ? 'critical'
        : 'normal';

  const hrBadgeText = !hasLatestVital || hrValue === null
    ? 'No Signal'
    : !isLiveTelemetry
      ? alerts.some((a) => a.status === 'active' && a.alertType === 'heart_rate_high')
        ? 'Stale (↑ High)'
        : alerts.some((a) => a.status === 'active' && a.alertType === 'heart_rate_low')
          ? 'Stale (↓ Low)'
          : 'Stale Reading'
      : alerts.some((a) => a.status === 'active' && a.alertType === 'heart_rate_high')
        ? '↑ High'
        : alerts.some((a) => a.status === 'active' && a.alertType === 'heart_rate_low')
          ? '↓ Low'
          : latestVital?.clinicalStatus === 'abnormal'
            ? 'Abnormal'
            : 'Normal';

  const spo2BadgeText = !hasLatestVital || spo2Value === null
    ? 'No Signal'
    : !isLiveTelemetry
      ? hasSpo2Alert
        ? 'Stale (↓ Low)'
        : 'Stale Reading'
      : hasSpo2Alert
        ? '↓ Low'
        : latestVital?.clinicalStatus === 'abnormal'
          ? 'Abnormal'
          : 'Normal';

  const lastSignalAge = latestVital?.recordedAt
    ? formatRelativeTime(latestVital.recordedAt, nowMs)
    : null;

  const headerDotClass = isLiveTelemetry
    ? 'pd-live-dot pd-live-dot--active'
    : hasLatestVital
      ? 'pd-live-dot pd-live-dot--amber'
      : 'pd-live-dot pd-live-dot--stale';

  const headerStatusText = isLiveTelemetry
    ? 'Live Monitoring'
    : hasLatestVital
      ? `Telemetry Status: STALE${lastSignalAge ? ` • Last Signal: ${lastSignalAge}` : ''}`
      : 'No Recent Signal';

  return (
    <section className="pd-card pd-live-vitals" aria-label="Latest vitals">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2">
              <circle cx="12" cy="12" r="2.2" fill="currentColor" stroke="none" />
              <path d="M7.8 16.2a6 6 0 0 1 0-8.4M16.2 7.8a6 6 0 0 1 0 8.4" strokeLinecap="round" />
              <path d="M4.9 19.1a10 10 0 0 1 0-14.2M19.1 4.9a10 10 0 0 1 0 14.2" strokeLinecap="round" />
            </svg>
          </span>
          <h2 className="pd-card__title">
            {isLiveTelemetry ? 'Live Vitals' : 'Latest Recorded Vitals'}
          </h2>
        </div>

        <div className={isLiveTelemetry ? 'pd-live-indicator' : 'pd-live-indicator pd-live-indicator--stale'}>
          <span className={headerDotClass} aria-hidden="true" />
          <span>{headerStatusText}</span>
        </div>
      </div>

      {!isLiveTelemetry && hasLatestVital && (
        <div className="pd-stale-notice" role="status">
          Last recorded values from {lastSignalAge || 'an earlier reading'} (exceeds {staleAfterSeconds}s freshness threshold &mdash; not live telemetry).
        </div>
      )}

      <div className="pd-live-vitals__grid">
        <div className={`pd-vital-box pd-vital-box--${hrTone}`}>
          <div className="pd-vital-box__icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="32" height="32" fill="none" stroke="currentColor" strokeWidth="1.9">
              <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
            </svg>
          </div>

          <div className="pd-vital-box__content">
            <div className="pd-vital-box__top">
              <span className="pd-vital-box__label">Heart Rate</span>
              <span className={`pd-mini-chip pd-mini-chip--${hrTone}`}>{hrBadgeText}</span>
            </div>
            <div className="pd-vital-box__bottom">
              <div className={`pd-vital-box__value pd-vital-box__value--${hrTone}`}>
                {hrValue !== null ? (
                  <>
                    {hrValue} <span>bpm</span>
                  </>
                ) : (
                  '--'
                )}
              </div>
              <VitalSparkline
                values={hrHistory}
                tone={hrTone === 'stale' ? 'warning' : hrTone}
                isNoSignal={!hasLatestVital}
              />
            </div>
          </div>
        </div>

        <div className={`pd-vital-box pd-vital-box--${spo2Tone}`}>
          <div className="pd-vital-box__icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="32" height="32" fill="none" stroke="currentColor" strokeWidth="1.8">
              <path d="M12 4v7" strokeLinecap="round" />
              <path d="M12 10c-2-1.5-5.5-2.2-7.2.4C3.5 12.4 3 16.2 4 18.8c.7 1.7 3.5 1.8 5.2.6 1.2-.8 1.8-2.4 1.8-4.4V10z" />
              <path d="M12 10c2-1.5 5.5-2.2 7.2.4 1.3 2 1.8 5.8.8 8.4-.7 1.7-3.5 1.8-5.2.6-1.2-.8-1.8-2.4-1.8-4.4V10z" />
            </svg>
          </div>

          <div className="pd-vital-box__content">
            <div className="pd-vital-box__top">
              <span className="pd-vital-box__label">
                SpO<sub>2</sub>
              </span>
              <span className={`pd-mini-chip pd-mini-chip--${spo2Tone}`}>{spo2BadgeText}</span>
            </div>
            <div className="pd-vital-box__bottom">
              <div className={`pd-vital-box__value pd-vital-box__value--${spo2Tone}`}>
                {spo2Value !== null ? (
                  <>
                    {spo2Value} <span>%</span>
                  </>
                ) : (
                  '--'
                )}
              </div>
              <VitalSparkline
                values={spo2History}
                tone={spo2Tone === 'stale' ? 'warning' : spo2Tone}
                isNoSignal={!hasLatestVital}
              />
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
