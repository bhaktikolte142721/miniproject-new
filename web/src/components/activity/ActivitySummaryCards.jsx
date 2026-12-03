export function ActivitySummaryCards({
  totalCount = 0,
  acknowledgedCount = 0,
  patientUpdatesCount = 0,
  authEventsCount = 0,
}) {
  return (
    <section className="na-stats-grid" aria-label="Nurse activity summary metrics">
      <div className="pb-stat-card pb-stat-card--total">
        <div className="pb-stat-card__icon pb-stat-card__icon--mustard" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <rect x="5" y="4" width="14" height="16" rx="2" />
            <path d="M9 4h6v2.5H9z" />
            <line x1="8.5" y1="10.5" x2="15.5" y2="10.5" strokeLinecap="round" />
            <line x1="8.5" y1="14.5" x2="13.5" y2="14.5" strokeLinecap="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--white">{totalCount}</div>
        <div className="pb-stat-card__label pb-stat-card__label--white">
          Total Activities
          <span className="na-stat-sublabel">(Selected Period)</span>
        </div>
      </div>

      <div className="pb-stat-card pb-stat-card--alert">
        <div className="pb-stat-card__icon pb-stat-card__icon--red" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
            <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--red">{acknowledgedCount}</div>
        <div className="pb-stat-card__label">Alert Acknowledged</div>
      </div>

      <div className="pb-stat-card pb-stat-card--occupied">
        <div className="pb-stat-card__icon pb-stat-card__icon--mustard-dark" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 20h9" strokeLinecap="round" />
            <path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z" strokeLinejoin="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value">{patientUpdatesCount}</div>
        <div className="pb-stat-card__label">
          Patient Updates
          <span className="na-stat-sublabel">(Notes / Records)</span>
        </div>
      </div>

      <div className="pb-stat-card na-stat-card--auth">
        <div className="pb-stat-card__icon" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <circle cx="12" cy="12" r="9" />
            <polyline points="11 8 15 12 11 16" strokeLinecap="round" strokeLinejoin="round" />
            <line x1="7" y1="12" x2="15" y2="12" strokeLinecap="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value">{authEventsCount}</div>
        <div className="pb-stat-card__label">Login / Logout Events</div>
      </div>
    </section>
  );
}
