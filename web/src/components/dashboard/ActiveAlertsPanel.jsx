import { formatRelativeTime } from '../../utils/wardStatus.js';

export function ActiveAlertsPanel({
  alerts = [],
  patientsById = new Map(),
  acknowledgingId = null,
  ackError = '',
  onAcknowledge,
  onViewPatient,
  lastSyncedAt = null,
  nowMs = Date.now(),
}) {
  const criticalCount = alerts.filter((a) => a.severity === 'critical').length;
  const warningCount = alerts.filter((a) => a.severity !== 'critical').length;

  return (
    <section
      id="active-alerts-panel"
      className={alerts.length > 0 ? 'dash-alerts-panel' : 'dash-alerts-panel dash-alerts-panel--calm'}
      aria-label="Active alerts"
    >
      <div className="dash-alerts-panel__header">
        <div className="dash-alerts-panel__title-wrap">
          <span className="dash-alerts-panel__warn-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="2.1">
              <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
              <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
              <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
            </svg>
          </span>
          <h2 className="dash-alerts-panel__title">Active Alerts</h2>
        </div>

        <div className="dash-alerts-panel__counts">
          {criticalCount} Critical {criticalCount === 1 ? 'Alert' : 'Alerts'} &bull;{' '}
          {warningCount} {warningCount === 1 ? 'Warning' : 'Warnings'}
        </div>
      </div>

      {ackError && (
        <div className="dash-inline-error" role="alert">
          {ackError}
        </div>
      )}

      {alerts.length === 0 ? (
        <div className="dash-alerts-panel__empty">
          <div className="dash-alerts-panel__empty-main">
            <span className="dash-alerts-panel__calm-check" aria-hidden="true">✓</span>
            <div>
              <strong>No Active Alerts</strong>
              <p>
                All currently connected patients are within their configured clinical thresholds.
              </p>
            </div>
          </div>
          <span className="dash-alerts-panel__checked">
            Last checked {lastSyncedAt ? formatRelativeTime(lastSyncedAt, nowMs) : 'just now'}
          </span>
        </div>
      ) : (
        <div className="dash-alerts-panel__list">
          {alerts.map((alert) => {
            const patient = patientsById.get(alert.patientId);
            const latestVital = patient?.latestVital;
            const hrText =
              latestVital?.heartRate !== null && latestVital?.heartRate !== undefined
                ? `${Math.round(latestVital.heartRate)} bpm`
                : '--';
            const spo2Text =
              latestVital?.spo2 !== null && latestVital?.spo2 !== undefined
                ? `${Math.round(latestVital.spo2)}%`
                : '--';
            const isBusy = acknowledgingId === alert.id;

            return (
              <div key={alert.id} className="dash-alert-card">
                <div className="dash-alert-card__main">
                  <div
                    className={
                      alert.severity === 'critical'
                        ? 'dash-alert-card__pulse-box dash-alert-card__pulse-box--critical'
                        : 'dash-alert-card__pulse-box dash-alert-card__pulse-box--warning'
                    }
                    aria-hidden="true"
                  >
                    <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.9">
                      <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
                      <polyline points="6.5 11.5 9.5 11.5 11 9 13 14 14.5 11.5 17.5 11.5" strokeLinecap="round" strokeLinejoin="round" />
                    </svg>
                  </div>

                  <div className="dash-alert-card__info">
                    <div className="dash-alert-card__heading">{alert.message}</div>
                    <div className="dash-alert-card__subgrid">
                      <div>
                        <div>
                          Patient: <strong>{alert.patientName}</strong>
                        </div>
                        <div>
                          Bed: <strong>{alert.bedNumber || 'Unassigned'}</strong>
                        </div>
                      </div>
                      <div>
                        <div className="dash-alert-card__metric-label">Heart Rate</div>
                        <div className="dash-alert-card__metric-val">{hrText}</div>
                      </div>
                      <div>
                        <div className="dash-alert-card__metric-label">SpO<sub>2</sub></div>
                        <div className="dash-alert-card__metric-val">{spo2Text}</div>
                      </div>
                      <div className="dash-alert-card__detected">
                        <span aria-hidden="true">🕒</span>
                        <div>
                          <div>Detected:</div>
                          <strong>{formatRelativeTime(alert.triggeredAt, nowMs)}</strong>
                        </div>
                      </div>
                    </div>
                  </div>
                </div>

                <div className="dash-alert-card__actions">
                  <button
                    type="button"
                    className="dash-btn-ack"
                    onClick={() => onAcknowledge(alert.id)}
                    disabled={isBusy}
                  >
                    <span>✓</span>
                    <span>{isBusy ? 'Acknowledging...' : 'Acknowledge Alert'}</span>
                  </button>
                  <button
                    type="button"
                    className="dash-btn-view"
                    onClick={() => onViewPatient(alert.patientId)}
                  >
                    <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                      <path d="M2 12s3.8-6.2 10-6.2S22 12 22 12s-3.8 6.2-10 6.2S2 12 2 12z" />
                      <circle cx="12" cy="12" r="2.8" />
                    </svg>
                    <span>View Patient</span>
                  </button>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
