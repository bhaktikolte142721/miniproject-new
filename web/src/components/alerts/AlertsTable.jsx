import { formatRelativeTime } from '../../utils/wardStatus.js';

const ALERT_TYPE_TITLES = {
  heart_rate_high: 'High Heart Rate',
  heart_rate_low: 'Low Heart Rate',
  spo2_low: 'Low SpO₂',
  telemetry_stale: 'No Recent Signal',
  telemetry_missing: 'Missing Telemetry',
  device_offline: 'Device Offline',
};

function isNoSignalAlert(alertType) {
  return (
    alertType === 'telemetry_stale' ||
    alertType === 'telemetry_missing' ||
    alertType === 'device_offline'
  );
}

function AlertKindIcon({ alertType, severity }) {
  const color = isNoSignalAlert(alertType)
    ? '#475569'
    : severity === 'critical'
      ? '#c8372d'
      : '#c58816';

  if (isNoSignalAlert(alertType)) {
    return (
      <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke={color} strokeWidth="2" aria-hidden="true">
        <path d="M2 8.8A15 15 0 0 1 22 8.8" strokeLinecap="round" />
        <path d="M5.5 12.6a10 10 0 0 1 13 0" strokeLinecap="round" />
        <circle cx="12" cy="18.5" r="1.2" fill={color} stroke="none" />
        <line x1="4" y1="4" x2="20" y2="20" strokeLinecap="round" />
      </svg>
    );
  }

  if (alertType === 'spo2_low') {
    return (
      <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke={color} strokeWidth="1.9" aria-hidden="true">
        <path d="M12 4v7" strokeLinecap="round" />
        <path d="M12 10c-2-1.5-5.5-2.2-7.2.4C3.5 12.4 3 16.2 4 18.8c.7 1.7 3.5 1.8 5.2.6 1.2-.8 1.8-2.4 1.8-4.4V10z" />
        <path d="M12 10c2-1.5 5.5-2.2 7.2.4 1.3 2 1.8 5.8.8 8.4-.7 1.7-3.5 1.8-5.2.6-1.2-.8-1.8-2.4-1.8-4.4V10z" />
      </svg>
    );
  }

  return (
    <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke={color} strokeWidth="1.9" aria-hidden="true">
      <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
    </svg>
  );
}

function getCurrentValueText(alert, patient) {
  if (isNoSignalAlert(alert.alertType)) {
    return '—';
  }
  const latest = patient?.latestVital;
  if (latest && latest.telemetryStatus === 'valid') {
    if (
      (alert.alertType === 'heart_rate_high' || alert.alertType === 'heart_rate_low') &&
      latest.heartRate != null
    ) {
      return `${Math.round(latest.heartRate)} bpm`;
    }
    if (alert.alertType === 'spo2_low' && latest.spo2 != null) {
      return `${Math.round(latest.spo2)}%`;
    }
  }
  const match = String(alert.message || '').match(/\(([^)]+)\)\s*$/);
  return match ? match[1] : '—';
}

