import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { AlertsSummaryCards } from '../components/alerts/AlertsSummaryCards.jsx';
import { AlertsTable } from '../components/alerts/AlertsTable.jsx';
import { DashboardSidebar } from '../components/dashboard/DashboardSidebar.jsx';
import { DashboardTopbar } from '../components/dashboard/DashboardTopbar.jsx';
import { useAlarms } from '../hooks/useAlarms.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  fetchActivePatients,
  fetchAllAlerts,
} from '../services/wardService.js';

const ALERTS_PAGE_SIZE = 5;

export function AlertsPage() {
  const { user, logout } = useAuth();
  const { acknowledgeAlarm, resolveAlarm, setPreferencesModalOpen, unlockAudio } = useAlarms();
  const navigate = useNavigate();

  const [alerts, setAlerts] = useState([]);
  const [patients, setPatients] = useState([]);
  const [isLoading, setIsLoading] = useState(true);
  const [loadError, setLoadError] = useState('');
  const [actionError, setActionError] = useState('');
  const [acknowledgingId, setAcknowledgingId] = useState(null);
  const [resolvingId, setResolvingId] = useState(null);
  const [wsStatus, setWsStatus] = useState('connecting');

  const [activeTab, setActiveTab] = useState('active'); // 'active' | 'history'
  const [selectedWard, setSelectedWard] = useState('all');
  const [selectedSeverity, setSelectedSeverity] = useState('all');
  const [selectedStatus, setSelectedStatus] = useState('all');
  const [searchQuery, setSearchQuery] = useState('');
  const [sortBy, setSortBy] = useState('time_desc');
  const [page, setPage] = useState(1);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [navNotice, setNavNotice] = useState('');

  const loadAlertsData = useCallback(async () => {
    setIsLoading(true);
    setLoadError('');
    try {
      const [alertsRes, patientsRes] = await Promise.all([
        fetchAllAlerts(200),
        fetchActivePatients(200).catch(() => ({ patients: [] })),
      ]);
      setAlerts(alertsRes?.alerts || []);
      setPatients(patientsRes?.patients || []);
    } catch (err) {
      setLoadError(err.message || 'Unable to load alerts from the server.');
    } finally {
      setIsLoading(false);
    }
  }, []);

  useEffect(() => {
    loadAlertsData();
  }, [loadAlertsData]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      setNowMs(Date.now());
    }, 5000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    return connectWardRealtime({
      onStatusChange: (status) => setWsStatus(status),
      onEvent: (message) => {
        const { type, payload } = message || {};
        if (!type || !payload) return;

        if (type === 'critical_alarm' && payload.alert) {
          const incoming = payload.alert;
          setAlerts((prev) => [incoming, ...prev.filter((a) => a.id !== incoming.id)]);
        } else if (
          (type === 'alarm_acknowledged' || type === 'alarm_resolved') &&
          payload.alert
        ) {
          const updated = payload.alert;
          setAlerts((prev) => {
            const exists = prev.some((a) => a.id === updated.id);
            return exists
              ? prev.map((a) => (a.id === updated.id ? updated : a))
              : [updated, ...prev];
          });
        } else if (type === 'vitals_update' && payload.vital) {
          const v = payload.vital;
          setPatients((prev) =>
            prev.map((p) =>
              p.id === v.patientId
                ? {
                    ...p,
                    latestVital: {
                      id: v.id,
                      heartRate: v.heartRate,
                      spo2: v.spo2,
                      telemetryStatus: v.telemetryStatus,
                      clinicalStatus: v.clinicalStatus,
                      recordedAt: v.recordedAt,
                    },
                  }
                : p
            )
          );
        } else if (type === 'device_status' && payload.device) {
          const d = payload.device;
          setPatients((prev) =>
            prev.map((p) =>
              p.assignedDeviceId === d.id
                ? {
                    ...p,
                    assignedDevice: {
                      id: d.id,
                      deviceUid: d.deviceUid,
                      deviceName: d.deviceName,
                      deviceType: d.deviceType,
                      status: d.status,
                      lastSeenAt: d.lastSeenAt,
                    },
                  }
                : p
            )
          );
        }
      },
    });
  }, []);

  const patientsById = useMemo(() => {
    const map = new Map();
    for (const p of patients) {
      map.set(p.id, p);
    }
    return map;
  }, [patients]);

  const wards = useMemo(() => {
    const set = new Set();
    for (const a of alerts) {
      if (a.ward) set.add(a.ward);
    }
    for (const p of patients) {
      if (p.ward) set.add(p.ward);
    }
    return Array.from(set).sort((a, b) => a.localeCompare(b));
  }, [alerts, patients]);

  const activeAlertsPool = useMemo(
    () => alerts.filter((a) => a.status === 'active'),
    [alerts]
  );

  const historyAlertsPool = useMemo(
    () => alerts.filter((a) => a.status === 'acknowledged' || a.status === 'resolved'),
    [alerts]
  );

  const acknowledgedTodayCount = useMemo(() => {
    const todayStr = new Date(nowMs).toDateString();
    return alerts.filter(
      (a) => a.acknowledgedAt && new Date(a.acknowledgedAt).toDateString() === todayStr
    ).length;
  }, [alerts, nowMs]);

  const tabPool = activeTab === 'active' ? activeAlertsPool : historyAlertsPool;

  const summaryCounts = useMemo(() => {
    let critical = 0;
    let warning = 0;
    for (const a of tabPool) {
      if (a.severity === 'critical') critical += 1;
      else warning += 1;
    }
    return {
      total: tabPool.length,
      critical,
      warning,
      acknowledgedToday: acknowledgedTodayCount,
    };
  }, [tabPool, acknowledgedTodayCount]);

  const filteredAndSortedAlerts = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();

    const filtered = tabPool.filter((alert) => {
      if (selectedWard !== 'all' && alert.ward !== selectedWard) return false;
      if (selectedSeverity !== 'all' && alert.severity !== selectedSeverity) return false;
      if (selectedStatus !== 'all' && alert.status !== selectedStatus) return false;

      if (q) {
        const patientName = (alert.patientName || '').toLowerCase();
        const patientCode = (alert.patientCode || '').toLowerCase();
        const bed = (alert.bedNumber || '').toLowerCase();
        const bedPrefixed = alert.bedNumber ? `bed ${alert.bedNumber}`.toLowerCase() : '';
        const type = (alert.alertType || '').toLowerCase();
        const msg = (alert.message || '').toLowerCase();
        const matches =
          patientName.includes(q) ||
          patientCode.includes(q) ||
          bed.includes(q) ||
          bedPrefixed.includes(q) ||
          type.includes(q) ||
          msg.includes(q);
        if (!matches) return false;
      }
      return true;
    });

    return [...filtered].sort((a, b) => {
      if (sortBy === 'time_asc') {
        return Date.parse(a.triggeredAt) - Date.parse(b.triggeredAt);
      }
      if (sortBy === 'patient_asc') {
        return (a.patientName || '').localeCompare(b.patientName || '');
      }
      if (sortBy === 'patient_desc') {
        return (b.patientName || '').localeCompare(a.patientName || '');
      }
      return Date.parse(b.triggeredAt) - Date.parse(a.triggeredAt);
    });
  }, [tabPool, selectedWard, selectedSeverity, selectedStatus, searchQuery, sortBy]);

  const totalPages = Math.max(1, Math.ceil(filteredAndSortedAlerts.length / ALERTS_PAGE_SIZE));
  const safePage = Math.min(page, totalPages);
  const paginatedRows = useMemo(() => {
    const start = (safePage - 1) * ALERTS_PAGE_SIZE;
    return filteredAndSortedAlerts.slice(start, start + ALERTS_PAGE_SIZE);
  }, [filteredAndSortedAlerts, safePage]);

  function handleTabChange(nextTab) {
    setActiveTab(nextTab);
    setSelectedStatus('all');
    setPage(1);
  }

  function handleToggleSort(column) {
    setPage(1);
    if (column === 'time') {
      setSortBy((prev) => (prev === 'time_desc' ? 'time_asc' : 'time_desc'));
      return;
    }
    if (column === 'patient') {
      setSortBy((prev) => (prev === 'patient_asc' ? 'patient_desc' : 'patient_asc'));
    }
  }

  async function handleAcknowledge(alertId) {
    setActionError('');
    setAcknowledgingId(alertId);
    try {
      const updated = await acknowledgeAlarm(alertId);
      if (updated) {
        setAlerts((prev) => prev.map((a) => (a.id === updated.id ? updated : a)));
      }
    } catch (err) {
      setActionError(err.message || 'Unable to acknowledge alert.');
    } finally {
      setAcknowledgingId(null);
    }
  }

  async function handleResolve(alertId) {
    setActionError('');
    setResolvingId(alertId);
    try {
      const updated = await resolveAlarm(alertId);
      if (updated) {
        setAlerts((prev) => prev.map((a) => (a.id === updated.id ? updated : a)));
      }
    } catch (err) {
      setActionError(err.message || 'Unable to resolve alert.');
    } finally {
      setResolvingId(null);
    }
  }

  async function handleLogout() {
    if (!(await logout())) return;
    navigate('/login', { replace: true });
  }

  return (
    <div className="dash-layout">
      <DashboardSidebar
        activeNav="alerts"
        activeAlertCount={activeAlertsPool.length}
        isOpenMobile={mobileMenuOpen}
        onCloseMobile={() => setMobileMenuOpen(false)}
      />

      <div className="dash-workspace pb-workspace">
        <DashboardTopbar
          user={user}
          activeAlertCount={activeAlertsPool.length}
          onAlertBellClick={() => handleTabChange('active')}
          onLogout={handleLogout}
          onOpenMobileSidebar={() => setMobileMenuOpen(true)}
        />

        <main className="dash-main pb-main">
          <div className="dash-page-header">
            <div className="dash-page-header__title-row">
              <span className="dash-page-header__bar" aria-hidden="true" />
              <h1 className="dash-page-header__title">Alerts</h1>
            </div>
            <p className="dash-page-header__subtitle">
              Real-time alerts and alert history for all patients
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

          {loadError && (
            <div className="dash-error-banner" role="alert">
              <span>{loadError}</span>
              <button type="button" className="dash-error-banner__retry" onClick={loadAlertsData}>
                Retry
              </button>
            </div>
          )}

          {actionError && (
            <div className="dash-inline-error" role="alert">
              <span>{actionError}</span>
              <button
                type="button"
                className="dash-notice__close"
                onClick={() => setActionError('')}
                aria-label="Dismiss error"
              >
                &times;
              </button>
            </div>
          )}

          <AlertsSummaryCards
            totalCount={summaryCounts.total}
            criticalCount={summaryCounts.critical}
            warningCount={summaryCounts.warning}
            acknowledgedTodayCount={summaryCounts.acknowledgedToday}
          />

          <div className="al-controls">
            <div className="pb-view-tabs" role="tablist" aria-label="Alert views">
              <button
                type="button"
                role="tab"
                aria-selected={activeTab === 'active'}
                className={
                  activeTab === 'active'
                    ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                    : 'pb-view-tabs__btn'
                }
                onClick={() => handleTabChange('active')}
              >
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
                  <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
                </svg>
                <span>Active Alerts ({activeAlertsPool.length})</span>
              </button>

              <button
                type="button"
                role="tab"
                aria-selected={activeTab === 'history'}
                className={
                  activeTab === 'history'
                    ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                    : 'pb-view-tabs__btn'
                }
                onClick={() => handleTabChange('history')}
              >
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <path d="M3 12a9 9 0 1 0 3-6.7L3 8" strokeLinecap="round" strokeLinejoin="round" />
                  <polyline points="3 3 3 8 8 8" strokeLinecap="round" strokeLinejoin="round" />
                  <polyline points="12 7 12 12 15.5 14" strokeLinecap="round" strokeLinejoin="round" />
                </svg>
                <span>Alert History</span>
              </button>
            </div>

            <div className="pb-filters">
              <select
                className="pb-ward-select al-select"
                aria-label="Filter by ward"
                value={selectedWard}
                onChange={(e) => {
                  setSelectedWard(e.target.value);
                  setPage(1);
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
                className="pb-ward-select al-select"
                aria-label="Filter by severity"
                value={selectedSeverity}
                onChange={(e) => {
                  setSelectedSeverity(e.target.value);
                  setPage(1);
                }}
              >
                <option value="all">All Severity</option>
                <option value="critical">Critical</option>
                <option value="warning">Warning</option>
              </select>

              <select
                className="pb-ward-select al-select"
                aria-label="Filter by status"
                value={selectedStatus}
                onChange={(e) => {
                  setSelectedStatus(e.target.value);
                  setPage(1);
                }}
              >
                <option value="all">All Status</option>
                {activeTab === 'active' ? (
                  <option value="active">Active</option>
                ) : (
                  <>
                    <option value="acknowledged">Acknowledged</option>
                    <option value="resolved">Resolved</option>
                  </>
                )}
              </select>

              <div className="pb-search">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" className="pb-search__icon" aria-hidden="true">
                  <circle cx="11" cy="11" r="7" />
                  <line x1="16.5" y1="16.5" x2="21" y2="21" strokeLinecap="round" />
                </svg>
                <input
                  type="search"
                  className="pb-search__input al-search-input"
                  placeholder="Search by patient / bed / alert..."
                  aria-label="Search alerts by patient, bed, or alert details"
                  value={searchQuery}
                  onChange={(e) => {
                    setSearchQuery(e.target.value);
                    setPage(1);
                  }}
                />
              </div>
              <button
                type="button"
                className="al-pref-trigger"
                onClick={() => {
                  unlockAudio();
                  setPreferencesModalOpen(true);
                }}
              >
                Alarm Settings &amp; Test
              </button>
            </div>
          </div>

          {isLoading ? (
            <div className="dash-empty-card" role="status">
              Loading alerts and clinical status...
            </div>
          ) : (
            <AlertsTable
              tab={activeTab}
              rows={paginatedRows}
              totalCount={filteredAndSortedAlerts.length}
              page={safePage}
              pageSize={ALERTS_PAGE_SIZE}
              wsStatus={wsStatus}
              patientsById={patientsById}
              acknowledgingId={acknowledgingId}
              resolvingId={resolvingId}
              sortBy={sortBy}
              onToggleSort={handleToggleSort}
              onPageChange={setPage}
              onAcknowledge={handleAcknowledge}
              onResolve={handleResolve}
              onViewPatient={(pid) => navigate(`/patients/${pid}`)}
              nowMs={nowMs}
            />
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
