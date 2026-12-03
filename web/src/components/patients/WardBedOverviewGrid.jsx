export function WardBedOverviewGrid({
  wardLabel = 'Ward',
  rows = [],
  onSelectPatient,
}) {
  return (
    <section className="pb-overview-card" aria-label="Ward bed overview">
      <div className="pb-overview-card__header">
        <div className="pb-section-heading-group">
          <span className="pb-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="2">
              <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
              <circle cx="6.2" cy="10.5" r="1.4" fill="currentColor" stroke="none" />
            </svg>
          </span>
          <h2 className="pb-section-heading">{wardLabel} Bed Overview</h2>
        </div>

        <div className="pb-legend" aria-label="Bed status legend">
          <span className="pb-legend__item">
            <span className="pb-dot pb-dot--normal" /> Normal
          </span>
          <span className="pb-legend__item">
            <span className="pb-dot pb-dot--critical" /> Critical
          </span>
          <span className="pb-legend__item">
            <span className="pb-dot pb-dot--warning" /> Warning
          </span>
          <span className="pb-legend__item">
            <span className="pb-dot pb-dot--no_signal" /> No Signal
          </span>
        </div>
      </div>

      {rows.length === 0 ? (
        <div className="pb-empty-inline">
          No beds or active patients match the current ward or search filter.
        </div>
      ) : (
        <div className="pb-bed-grid">
          {rows.map(({ patient, displayStatus }) => (
            <button
              key={patient.id}
              type="button"
              className={`pb-bed-tile pb-bed-tile--${displayStatus}`}
              onClick={() => onSelectPatient(patient.id)}
            >
              <div className="pb-bed-tile__top">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
                  <circle cx="6.2" cy="10.5" r="1.3" fill="currentColor" stroke="none" />
                </svg>
                <span>{patient.bedNumber ? `Bed ${patient.bedNumber}` : 'Unassigned'}</span>
              </div>
              <div className="pb-bed-tile__patient">
                <span className={`pb-dot pb-dot--${displayStatus}`} aria-hidden="true" />
                <span className="pb-bed-tile__name">{patient.fullName}</span>
              </div>
            </button>
          ))}
        </div>
      )}
    </section>
  );
}