export function AlertsTable({
  tab = 'active',
  rows = [],
  totalCount = 0,
  page = 1,
  pageSize = 5,
  wsStatus = 'connecting',
  patientsById = new Map(),
  acknowledgingId = null,
  resolvingId = null,
  sortBy = 'time_desc',
  onToggleSort,
  onPageChange,
  onAcknowledge,
  onResolve,
  onViewPatient,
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
    <section className="pb-table-card al-table-card" aria-label="Alerts table">
      <div className="pb-table-card__header">
        <div className="pb-section-heading-group">
          <span className="pb-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="2">
              <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
              <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
            </svg>
          </span>
          <h2 className="pb-section-heading">
            {tab === 'active' ? `Active Alerts (${totalCount})` : `Alert History (${totalCount})`}
          </h2>
        </div>

        <div className="dash-monitoring__sync-text">
          <span className={`dash-ws-dot dash-ws-dot--${wsStatus}`} aria-hidden="true" />
          <span>
            {wsStatus === 'connected' ? 'Auto-updating (Live)' : `Stream ${wsStatus}`}
          </span>
        </div>
      </div>

      {rows.length === 0 ? (
        <div className="pb-empty-inline">
          {tab === 'active' ? 'No active alerts' : 'No alert history matches the current filters'}
        </div>
      ) : (
        <div className="pb-table-scroll">
          <table className="pb-table al-table">
            <thead>
              <tr>
                <th>
                  <button
                    type="button"
                    className="al-sort-btn"
                    onClick={() => onToggleSort('time')}
                  >
                    <span>Time Detected</span>
                    <span aria-hidden="true">{sortBy === 'time_asc' ? '↑' : '↓'}</span>
                  </button>
                </th>
                <th>
                  <button
                    type="button"
                    className="al-sort-btn"
                    onClick={() => onToggleSort('patient')}
                  >
                    <span>Patient / Bed</span>
                    <span aria-hidden="true">
                      {sortBy === 'patient_desc' ? '↓' : sortBy === 'patient_asc' ? '↑' : '⇅'}
                    </span>
                  </button>
                </th>
                <th>Alert Details</th>
                <th>Current Value</th>
                <th>Severity</th>
                <th>Status</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {rows.map((alert) => {
                const patient = patientsById.get(alert.patientId);
                const noSignal = isNoSignalAlert(alert.alertType);
                const currentVal = getCurrentValueText(alert, patient);
                const detectedDate = new Date(alert.triggeredAt);
                const timeStr = detectedDate.toLocaleTimeString([], {
                  hour: '2-digit',
                  minute: '2-digit',
                });
                const dateStr = detectedDate.toLocaleDateString([], {
                  day: '2-digit',
                  month: 'short',
                  year: 'numeric',
                });

                const rowClass =
                  alert.status === 'active'
                    ? noSignal
                      ? ''
                      : alert.severity === 'critical'
                        ? 'al-row--critical'
                        : 'al-row--warning'
                    : '';

                return (
                  <tr key={alert.id} className={rowClass}>
                    <td>
                      <div className="al-time-cell">
                        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                          <rect x="3" y="4" width="18" height="17" rx="2" />
                          <line x1="3" y1="9.5" x2="21" y2="9.5" />
                          <line x1="8" y1="2.5" x2="8" y2="5.5" strokeLinecap="round" />
                          <line x1="16" y1="2.5" x2="16" y2="5.5" strokeLinecap="round" />
                        </svg>
                        <div>
                          <div className="al-time-cell__main">{timeStr}</div>
                          <div className="al-time-cell__sub">
                            {dateStr} &middot; {formatRelativeTime(alert.triggeredAt, nowMs)}
                          </div>
                        </div>
                      </div>
                    </td>

                    <td>
                      <div className="al-patient-cell">
                        <svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                          <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
                          <circle cx="6.2" cy="10.5" r="1.3" fill="currentColor" stroke="none" />
                        </svg>
                        <div>
                          <div className="al-patient-cell__name">{alert.patientName}</div>
                          <div className="al-patient-cell__sub">
                            {alert.bedNumber ? `Bed ${alert.bedNumber}` : 'Unassigned'} &nbsp;|&nbsp;{' '}
                            {alert.ward || '—'}
                          </div>
                        </div>
                      </div>
                    </td>

                    <td>
                      <div className="al-details-cell">
                        <AlertKindIcon alertType={alert.alertType} severity={alert.severity} />
                        <div>
                          <div className="al-details-cell__title">
                            {ALERT_TYPE_TITLES[alert.alertType] || alert.alertType}
                          </div>
                          <div className="al-details-cell__msg">{alert.message}</div>
                        </div>
                      </div>
                    </td>

                    <td
                      className={
                        noSignal
                          ? 'al-value-cell al-value-cell--muted'
                          : alert.severity === 'critical'
                            ? 'al-value-cell al-value-cell--critical'
                            : 'al-value-cell al-value-cell--warning'
                      }
                    >
                      {currentVal}
                    </td>

                    <td>
                      {noSignal ? (
                        <span className="dash-status-pill dash-status-pill--no-signal pb-status-pill">
                          No Signal
                        </span>
                      ) : alert.severity === 'critical' ? (
                        <span className="dash-status-pill dash-status-pill--critical pb-status-pill">
                          <span aria-hidden="true">▲</span> Critical
                        </span>
                      ) : (
                        <span className="dash-status-pill dash-status-pill--warning pb-status-pill">
                          <span aria-hidden="true">!</span> Warning
                        </span>
                      )}
                    </td>

                    <td>
                      <span className={`pd-alert-badge pd-alert-badge--${alert.status}`}>
                        {alert.status === 'acknowledged' && <span aria-hidden="true">✓ </span>}
                        {alert.status.charAt(0).toUpperCase() + alert.status.slice(1)}
                      </span>
                    </td>

                    <td>
                      <div className="al-actions">
                        {alert.status === 'active' && (
                          <button
                            type="button"
                            className="al-ack-btn"
                            disabled={acknowledgingId === alert.id}
                            onClick={() => onAcknowledge(alert.id)}
                          >
                            ✓ {acknowledgingId === alert.id ? '...' : 'Acknowledge'}
                          </button>
                        )}
                        {alert.status === 'acknowledged' && (() => {
                          const conditionPersists =
                            alert.severity === 'critical' &&
                            patient?.latestVital?.clinicalStatus === 'abnormal';
                          return (
                            <button
                              type="button"
                              className="al-resolve-btn"
                              disabled={resolvingId === alert.id || conditionPersists}
                              title={
                                conditionPersists
                                  ? 'Cannot resolve while critical vital persists — await normal reading'
                                  : 'Resolve alert'
                              }
                              onClick={() => onResolve(alert.id)}
                            >
                              {resolvingId === alert.id ? '...' : 'Resolve'}
                            </button>
                          );
                        })()}
                        <button
                          type="button"
                          className="pb-view-btn"
                          onClick={() => onViewPatient(alert.patientId)}
                        >
                          <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                            <path d="M2 12s3.8-6.2 10-6.2S22 12 22 12s-3.8 6.2-10 6.2S2 12 2 12z" />
                            <circle cx="12" cy="12" r="2.6" />
                          </svg>
                          <span>View</span>
                        </button>
                      </div>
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
            ? `Showing 0 of 0 ${tab === 'active' ? 'active alerts' : 'historical alerts'}`
            : `Showing ${startIndex}–${endIndex} of ${totalCount} ${
                tab === 'active' ? 'active alerts' : 'historical alerts'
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
