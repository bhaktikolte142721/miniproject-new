import {
  formatActivityDetails,
  formatActivityTimestamp,
  formatNurseDisplayName,
  getActivityPresentation,
} from './activityFormatters.js';

function ActionBadgeIcon({ icon }) {
  switch (icon) {
    case 'bell':
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2.1" aria-hidden="true">
          <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
          <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
        </svg>
      );
    case 'check':
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2.3" aria-hidden="true">
          <polyline points="5 12.5 9.5 17 19 7.5" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      );
    case 'warning':
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2.1" aria-hidden="true">
          <path d="M12 3L2.5 20h19L12 3z" strokeLinejoin="round" />
          <line x1="12" y1="9.5" x2="12" y2="14.5" strokeLinecap="round" />
          <circle cx="12" cy="17.2" r="0.9" fill="currentColor" stroke="none" />
        </svg>
      );
    case 'pencil':
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2.1" aria-hidden="true">
          <path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z" strokeLinejoin="round" />
        </svg>
      );
    case 'eye':
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
          <path d="M2 12s3.8-6.5 10-6.5S22 12 22 12s-3.8 6.5-10 6.5S2 12 2 12z" />
          <circle cx="12" cy="12" r="2.6" />
        </svg>
      );
    case 'login':
    case 'logout':
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2.1" aria-hidden="true">
          <path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4" strokeLinecap="round" />
          <polyline points="10 17 15 12 10 7" strokeLinecap="round" strokeLinejoin="round" />
          <line x1="3" y1="12" x2="15" y2="12" strokeLinecap="round" />
        </svg>
      );
    default:
      return (
        <svg viewBox="0 0 24 24" width="13" height="13" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
          <circle cx="12" cy="12" r="8" />
          <circle cx="12" cy="12" r="2.5" />
        </svg>
      );
  }
}

export function ActivityLogTable({
  rows = [],
  totalCount = 0,
  page = 1,
  pageSize = 8,
  sortDir = 'desc',
  patientsById = new Map(),
  onToggleSort,
  onPageChange,
  onExportCsv,
  onViewPatient,
}) {
  const totalPages = Math.max(1, Math.ceil(totalCount / pageSize));
  const safePage = Math.min(page, totalPages);
  const startIndex = totalCount === 0 ? 0 : (safePage - 1) * pageSize + 1;
  const endIndex = Math.min(totalCount, safePage * pageSize);

  const pageNumbers = [];
  if (totalPages <= 7) {
    for (let p = 1; p <= totalPages; p += 1) {
      pageNumbers.push(p);
    }
  } else {
    const windowSet = new Set([1, totalPages, safePage - 1, safePage, safePage + 1]);
    const sorted = Array.from(windowSet)
      .filter((n) => n >= 1 && n <= totalPages)
      .sort((a, b) => a - b);
    for (let i = 0; i < sorted.length; i += 1) {
      if (i > 0 && sorted[i] - sorted[i - 1] > 1) {
        pageNumbers.push(`ellipsis-${i}`);
      }
      pageNumbers.push(sorted[i]);
    }
  }

  return (
    <section className="pb-table-card" aria-label="Activity log table">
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
          <h2 className="pb-section-heading">Activity Log ({totalCount})</h2>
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
          <span>Export (CSV)</span>
        </button>
      </div>

      {rows.length === 0 ? (
        <div className="pb-empty-inline">
          No nurse activity records match the selected filters and period.
        </div>
      ) : (
        <div className="pb-table-scroll">
          <table className="pb-table na-table">
            <thead>
              <tr>
                <th>
                  <button type="button" className="al-sort-btn" onClick={onToggleSort}>
                    <span>Date &amp; Time</span>
                    <span aria-hidden="true">{sortDir === 'asc' ? '↑' : '↓'}</span>
                  </button>
                </th>
                <th>Nurse</th>
                <th>Action</th>
                <th>Patient / Bed</th>
                <th>Details</th>
                <th>Category</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((item) => {
                const patient = item.patientId ? patientsById.get(item.patientId) || null : null;
                const presentation = getActivityPresentation(item);
                const nurseName = formatNurseDisplayName(item);
                const patientCode = item.patientCode || patient?.patientCode || null;
                const bedNumber = patient?.bedNumber || item.metadata?.bedNumber || null;

                return (
                  <tr key={item.id}>
                    <td>
                      <div className="hs-date-cell">
                        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                          <rect x="3" y="4" width="18" height="17" rx="2" />
                          <line x1="3" y1="9.5" x2="21" y2="9.5" />
                          <line x1="8" y1="2.5" x2="8" y2="5.5" strokeLinecap="round" />
                          <line x1="16" y1="2.5" x2="16" y2="5.5" strokeLinecap="round" />
                        </svg>
                        <span>{formatActivityTimestamp(item.occurredAt)}</span>
                      </div>
                    </td>
                    <td>
                      <div className="na-nurse-cell">
                        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                          <circle cx="12" cy="8" r="3.5" />
                          <path d="M5 20c0-3.5 3.1-5.5 7-5.5s7 2 7 5.5" strokeLinecap="round" />
                        </svg>
                        <span>{nurseName}</span>
                      </div>
                    </td>
                    <td>
                      <span className={`na-action-pill na-action-pill--${presentation.tone}`}>
                        <ActionBadgeIcon icon={presentation.icon} />
                        <span>{presentation.label}</span>
                      </span>
                    </td>
                    <td>
                      {patientCode || bedNumber ? (
                        item.patientId ? (
                          <button
                            type="button"
                            className="na-patient-link"
                            onClick={() => onViewPatient?.(item.patientId)}
                            title="View patient details"
                          >
                            <strong>{patientCode || `P-${item.patientId}`}</strong>
                            {bedNumber && (
                              <>
                                <span className="na-patient-link__sep" aria-hidden="true">
                                  |
                                </span>
                                <span>Bed {bedNumber}</span>
                              </>
                            )}
                          </button>
                        ) : (
                          <span className="na-patient-static">
                            <strong>{patientCode || '—'}</strong>
                            {bedNumber && ` | Bed ${bedNumber}`}
                          </span>
                        )
                      ) : (
                        <span className="na-muted-dash">—</span>
                      )}
                    </td>
                    <td className="na-details-cell">{formatActivityDetails(item, patient)}</td>
                    <td>
                      <span className={`na-category-pill na-category-pill--${presentation.categoryTone}`}>
                        {presentation.categoryLabel}
                      </span>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}

      <div className="pb-pagination">
        <div className="pb-pagination__summary">
          Showing {startIndex} &ndash; {endIndex} of {totalCount} activities
        </div>

        <div className="pb-pagination__controls" aria-label="Activity pagination">
          <button
            type="button"
            className="pb-page-btn"
            disabled={safePage <= 1}
            onClick={() => onPageChange(safePage - 1)}
            aria-label="Previous page"
          >
            &lsaquo;
          </button>

          {pageNumbers.map((num) =>
            typeof num === 'string' ? (
              <span key={num} className="na-page-ellipsis" aria-hidden="true">
                &hellip;
              </span>
            ) : (
              <button
                key={num}
                type="button"
                className={num === safePage ? 'pb-page-btn pb-page-btn--active' : 'pb-page-btn'}
                onClick={() => onPageChange(num)}
              >
                {num}
              </button>
            )
          )}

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
