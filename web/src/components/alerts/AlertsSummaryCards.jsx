export function AlertsSummaryCards({
  totalCount = 0,
  criticalCount = 0,
  warningCount = 0,
  acknowledgedTodayCount = 0,
}) {
  return (
    <section className="al-stats-grid" aria-label="Alert summary counts">
      <div className="pb-stat-card pb-stat-card--total">
        <div className="pb-stat-card__icon pb-stat-card__icon--mustard" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
            <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
            <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--white">{totalCount}</div>
        <div className="pb-stat-card__label pb-stat-card__label--white">Total Alerts</div>
      </div>

      <div className="pb-stat-card pb-stat-card--alert">
        <div className="pb-stat-card__icon pb-stat-card__icon--red" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
            <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
            <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--red">{criticalCount}</div>
        <div className="pb-stat-card__label">Critical</div>
      </div>

      <div className="pb-stat-card pb-stat-card--occupied">
        <div className="pb-stat-card__icon pb-stat-card__icon--mustard-dark" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
            <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
            <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="pb-stat-card__value">{warningCount}</div>
        <div className="pb-stat-card__label">Warning</div>
      </div>

      <div className="pb-stat-card pb-stat-card--normal">
        <div className="pb-stat-card__icon pb-stat-card__icon--green" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <circle cx="12" cy="12" r="9.5" />
            <polyline points="8 12.5 10.8 15.2 16.2 9.5" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--green">{acknowledgedTodayCount}</div>
        <div className="pb-stat-card__label">Acknowledged (Today)</div>
      </div>
    </section>
  );
}
