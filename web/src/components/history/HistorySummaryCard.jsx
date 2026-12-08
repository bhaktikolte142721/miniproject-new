function computeStats(values) {
  const nums = values.filter((v) => typeof v === 'number' && Number.isFinite(v));
  if (nums.length === 0) {
    return { min: null, max: null, avg: null };
  }
  const min = Math.round(Math.min(...nums));
  const max = Math.round(Math.max(...nums));
  const avg = Math.round(nums.reduce((sum, n) => sum + n, 0) / nums.length);
  return { min, max, avg };
}

export function HistorySummaryCard({ vitals = [] }) {
  const hrStats = computeStats(vitals.map((v) => v.heartRate));
  const spo2Stats = computeStats(vitals.map((v) => v.spo2));

  return (
    <section className="pd-card hs-summary-card" aria-label="Summary for selected range">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2">
              <rect x="4" y="12" width="3.5" height="8" rx="1" />
              <rect x="10.2" y="7" width="3.5" height="13" rx="1" />
              <rect x="16.5" y="4" width="3.5" height="16" rx="1" />
            </svg>
          </span>
          <h2 className="pd-card__title">Summary (Selected Range)</h2>
        </div>
      </div>

      <div className="pb-table-scroll">
        <table className="hs-summary-table">
          <thead>
            <tr>
              <th>Parameter</th>
              <th>Min</th>
              <th>Max</th>
              <th>Average</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td>
                <span className="hs-summary-param">
                  <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="#c8372d" strokeWidth="2" aria-hidden="true">
                    <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
                  </svg>
                  <span>HR (bpm)</span>
                </span>
              </td>
              <td>{hrStats.min !== null ? hrStats.min : '—'}</td>
              <td>{hrStats.max !== null ? hrStats.max : '—'}</td>
              <td>{hrStats.avg !== null ? hrStats.avg : '—'}</td>
            </tr>
            <tr>
              <td>
                <span className="hs-summary-param">
                  <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="#c8372d" strokeWidth="1.9" aria-hidden="true">
                    <path d="M12 4v7" strokeLinecap="round" />
                    <path d="M12 10c-2-1.5-5.5-2.2-7.2.4C3.5 12.4 3 16.2 4 18.8c.7 1.7 3.5 1.8 5.2.6 1.2-.8 1.8-2.4 1.8-4.4V10z" />
                    <path d="M12 10c2-1.5 5.5-2.2 7.2.4 1.3 2 1.8 5.8.8 8.4-.7 1.7-3.5 1.8-5.2.6-1.2-.8-1.8-2.4-1.8-4.4V10z" />
                  </svg>
                  <span>
                    SpO<sub>2</sub> (%)
                  </span>
                </span>
              </td>
              <td>{spo2Stats.min !== null ? spo2Stats.min : '—'}</td>
              <td>{spo2Stats.max !== null ? spo2Stats.max : '—'}</td>
              <td>{spo2Stats.avg !== null ? spo2Stats.avg : '—'}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </section>
  );
}
