import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import { DashboardSidebar } from '../components/dashboard/DashboardSidebar.jsx';
import { DashboardTopbar } from '../components/dashboard/DashboardTopbar.jsx';
import { HistoryAlertTimeline } from '../components/history/HistoryAlertTimeline.jsx';
import { HistorySummaryCard } from '../components/history/HistorySummaryCard.jsx';
import { HistoryVitalsTable, interpretVitalHistoryRow } from '../components/history/HistoryVitalsTable.jsx';
import { PatientVitalTrendsCard } from '../components/patient-detail/PatientVitalTrendsCard.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { fetchClinicalThresholds } from '../services/authService.js';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  fetchActiveAlerts,
  fetchAllPatients,
  fetchPatientAlerts,
  fetchPatientDetails,
  fetchPatientVitals,
} from '../services/wardService.js';
import { derivePatientDisplayStatus, formatRelativeTime } from '../utils/wardStatus.js';

const RANGE_PRESETS = {
  '1h': 1,
  '6h': 6,
  '24h': 24,
  '7d': 24 * 7,
};

const HISTORY_PAGE_SIZE = 5;

function toLocalDateTimeInputValue(date) {
  const pad = (n) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(
    date.getHours()
  )}:${pad(date.getMinutes())}`;
}

export function PatientHistoryPage() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const [searchParams, setSearchParams] = useSearchParams();

  const [patients, setPatients] = useState([]);
  const [selectedWard, setSelectedWard] = useState('all');
  const [patientSearch, setPatientSearch] = useState('');
  const [selectedPatientId, setSelectedPatientId] = useState(() => {
    const raw = searchParams.get('patientId');
    const parsed = Number.parseInt(raw || '', 10);
    return Number.isInteger(parsed) && parsed > 0 ? parsed : null;
  });

  const [activeTab, setActiveTab] = useState('vitals'); // 'vitals' | 'alerts'
  const [datePreset, setDatePreset] = useState('24h'); // '1h' | '6h' | '24h' | '7d' | 'custom'
  const [customFrom, setCustomFrom] = useState(() =>
    toLocalDateTimeInputValue(new Date(Date.now() - 24 * 3600_000))
  );
  const [customTo, setCustomTo] = useState(() => toLocalDateTimeInputValue(new Date()));

  const [selectedPatient, setSelectedPatient] = useState(null);
  const [vitals, setVitals] = useState([]);
  const [patientAlerts, setPatientAlerts] = useState([]);
  const [activeAlertCount, setActiveAlertCount] = useState(0);
  const [clinicalThresholds, setClinicalThresholds] = useState(null);
  const [staleAfterSeconds, setStaleAfterSeconds] = useState(30);

  const [isLoadingPatients, setIsLoadingPatients] = useState(true);
  const [isLoadingHistory, setIsLoadingHistory] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [sortBy, setSortBy] = useState('date_desc');
  const [page, setPage] = useState(1);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [navNotice, setNavNotice] = useState('');

  // Load initial patient roster, backend thresholds, and active alert badge count
  useEffect(() => {
    let active = true;
    setIsLoadingPatients(true);
    setErrorMessage('');

    Promise.all([
      fetchClinicalThresholds().catch(() => null),
      fetchAllPatients(200),
      fetchActiveAlerts(50).catch(() => ({ alerts: [] })),
    ])
      .then(([thresholdsRes, patientsRes, activeAlertsRes]) => {
        if (!active) return;
        const thresholds = thresholdsRes?.clinicalThresholds || null;
        if (thresholds) {
          setClinicalThresholds(thresholds);
          if (thresholds.telemetry?.staleAfterSeconds > 0) {
            setStaleAfterSeconds(thresholds.telemetry.staleAfterSeconds);
          }
        }
        const loadedPatients = patientsRes?.patients || [];
        setPatients(loadedPatients);
        setActiveAlertCount((activeAlertsRes?.alerts || []).length);

        setSelectedPatientId((prev) => {
          if (prev && loadedPatients.some((p) => p.id === prev)) return prev;
          return loadedPatients.length > 0 ? loadedPatients[0].id : null;
        });
      })
      .catch((err) => {
        if (!active) return;
        setErrorMessage(err.message || 'Unable to load patients from the server.');
      })
      .finally(() => {
        if (active) setIsLoadingPatients(false);
      });

    return () => {
      active = false;
    };
  }, []);

  const wards = useMemo(() => {
    return Array.from(new Set(patients.map((p) => p.ward).filter(Boolean))).sort((a, b) =>
      a.localeCompare(b)
    );
  }, [patients]);

  const filteredPatients = useMemo(() => {
    const q = patientSearch.trim().toLowerCase();
    return patients.filter((p) => {
      if (selectedWard !== 'all' && p.ward !== selectedWard) return false;
      if (q) {
        const name = (p.fullName || '').toLowerCase();
        const code = (p.patientCode || '').toLowerCase();
        const bed = (p.bedNumber || '').toLowerCase();
        const bedPrefixed = p.bedNumber ? `bed ${p.bedNumber}`.toLowerCase() : '';
        if (
          !name.includes(q) &&
          !code.includes(q) &&
          !bed.includes(q) &&
          !bedPrefixed.includes(q)
        ) {
          return false;
        }
      }
      return true;
    });
  }, [patients, selectedWard, patientSearch]);

  const resolveRangeIso = useCallback((presetKey) => {
    if (presetKey === 'custom') {
      const fromMs = Date.parse(customFrom);
      const toMs = Date.parse(customTo);
      return {
        from: !Number.isNaN(fromMs) ? new Date(fromMs).toISOString() : null,
        to: !Number.isNaN(toMs) ? new Date(toMs).toISOString() : null,
      };
    }
    const hours = RANGE_PRESETS[presetKey] || 24;
    const now = new Date();
    return {
      from: new Date(now.getTime() - hours * 3600_000).toISOString(),
      to: now.toISOString(),
    };
  }, [customFrom, customTo]);

  const loadPatientHistory = useCallback(
    async (pid, presetKey = datePreset) => {
      if (!pid) {
        setSelectedPatient(null);
        setVitals([]);
        setPatientAlerts([]);
        return;
      }

      const { from, to } = resolveRangeIso(presetKey);
      if (from && to && from > to) {
        setErrorMessage('The start date/time must be earlier than the end date/time.');
        return;
      }

      setIsLoadingHistory(true);
      setErrorMessage('');
      setPage(1);

      try {
        const [patRes, vitalsRes, alertsRes] = await Promise.all([
          fetchPatientDetails(pid),
          fetchPatientVitals(pid, 500, { from, to }),
          fetchPatientAlerts(pid, 100, { from, to }),
        ]);
        setSelectedPatient(patRes.patient);
        setVitals(vitalsRes.vitals || []);
        setPatientAlerts(alertsRes.alerts || []);
      } catch (err) {
        setErrorMessage(err.message || 'Unable to load historical records for this patient.');
      } finally {
        setIsLoadingHistory(false);
      }
    },
    [datePreset, resolveRangeIso]
  );

  useEffect(() => {
    if (selectedPatientId) {
      loadPatientHistory(selectedPatientId, datePreset);
    }
  }, [selectedPatientId, datePreset, loadPatientHistory]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      setNowMs(Date.now());
    }, 5000);
    return () => window.clearInterval(timer);
  }, []);

  // Real-time WebSocket updates for the selected patient
  useEffect(() => {
    return connectWardRealtime({
      onEvent: (msg) => {
        const { type, payload } = msg || {};
        if (!type || !payload) return;

        if (type === 'vitals_update' && payload.vital) {
          const v = payload.vital;
          if (v.patientId === selectedPatientId) {
            setSelectedPatient((prev) =>
              prev
                ? {
                    ...prev,
                    latestVital: {
                      id: v.id,
                      heartRate: v.heartRate,
                      spo2: v.spo2,
                      telemetryStatus: v.telemetryStatus,
                      clinicalStatus: v.clinicalStatus,
                      recordedAt: v.recordedAt,
                    },
                  }
                : prev
            );
            setVitals((prev) => [v, ...prev.filter((item) => item.id !== v.id)].slice(0, 500));
          }
        } else if (type === 'critical_alarm' && payload.alert) {
          setActiveAlertCount((c) => c + 1);
          if (payload.alert.patientId === selectedPatientId) {
            setPatientAlerts((prev) => [
              payload.alert,
              ...prev.filter((a) => a.id !== payload.alert.id),
            ]);
          }
        } else if (
          (type === 'alarm_acknowledged' || type === 'alarm_resolved') &&
          payload.alert
        ) {
          setActiveAlertCount((c) => Math.max(0, c - 1));
          if (payload.alert.patientId === selectedPatientId) {
            setPatientAlerts((prev) =>
              prev.map((a) => (a.id === payload.alert.id ? payload.alert : a))
            );
          }
        } else if (type === 'device_status' && payload.device) {
          setSelectedPatient((prev) => {
            if (!prev || prev.assignedDeviceId !== payload.device.id) return prev;
            return {
              ...prev,
              assignedDevice: {
                id: payload.device.id,
                deviceUid: payload.device.deviceUid,
                deviceName: payload.device.deviceName,
                deviceType: payload.device.deviceType,
                status: payload.device.status,
                lastSeenAt: payload.device.lastSeenAt,
              },
            };
          });
        }
      },
    });
  }, [selectedPatientId]);

  const sortedVitals = useMemo(() => {
    return [...vitals].sort((a, b) => {
      if (sortBy === 'date_asc') {
        return Date.parse(a.recordedAt) - Date.parse(b.recordedAt);
      }
      if (sortBy === 'hr_desc') {
        return (b.heartRate ?? -1) - (a.heartRate ?? -1);
      }
      if (sortBy === 'hr_asc') {
        return (a.heartRate ?? 9999) - (b.heartRate ?? 9999);
      }
      if (sortBy === 'spo2_desc') {
        return (b.spo2 ?? -1) - (a.spo2 ?? -1);
      }
      if (sortBy === 'spo2_asc') {
        return (a.spo2 ?? 9999) - (b.spo2 ?? 9999);
      }
      return Date.parse(b.recordedAt) - Date.parse(a.recordedAt);
    });
  }, [vitals, sortBy]);

  const totalPages = Math.max(1, Math.ceil(sortedVitals.length / HISTORY_PAGE_SIZE));
  const safePage = Math.min(page, totalPages);
  const paginatedVitals = useMemo(() => {
    const start = (safePage - 1) * HISTORY_PAGE_SIZE;
    return sortedVitals.slice(start, start + HISTORY_PAGE_SIZE);
  }, [sortedVitals, safePage]);

  function handleSelectPatient(nextId) {
    const num = Number.parseInt(nextId, 10);
    if (!Number.isInteger(num) || num <= 0) return;
    setSelectedPatientId(num);
    setSearchParams({ patientId: String(num) }, { replace: true });
  }

  function handleToggleSort(column) {
    setPage(1);
    if (column === 'date') {
      setSortBy((prev) => (prev === 'date_desc' ? 'date_asc' : 'date_desc'));
      return;
    }
    if (column === 'hr') {
      setSortBy((prev) => (prev === 'hr_desc' ? 'hr_asc' : 'hr_desc'));
      return;
    }
    if (column === 'spo2') {
      setSortBy((prev) => (prev === 'spo2_desc' ? 'spo2_asc' : 'spo2_desc'));
    }
  }

  function handleExportCsv() {
    if (!selectedPatient || sortedVitals.length === 0) return;
    const header = ['Date & Time', 'HR (bpm)', 'SpO2 (%)', 'Status', 'Remarks'];
    const lines = [
      header.join(','),
      ...sortedVitals.map((v) => {
        const { statusLabel, remark } = interpretVitalHistoryRow(v, clinicalThresholds);
        const cols = [
          `"${new Date(v.recordedAt).toISOString()}"`,
          v.heartRate != null ? Math.round(v.heartRate) : '',
          v.spo2 != null ? Math.round(v.spo2) : '',
          `"${statusLabel}"`,
          `"${remark.replace(/"/g, '""')}"`,
        ];
        return cols.join(',');
      }),
    ];

    const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `sentinel-ward-history-${selectedPatient.patientCode}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }

  async function handleLogout() {
    if (!(await logout())) return;
    navigate('/login', { replace: true });
  }

  const activePatientAlerts = useMemo(
    () => patientAlerts.filter((a) => a.status === 'active'),
    [patientAlerts]
  );

  const displayStatus = useMemo(() => {
    if (!selectedPatient) return 'no_signal';
    return derivePatientDisplayStatus(
      selectedPatient,
      activePatientAlerts,
      staleAfterSeconds,
      nowMs
    );
  }, [selectedPatient, activePatientAlerts, staleAfterSeconds, nowMs]);

  return (
    <div className="dash-layout">
      <DashboardSidebar
        activeNav="patient-history"
        activeAlertCount={activeAlertCount}
        isOpenMobile={mobileMenuOpen}
        onCloseMobile={() => setMobileMenuOpen(false)}
      />

      <div className="dash-workspace pb-workspace">
        <DashboardTopbar
          user={user}
          activeAlertCount={activeAlertCount}
          onAlertBellClick={() => navigate('/alerts')}
          onLogout={handleLogout}
          onOpenMobileSidebar={() => setMobileMenuOpen(true)}
        />

        <main className="dash-main pb-main">
          <div className="dash-page-header">
            <div className="dash-page-header__title-row">
              <span className="dash-page-header__bar" aria-hidden="true" />
              <h1 className="dash-page-header__title">Patient History</h1>
            </div>
            <p className="dash-page-header__subtitle">
              View historical vitals, trends and past alerts for any patient
            </p>
          </div>

          {navNotice && (
            <div className="dash-notice" role="status">
              <span>{navNotice}</span>
              <button
                type="button"
                className="dash-notice__close"
                onClick={() => setNavNotice('')}
                aria-label="Dismiss notice"
              >
                &times;
              </button>
            </div>
          )}

          {errorMessage && (
            <div className="dash-error-banner" role="alert">
              <span>{errorMessage}</span>
              <button
                type="button"
                className="dash-error-banner__retry"
                onClick={() => loadPatientHistory(selectedPatientId, datePreset)}
              >
                Retry
              </button>
            </div>
          )}

          {/* Filter & Control Row */}
          <div className="hs-controls">
            <div className="pb-view-tabs" role="tablist" aria-label="History view mode">
              <button
                type="button"
                role="tab"
                aria-selected={activeTab === 'vitals'}
                className={
                  activeTab === 'vitals'
                    ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                    : 'pb-view-tabs__btn'
                }
                onClick={() => setActiveTab('vitals')}
              >
                <span>Vitals History</span>
              </button>
              <button
                type="button"
                role="tab"
                aria-selected={activeTab === 'alerts'}
                className={
                  activeTab === 'alerts'
                    ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                    : 'pb-view-tabs__btn'
                }
                onClick={() => setActiveTab('alerts')}
              >
                <span>Alert History ({patientAlerts.length})</span>
              </button>
            </div>

            <div className="hs-filter-group">
              <select
                className="pb-ward-select"
                aria-label="Filter patients by ward"
                value={selectedWard}
                onChange={(e) => {
                  const nextWard = e.target.value;
                  setSelectedWard(nextWard);
                  const candidates = patients.filter(
                    (p) => nextWard === 'all' || p.ward === nextWard
                  );
                  if (candidates.length > 0 && !candidates.some((p) => p.id === selectedPatientId)) {
                    handleSelectPatient(String(candidates[0].id));
                  }
                }}
              >
                <option value="all">All Wards</option>
                {wards.map((ward) => (
                  <option key={ward} value={ward}>
                    {ward}
                  </option>
                ))}
              </select>

              <select
                className="pb-ward-select hs-patient-select"
                aria-label="Select patient"
                value={selectedPatientId || ''}
                onChange={(e) => handleSelectPatient(e.target.value)}
                disabled={filteredPatients.length === 0}
              >
                {filteredPatients.length === 0 ? (
                  <option value="">No matching patients</option>
                ) : (
                  filteredPatients.map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.fullName} ({p.patientCode})
                    </option>
                  ))
                )}
              </select>

              <select
                className="pb-ward-select"
                aria-label="Select date range"
                value={datePreset}
                onChange={(e) => setDatePreset(e.target.value)}
              >
                <option value="1h">Last 1 Hour</option>
                <option value="6h">Last 6 Hours</option>
                <option value="24h">Last 24 Hours</option>
                <option value="7d">Last 7 Days</option>
                <option value="custom">Custom Range</option>
              </select>

              <div className="pb-search">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" className="pb-search__icon" aria-hidden="true">
                  <circle cx="11" cy="11" r="7" />
                  <line x1="16.5" y1="16.5" x2="21" y2="21" strokeLinecap="round" />
                </svg>
                <input
                  type="search"
                  className="pb-search__input hs-search-input"
                  placeholder="Filter patient / ID / bed..."
                  aria-label="Search patient by name, ID, or bed"
                  value={patientSearch}
                  onChange={(e) => setPatientSearch(e.target.value)}
                />
              </div>

              <button
                type="button"
                className="hs-view-history-btn"
                onClick={() => loadPatientHistory(selectedPatientId, datePreset)}
                disabled={!selectedPatientId || isLoadingHistory}
              >
                {isLoadingHistory ? 'Loading...' : 'View History'}
              </button>
            </div>
          </div>

          {datePreset === 'custom' && (
            <div className="hs-custom-range">
              <label className="hs-custom-range__field">
                <span>From</span>
                <input
                  type="datetime-local"
                  value={customFrom}
                  onChange={(e) => setCustomFrom(e.target.value)}
                />
              </label>
              <label className="hs-custom-range__field">
                <span>To</span>
                <input
                  type="datetime-local"
                  value={customTo}
                  onChange={(e) => setCustomTo(e.target.value)}
                />
              </label>
              <button
                type="button"
                className="hs-view-history-btn"
                onClick={() => loadPatientHistory(selectedPatientId, 'custom')}
                disabled={!selectedPatientId || isLoadingHistory}
              >
                Apply Range
              </button>
            </div>
          )}

          {isLoadingPatients ? (
            <div className="dash-empty-card" role="status">
              Loading patients from SQLite...
            </div>
          ) : patients.length === 0 ? (
            <div className="dash-empty-card">
              <strong>No patients found</strong>
              <p>No patient records are currently stored in SQLite.</p>
            </div>
          ) : (
            selectedPatient && (
              <>
                {/* Patient Identity Banner */}
                <section className="pd-identity-banner hs-banner" aria-label="Selected patient summary">
                  <div className="pd-identity-banner__left">
                    <div className="pd-identity-banner__avatar" aria-hidden="true">
                      <svg viewBox="0 0 24 24" width="38" height="38" fill="currentColor">
                        <circle cx="12" cy="8.2" r="4" />
                        <path d="M4.2 20.5c1.5-3.9 4.4-5.7 7.8-5.7s6.3 1.8 7.8 5.7" />
                      </svg>
                    </div>
                    <div>
                      <h2 className="pd-identity-banner__name">{selectedPatient.fullName}</h2>
                      <div className="pd-identity-banner__id">
                        Patient ID : {selectedPatient.patientCode}
                      </div>
                      <div className="pd-identity-banner__location">
                        {selectedPatient.bedNumber
                          ? `Bed : ${selectedPatient.bedNumber}`
                          : 'Bed : Unassigned'}{' '}
                        &nbsp;|&nbsp; {selectedPatient.ward || '—'}
                      </div>
                    </div>
                  </div>

                  <div className="pd-identity-banner__meta">
                    <div className="pd-identity-banner__meta-row">
                      <span className="pd-identity-banner__meta-label">Age :</span>
                      <span>{selectedPatient.age ?? '—'}</span>
                    </div>
                    <div className="pd-identity-banner__meta-row">
                      <span className="pd-identity-banner__meta-label">Sex :</span>
                      <span>{selectedPatient.sex ?? '—'}</span>
                    </div>
                    <div className="pd-identity-banner__meta-row">
                      <span className="pd-identity-banner__meta-label">Condition :</span>
                      <span>{selectedPatient.condition ?? '—'}</span>
                    </div>
                  </div>

                  <div className="pd-identity-banner__right">
                    <div className="hs-banner-actions">
                      <span className={`pd-banner-pill pd-banner-pill--${displayStatus}`}>
                        {displayStatus === 'no_signal'
                          ? 'No Recent Signal'
                          : displayStatus.charAt(0).toUpperCase() + displayStatus.slice(1)}
                      </span>
                      <button
                        type="button"
                        className="hs-view-patient-btn"
                        onClick={() => navigate(`/patients/${selectedPatient.id}`)}
                      >
                        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                          <path d="M2 12s3.8-6.2 10-6.2S22 12 22 12s-3.8 6.2-10 6.2S2 12 2 12z" />
                          <circle cx="12" cy="12" r="2.8" />
                        </svg>
                        <span>View Patient</span>
                      </button>
                    </div>
                    <div className="pd-identity-banner__signal">
                      <span>
                        Last Signal :{' '}
                        {formatRelativeTime(
                          selectedPatient.latestVital?.recordedAt ||
                            selectedPatient.assignedDevice?.lastSeenAt,
                          nowMs
                        )}
                      </span>
                    </div>
                  </div>
                </section>

                {/* Vitals Trend + Summary Cards */}
                <div className="hs-top-grid">
                  <PatientVitalTrendsCard
                    vitals={vitals}
                    timeRange={datePreset === '1h' || datePreset === '6h' || datePreset === '24h' ? datePreset : 'custom'}
                    onChangeTimeRange={(range) => setDatePreset(range)}
                    isLoading={isLoadingHistory}
                    title="Vitals Trend"
                    emptyMessage="No historical vitals available for this period."
                  />

                  <HistorySummaryCard vitals={vitals} />
                </div>

                {activeTab === 'vitals' ? (
                  <div className="hs-bottom-grid">
                    <HistoryVitalsTable
                      rows={paginatedVitals}
                      totalCount={sortedVitals.length}
                      page={safePage}
                      pageSize={HISTORY_PAGE_SIZE}
                      sortBy={sortBy}
                      clinicalThresholds={clinicalThresholds}
                      onToggleSort={handleToggleSort}
                      onPageChange={setPage}
                      onExportCsv={handleExportCsv}
                    />
                    <HistoryAlertTimeline
                      alerts={patientAlerts}
                      onViewAllAlerts={() => navigate('/alerts')}
                    />
                  </div>
                ) : (
                  <div className="hs-bottom-grid">
                    <HistoryAlertTimeline
                      alerts={patientAlerts}
                      onViewAllAlerts={() => navigate('/alerts')}
                    />
                    <HistoryVitalsTable
                      rows={paginatedVitals}
                      totalCount={sortedVitals.length}
                      page={safePage}
                      pageSize={HISTORY_PAGE_SIZE}
                      sortBy={sortBy}
                      clinicalThresholds={clinicalThresholds}
                      onToggleSort={handleToggleSort}
                      onPageChange={setPage}
                      onExportCsv={handleExportCsv}
                    />
                  </div>
                )}
              </>
            )
          )}
        </main>

        <svg
          className="pb-bottom-wave"
          viewBox="0 0 1200 44"
          preserveAspectRatio="none"
          aria-hidden="true"
        >
          <path d="M0,44 C260,12 580,2 1200,32 L1200,44 Z" fill="#f2b334" />
          <path d="M0,44 C320,26 680,14 1200,40 L1200,44 Z" fill="#0d243a" />
        </svg>
      </div>
    </div>
  );
}
