export function WardSummaryCards({
  bedsCount = 0,
  normalCount = 0,
  activeAlertsCount = 0,
  noSignalCount = 0,
}) {
  return (
    <section className="dash-stats-grid" aria-label="Ward summary statistics">
      <div className="dash-stat-card dash-stat-card--beds">
        <div className="dash-stat-card__icon" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor">
            <path d="M2 7v11h2v-3h16v3h2v-6a4 4 0 0 0-4-4H9v4H4V7H2z" />
            <circle cx="6.5" cy="9.5" r="1.5" />
          </svg>
        </div>
        <div className="dash-stat-card__value">{bedsCount}</div>
        <div className="dash-stat-card__label">Total Beds</div>
        <div className="dash-stat-card__meta">
          {bedsCount === 0 ? 'No active beds' : 'Ward capacity'}
        </div>
      </div>

      <div className="dash-stat-card dash-stat-card--normal">
        <div className="dash-stat-card__icon dash-stat-card__icon--green" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2.1">
            <circle cx="12" cy="12" r="9.5" />
            <polyline points="8 12.5 10.8 15.2 16.2 9.5" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </div>
        <div className="dash-stat-card__value dash-stat-card__value--green">{normalCount}</div>
        <div className="dash-stat-card__label">Monitoring</div>
        <div className="dash-stat-card__meta">Recent valid telemetry</div>
      </div>

      <div className="dash-stat-card dash-stat-card--alert">
        <div className="dash-stat-card__icon dash-stat-card__icon--red" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2.1">
            <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
            <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
            <circle cx="12" cy="17.2" r="1" fill="currentColor" stroke="none" />
          </svg>
        </div>
        <div className="dash-stat-card__value dash-stat-card__value--red">{activeAlertsCount}</div>
        <div className="dash-stat-card__label">Active Alerts</div>
        <div className="dash-stat-card__meta">
          {activeAlertsCount === 0 ? 'All clear' : 'Requires attention'}
        </div>
      </div>

      <div className="dash-stat-card dash-stat-card--stale">
        <div className="dash-stat-card__icon dash-stat-card__icon--slate" aria-hidden="true">
          <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2">
            <path d="M2 8.8A15 15 0 0 1 22 8.8" strokeLinecap="round" />
            <path d="M5.5 12.6a10 10 0 0 1 13 0" strokeLinecap="round" />
            <path d="M9.2 16.3a5 5 0 0 1 5.6 0" strokeLinecap="round" />
            <circle cx="12" cy="19.5" r="1.2" fill="currentColor" stroke="none" />
            <line x1="4" y1="4" x2="20" y2="20" strokeLinecap="round" />
          </svg>
        </div>
        <div className="dash-stat-card__value">{noSignalCount}</div>
        <div className="dash-stat-card__label">No Recent Signal</div>
        <div className="dash-stat-card__meta">
          {noSignalCount === 0 ? 'All signals current' : 'Needs attention'}
        </div>
      </div>
    </section>
  );
}
