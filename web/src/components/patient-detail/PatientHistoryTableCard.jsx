function deriveRowStatusAndRemark(vital) {
  if (!vital) {
    return { tone: 'no_signal', label: 'No Signal', remark: '—' };
  }

  if (vital.telemetryStatus && vital.telemetryStatus !== 'valid') {
    return {
      tone: 'no_signal',
      label: vital.telemetryStatus === 'partial' ? 'Partial Signal' : 'No Signal',
      remark: `Telemetry ${vital.telemetryStatus.replace('_', ' ')}`,
    };
  }

  if (vital.clinicalStatus === 'abnormal') {
    return {
      tone: 'critical',
      label: 'Critical',
      remark: 'Abnormal vital reading',
    };
  }

  if (vital.clinicalStatus === 'normal') {
    return {
      tone: 'normal',
      label: 'Normal',
      remark: 'Within range',
    };
  }

  return {
    tone: 'no_signal',
    label: 'Unknown',
    remark: '—',
  };
}

export function PatientHistoryTableCard({ vitals = [], onViewFullHistory }) {
  const recentRows = vitals.slice(0, 10);

  return (
    <section className="pd-card" aria-label="Patient vital history">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="1.9">
              <path d="M3 12a9 9 0 1 0 3-6.7L3 8" strokeLinecap="round" strokeLinejoin="round" />
              <polyline points="3 3 3 8 8 8" strokeLinecap="round" strokeLinejoin="round" />
              <polyline points="12 7 12 12 15.5 14" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </span>
          <h2 className="pd-card__title">Patient History</h2>
        </div>

        <button type="button" className="pd-link-btn" onClick={onViewFullHistory}>
          View Full History &rarr;
        </button>
      </div>

      {recentRows.length === 0 ? (
        <div className="pd-empty-state">
          No historical vital readings recorded for this patient yet.
        </div>
      ) : (
        <div className="pb-table-scroll">
          <table className="pb-table">
            <thead>
              <tr>
                <th>Date &amp; Time</th>
                <th>HR (bpm)</th>
                <th>
                  SpO<sub>2</sub> (%)
                </th>
                <th>Status</th>
                <th>Remarks</th>
              </tr>
            </thead>
            <tbody>
              {recentRows.map((v) => {
                const { tone, label, remark } = deriveRowStatusAndRemark(v);
                return (
                  <tr
                    key={v.id}
                    className={tone === 'critical' ? 'pb-table__row--critical' : ''}
                  >
                    <td>{new Date(v.recordedAt).toLocaleString()}</td>
                    <td className={`pb-table__vital pb-table__vital--${tone}`}>
                      {v.heartRate != null ? Math.round(v.heartRate) : '—'}
                    </td>
                    <td className={`pb-table__vital pb-table__vital--${tone}`}>
                      {v.spo2 != null ? `${Math.round(v.spo2)}%` : '—'}
                    </td>
                    <td>
                      <span
                        className={`dash-status-pill dash-status-pill--${
                          tone === 'no_signal' ? 'no-signal' : tone
                        } pb-status-pill`}
                      >
                        {label}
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
    </section>
  );
}
