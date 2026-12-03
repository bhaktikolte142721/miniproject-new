import { formatRelativeTime } from '../../utils/wardStatus.js';

function StatusBadge({ status }) {
  if (status === 'critical') {
    return (
      <span className="dash-status-pill dash-status-pill--critical pb-status-pill">
        <span aria-hidden="true">▲</span> Critical
      </span>
    );
  }
  if (status === 'warning') {
    return (
      <span className="dash-status-pill dash-status-pill--warning pb-status-pill">
        <span aria-hidden="true">!</span> Warning
      </span>
    );
  }
  if (status === 'normal') {
    return (
      <span className="dash-status-pill dash-status-pill--normal pb-status-pill">
        <span aria-hidden="true">✓</span> Normal
      </span>
    );
  }
  return (
    <span className="dash-status-pill dash-status-pill--no-signal pb-status-pill">
      No Signal
    </span>
  );
}

export function PatientBedDetailsTable({
  rows = [],
  totalCount = 0,
  page = 1,
  pageSize = 5,
  onPageChange,
  onViewPatient,
  onExportCsv,
  nowMs = Date.now(),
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
    <section className="pb-table-card" aria-label="Patient and bed details">
      <div className="pb-table-card__header">
        <div className="pb-section-heading-group">
          <span className="pb-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="1.9">
              <circle cx="9.5" cy="8.5" r="3.2" />
              <path d="M3.5 19c1-3.3 3.2-4.8 6-4.8s5 1.5 6 4.8" strokeLinecap="round" />
              <circle cx="17" cy="9.5" r="2.2" />
              <path d="M16.5 14.5c2.2.4 3.8 1.6 4.5 4.2" strokeLinecap="round" />
            </svg>
          </span>
          <h2 className="pb-section-heading">Patient &amp; Bed Details</h2>
        </div>

        <button
          type="button"
          className="pb-export-btn"
          onClick={onExportCsv}
          disabled={totalCount === 0}
        >
          <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
            <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" strokeLinecap="round" strokeLinejoin="round" />
            <polyline points="7 10 12 15 17 10" strokeLinecap="round" strokeLinejoin="round" />
            <line x1="12" y1="15" x2="12" y2="3" strokeLinecap="round" />
          </svg>
          <span>Export</span>
        </button>
      </div>

      {rows.length === 0 ? (
        <div className="pb-empty-inline">
          No patient or bed records match the selected criteria.
        </div>
      ) : (
        <div className="pb-table-scroll">
          <table className="pb-table">
            <thead>
              <tr>
                <th>Bed</th>
                <th>Patient ID</th>
                <th>Patient Name</th>
                <th>Age / Sex</th>
                <th>
                  <span className="pb-th-icon">
                    <span aria-hidden="true">♥</span> HR (bpm)
                  </span>
                </th>
                <th>
                  <span className="pb-th-icon">
                    SpO<sub>2</sub> (%)
                  </span>
                </th>
                <th>Status</th>
                <th>Last Updated</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {rows.map(({ patient, displayStatus }) => {
                const latestVital = patient.latestVital;
                const isNoSignal = displayStatus === 'no_signal';
                const hrText =
                  !isNoSignal && latestVital?.heartRate != null
                    ? Math.round(latestVital.heartRate)
                    : '—';
                const spo2Text =
                  !isNoSignal && latestVital?.spo2 != null
                    ? Math.round(latestVital.spo2)
                    : '—';
                const ageSexText =
                  patient.age || patient.sex
                    ? `${patient.age ?? '—'} / ${patient.sex ?? '—'}`
                    : '—';

                return (
                  <tr
                    key={patient.id}
                    className={displayStatus === 'critical' ? 'pb-table__row--critical' : ''}
                  >
                    <td className="pb-table__bed-cell">
                      <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                        <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
                        <circle cx="6.2" cy="10.5" r="1.3" fill="currentColor" stroke="none" />
                      </svg>
                      <span>{patient.bedNumber ? `Bed ${patient.bedNumber}` : 'Unassigned'}</span>
                    </td>
                    <td>{patient.patientCode}</td>
                    <td className="pb-table__name-cell">{patient.fullName}</td>
                    <td>{ageSexText}</td>
                    <td className={`pb-table__vital pb-table__vital--${displayStatus}`}>{hrText}</td>
                    <td className={`pb-table__vital pb-table__vital--${displayStatus}`}>{spo2Text}</td>
                    <td>
                      <StatusBadge status={displayStatus} />
                    </td>
                    <td className="pb-table__time-cell">
                      {formatRelativeTime(latestVital?.recordedAt, nowMs)}
                    </td>
                    <td>
                      <button
                        type="button"
                        className="pb-view-btn"
                        onClick={() => onViewPatient(patient.id)}
                      >
                        <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                          <path d="M2 12s3.8-6.2 10-6.2S22 12 22 12s-3.8 6.2-10 6.2S2 12 2 12z" />
                          <circle cx="12" cy="12" r="2.6" />
                        </svg>
                        <span>View</span>
                      </button>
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
          {totalCount === 0
            ? 'Showing 0 of 0 beds'
            : `Showing ${startIndex} – ${endIndex} of ${totalCount} ${totalCount === 1 ? 'bed' : 'beds'}`}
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
