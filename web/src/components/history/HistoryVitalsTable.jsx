export function interpretVitalHistoryRow(vital, clinicalThresholds = null) {
  if (!vital) {
    return { tone: 'no_signal', statusLabel: 'No Recent Signal', remark: 'No Recent Signal' };
  }

  if (vital.telemetryStatus !== 'valid' || vital.clinicalStatus === 'unknown') {
    return {
      tone: 'no_signal',
      statusLabel: 'No Recent Signal',
      remark: 'No Recent Signal',
    };
  }

  if (vital.clinicalStatus === 'abnormal') {
    const reasons = [];
    const hrMin = clinicalThresholds?.heartRate?.minNormalBpm;
    const hrMax = clinicalThresholds?.heartRate?.maxNormalBpm;
    const spo2Min = clinicalThresholds?.spo2?.minNormalPercent;

    if (typeof vital.heartRate === 'number') {
      if (typeof hrMax === 'number' && vital.heartRate > hrMax) reasons.push('High Heart Rate');
      else if (typeof hrMin === 'number' && vital.heartRate < hrMin) reasons.push('Low Heart Rate');
    }
    if (typeof vital.spo2 === 'number' && typeof spo2Min === 'number' && vital.spo2 < spo2Min) {
      reasons.push('Low SpO₂');
    }

    return {
      tone: 'critical',
      statusLabel: 'Abnormal',
      remark: reasons.length > 0 ? reasons.join(', ') : 'Abnormal vital reading',
    };
  }

  if (vital.clinicalStatus === 'normal') {
    return {
      tone: 'normal',
      statusLabel: 'Normal',
      remark: 'Within range',
    };
  }

  return { tone: 'no_signal', statusLabel: 'No Recent Signal', remark: '—' };
}

export function HistoryVitalsTable({
  rows = [],
  totalCount = 0,
  page = 1,
  pageSize = 5,
  sortBy = 'date_desc',
  clinicalThresholds = null,
  onToggleSort,
  onPageChange,
  onExportCsv,
}) {
  const totalPages = Math.max(1, Math.ceil(totalCount / pageSize));
  const safePage = Math.min(page, totalPages);
  const startIndex = totalCount === 0 ? 0 : (safePage - 1) * pageSize + 1;
  const endIndex = Math.min(totalCount, safePage * pageSize);

  const pageNumbers = [];
  for (let p = 1; p <= totalPages; p += 1) {
    pageNumbers.push(p);
  }

  return (
    <section className="pb-table-card" aria-label="Historical vitals table">
      <div className="pb-table-card__header">
        <div className="pb-section-heading-group">
          <span className="pb-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="1.9">
              <rect x="5" y="4" width="14" height="16" rx="2" />
              <path d="M9 4h6v2.5H9z" />
              <line x1="8.5" y1="10.5" x2="15.5" y2="10.5" strokeLinecap="round" />
              <line x1="8.5" y1="14.5" x2="13.5" y2="14.5" strokeLinecap="round" />
            </svg>
          </span>
          <h2 className="pb-section-heading">Historical Vitals</h2>
        </div>

        <button
          type="button"
          className="hs-export-btn"
          onClick={onExportCsv}
          disabled={totalCount === 0}
        >
          <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
            <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" strokeLinecap="round" strokeLinejoin="round" />
            <polyline points="7 10 12 15 17 10" strokeLinecap="round" strokeLinejoin="round" />
            <line x1="12" y1="15" x2="12" y2="3" strokeLinecap="round" />
          </svg>
          <span>Export CSV</span>
        </button>
      </div>

      {rows.length === 0 ? (
        <div className="pb-empty-inline">
          No historical vitals available for this period.
        </div>
      ) : (
        <div className="pb-table-scroll">
          <table className="pb-table">
            <thead>
              <tr>
                <th>
                  <button type="button" className="al-sort-btn" onClick={() => onToggleSort('date')}>
                    <span>Date &amp; Time</span>
                    <span aria-hidden="true">{sortBy === 'date_asc' ? '↑' : '↓'}</span>
                  </button>
                </th>
                <th>
                  <button type="button" className="al-sort-btn" onClick={() => onToggleSort('hr')}>
                    <span>HR (bpm)</span>
                    <span aria-hidden="true">
                      {sortBy === 'hr_desc' ? '↓' : sortBy === 'hr_asc' ? '↑' : '⇅'}
                    </span>
                  </button>
                </th>
                <th>
                  <button type="button" className="al-sort-btn" onClick={() => onToggleSort('spo2')}>
                    <span>
                      SpO<sub>2</sub> (%)
                    </span>
                    <span aria-hidden="true">
                      {sortBy === 'spo2_desc' ? '↓' : sortBy === 'spo2_asc' ? '↑' : '⇅'}
                    </span>
                  </button>
                </th>
                <th>Status</th>
                <th>Remarks</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((v) => {
                const { tone, statusLabel, remark } = interpretVitalHistoryRow(v, clinicalThresholds);
                return (
                  <tr
                    key={v.id}
                    className={tone === 'critical' ? 'pb-table__row--critical' : ''}
                  >
                    <td>
                      <div className="hs-date-cell">
                        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                          <rect x="3" y="4" width="18" height="17" rx="2" />
                          <line x1="3" y1="9.5" x2="21" y2="9.5" />
                          <line x1="8" y1="2.5" x2="8" y2="5.5" strokeLinecap="round" />
                          <line x1="16" y1="2.5" x2="16" y2="5.5" strokeLinecap="round" />
                        </svg>
                        <span>{new Date(v.recordedAt).toLocaleString()}</span>
                      </div>
                    </td>
                    <td className={`pb-table__vital pb-table__vital--${tone}`}>
                      {v.heartRate != null ? Math.round(v.heartRate) : '—'}
                    </td>
                    <td className={`pb-table__vital pb-table__vital--${tone}`}>
                      {v.spo2 != null ? Math.round(v.spo2) : '—'}
                    </td>
                    <td>
                      <span
                        className={`dash-status-pill dash-status-pill--${
                          tone === 'no_signal' ? 'no-signal' : tone
                        } pb-status-pill`}
                      >
                        {statusLabel}
                      </span>
                    </td>
                    <td>{remark}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      <div className="pb-pagination">
        <div className="pb-pagination__summary">
          {totalCount === 0
            ? 'Showing 0 of 0 records'
            : `Showing ${startIndex}–${endIndex} of ${totalCount} ${
                totalCount === 1 ? 'record' : 'records'
              }`}
        </div>

        <div className="pb-pagination__controls">
          <button
            type="button"
            className="pb-page-btn"
            disabled={safePage <= 1}
            onClick={() => onPageChange(safePage - 1)}
            aria-label="Previous page"
          >
            &lsaquo;
          </button>

          {pageNumbers.map((num) => (
            <button
              key={num}
              type="button"
              className={num === safePage ? 'pb-page-btn pb-page-btn--active' : 'pb-page-btn'}
              onClick={() => onPageChange(num)}
            >
              {num}
            </button>
          ))}

          <button
            type="button"
            className="pb-page-btn"
            disabled={safePage >= totalPages}
            onClick={() => onPageChange(safePage + 1)}
            aria-label="Next page"
          >
            &rsaquo;
          </button>
        </div>
      </div>
    </section>
  );
}
