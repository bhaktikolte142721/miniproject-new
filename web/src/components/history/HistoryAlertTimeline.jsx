export function HistoryAlertTimeline({ alerts = [], onViewAllAlerts }) {
  return (
    <section className="pd-card" aria-label="Alert timeline">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon pd-section-icon--red" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2">
              <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
              <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
              <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
            </svg>
          </span>
          <h2 className="pd-card__title">Alert Timeline</h2>
        </div>

        <button type="button" className="pd-link-btn" onClick={onViewAllAlerts}>
          View All Alerts &rarr;
        </button>
      </div>

      {alerts.length === 0 ? (
        <div className="pd-empty-state">
          No historical alerts recorded for this patient in the selected period.
        </div>
      ) : (
        <div className="hs-alert-timeline">
          {alerts.map((alert) => {
            const tone =
              alert.status === 'resolved'
                ? 'resolved'
                : alert.status === 'acknowledged'
                  ? 'acknowledged'
                  : alert.severity === 'critical'
                    ? 'active'
                    : 'warning';

            return (
              <div key={alert.id} className="hs-alert-timeline__item">
                <span
                  className={`hs-alert-timeline__dot hs-alert-timeline__dot--${tone}`}
                  aria-hidden="true"
                />
                <div className={`pd-alert-row pd-alert-row--${tone} hs-alert-timeline__card`}>
                  <div className="pd-alert-row__left">
                    <span className="pd-alert-row__icon" aria-hidden="true">
                      <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2">
                        <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
                        <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
                        <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
                      </svg>
                    </span>
                    <div>
                      <div className="pd-alert-row__msg">{alert.message}</div>
                      <div className="pd-alert-row__meta">
                        {alert.alertType.replace(/_/g, ' ')} &middot;{' '}
                        {new Date(alert.triggeredAt).toLocaleString()}
                      </div>
                    </div>
                  </div>

                  <div className="pd-alert-row__right">
                    <span className={`pd-alert-badge pd-alert-badge--${alert.status}`}>
                      {alert.status === 'acknowledged' && <span aria-hidden="true">✓ </span>}
                      {alert.status.charAt(0).toUpperCase() + alert.status.slice(1)}
                    </span>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
