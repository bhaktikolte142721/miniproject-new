export function PatientsSummaryCards({
  totalBeds = 0,
  occupied = 0,
  normal = 0,
  alertCritical = 0,
  noSignal = 0,
}) {
  return (
    <section className="pb-stats-grid" aria-label="Ward bed summary">
      <div className="pb-stat-card pb-stat-card--total">
        <div className="pb-stat-card__icon pb-stat-card__icon--mustard" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="1.9">
            <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
            <circle cx="6.2" cy="10.5" r="1.4" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--white">{totalBeds}</div>
        <div className="pb-stat-card__label pb-stat-card__label--white">Total Beds</div>
      </div>

      <div className="pb-stat-card pb-stat-card--occupied">
        <div className="pb-stat-card__icon pb-stat-card__icon--mustard-dark" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="1.9">
            <circle cx="9.5" cy="8.5" r="3.2" />
            <path d="M3.5 19c1-3.3 3.2-4.8 6-4.8s5 1.5 6 4.8" strokeLinecap="round" />
            <circle cx="17" cy="9.5" r="2.2" />
            <path d="M16.5 14.5c2.2.4 3.8 1.6 4.5 4.2" strokeLinecap="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value">{occupied}</div>
        <div className="pb-stat-card__label">Occupied</div>
      </div>

      <div className="pb-stat-card pb-stat-card--normal">
        <div className="pb-stat-card__icon pb-stat-card__icon--green" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="1.9">
            <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
            <circle cx="6.2" cy="10.5" r="1.4" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--green">{normal}</div>
        <div className="pb-stat-card__label">Normal</div>
      </div>

      <div className="pb-stat-card pb-stat-card--alert">
        <div className="pb-stat-card__icon pb-stat-card__icon--red" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
            <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
            <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="pb-stat-card__value pb-stat-card__value--red">{alertCritical}</div>
        <div className="pb-stat-card__label">Alert / Critical</div>
      </div>

      <div className="pb-stat-card pb-stat-card--stale">
        <div className="pb-stat-card__icon pb-stat-card__icon--slate" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M2 8.8A15 15 0 0 1 22 8.8" strokeLinecap="round" />
            <path d="M5.5 12.6a10 10 0 0 1 13 0" strokeLinecap="round" />
            <path d="M9.2 16.3a5 5 0 0 1 5.6 0" strokeLinecap="round" />
            <circle cx="12" cy="19.5" r="1.2" fill="currentColor" stroke="none" />
            <line x1="4" y1="4" x2="20" y2="20" strokeLinecap="round" />
          </svg>
        </div>
        <div className="pb-stat-card__value">{noSignal}</div>
        <div className="pb-stat-card__label">No Signal</div>
      </div>
    </section>
  );
}
