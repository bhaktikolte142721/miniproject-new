import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  formatActivityActionLabel,
  formatActivityDetails,
  formatNurseDisplayName,
  getActivityPresentation,
  matchesActivityTab,
} from '../components/activity/activityFormatters.js';
import { ActivityLogTable } from '../components/activity/ActivityLogTable.jsx';
import { ActivitySummaryCards } from '../components/activity/ActivitySummaryCards.jsx';
import { DashboardSidebar } from '../components/dashboard/DashboardSidebar.jsx';
import { DashboardTopbar } from '../components/dashboard/DashboardTopbar.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  fetchActiveAlerts,
  fetchAllPatients,
  fetchNurseActivity,
} from '../services/wardService.js';

const ACTIVITY_PAGE_SIZE = 8;

const KNOWN_ACTION_OPTIONS = [
  'alert_acknowledged',
  'alert_resolved',
  'telemetry_alert_triggered',
  'patient_updated',
  'patient_created',
  'patient_status_changed',
  'login',
  'logout',
  'login_failed',
  'login_rate_limited',
  'device_registered',
  'device_updated',
  'user_created',
  'user_activated',
  'user_deactivated',
];

const ACTIVITY_TABS = [
  { id: 'all', label: 'All Activities' },
  { id: 'nurse', label: 'Nurse Actions' },
  { id: 'patient', label: 'Patient Updates' },
  { id: 'alert', label: 'Alert Actions' },
  { id: 'system', label: 'System Events' },
];

function ActivityTabIcon({ id }) {
  switch (id) {
    case 'all':
      return (
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
          <line x1="8" y1="6" x2="20" y2="6" strokeLinecap="round" />
          <line x1="8" y1="12" x2="20" y2="12" strokeLinecap="round" />
          <line x1="8" y1="18" x2="20" y2="18" strokeLinecap="round" />
          <circle cx="4.5" cy="6" r="1" fill="currentColor" stroke="none" />
          <circle cx="4.5" cy="12" r="1" fill="currentColor" stroke="none" />
          <circle cx="4.5" cy="18" r="1" fill="currentColor" stroke="none" />
        </svg>
      );
    case 'nurse':
      return (
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <circle cx="12" cy="8" r="3.5" />
          <path d="M5 20c0-3.5 3.1-5.5 7-5.5s7 2 7 5.5" strokeLinecap="round" />
        </svg>
      );
    case 'patient':
      return (
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path d="M12 20h9" strokeLinecap="round" />
          <path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z" strokeLinejoin="round" />
        </svg>
      );
    case 'alert':
      return (
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
          <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
        </svg>
      );
    default:
      return (
        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <circle cx="12" cy="12" r="3" />
          <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-4 0v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06A1.65 1.65 0 0 0 4.68 15a1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1 0-4h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06A1.65 1.65 0 0 0 9 4.68a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06A1.65 1.65 0 0 0 19.4 9c.2.64.78 1.08 1.45 1.1H21a2 2 0 0 1 0 4h-.09c-.67.02-1.25.46-1.51 1z" />
        </svg>
      );
  }
}

function toLocalDateTimeInputValue(date) {
  const pad = (n) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(
    date.getHours()
  )}:${pad(date.getMinutes())}`;
}

function escapeCsvCell(value) {
  const str = value == null ? '' : String(value);
  if (/[",\n\r]/.test(str)) {
    return `"${str.replace(/"/g, '""')}"`;
  }
  return str;
}

export function NurseActivityPage() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  const [activities, setActivities] = useState([]);
  const [patients, setPatients] = useState([]);
  const [activeAlertCount, setActiveAlertCount] = useState(0);

  const [activeTab, setActiveTab] = useState('all'); // 'all' | 'nurse' | 'patient' | 'alert' | 'system'
  const [selectedUserFilter, setSelectedUserFilter] = useState('all');
  const [selectedPatientFilter, setSelectedPatientFilter] = useState('all');
  const [selectedActionFilter, setSelectedActionFilter] = useState('all');
  const [selectedWardFilter, setSelectedWardFilter] = useState('all');
  const [datePreset, setDatePreset] = useState('7d'); // 'today' | '24h' | '7d' | '30d' | 'all' | 'custom'
  const [customFrom, setCustomFrom] = useState(() =>
    toLocalDateTimeInputValue(new Date(Date.now() - 24 * 3600_000))
  );
  const [customTo, setCustomTo] = useState(() => toLocalDateTimeInputValue(new Date()));
  const [searchQuery, setSearchQuery] = useState('');
  const [sortDir, setSortDir] = useState('desc');
  const [page, setPage] = useState(1);

  const [isLoading, setIsLoading] = useState(true);
  const [loadError, setLoadError] = useState('');
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

  const resolveDateRange = useCallback(
    (preset) => {
      if (preset === 'all') {
        return { from: null, to: null };
      }
      if (preset === 'custom') {
        const fromMs = Date.parse(customFrom);
        const toMs = Date.parse(customTo);
        return {
          from: !Number.isNaN(fromMs) ? new Date(fromMs).toISOString() : null,
          to: !Number.isNaN(toMs) ? new Date(toMs).toISOString() : null,
        };
      }
      const now = new Date();
      if (preset === 'today') {
        const startOfDay = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 0, 0, 0, 0);
        return { from: startOfDay.toISOString(), to: now.toISOString() };
      }
      const hoursByPreset = { '24h': 24, '7d': 24 * 7, '30d': 24 * 30 };
      const hours = hoursByPreset[preset] || 24 * 7;
      return {
        from: new Date(now.getTime() - hours * 3600_000).toISOString(),
        to: now.toISOString(),
      };
    },
    [customFrom, customTo]
  );

  const loadActivityData = useCallback(
    async (preset = datePreset, { showLoader = true } = {}) => {
      const { from, to } = resolveDateRange(preset);
      if (from && to && from > to) {
        setLoadError('The start date/time must be earlier than the end date/time.');
        return;
      }

      if (showLoader) setIsLoading(true);
      setLoadError('');
      try {
        const [activityRes, patientsRes, alertsRes] = await Promise.all([
          fetchNurseActivity({ from, to, limit: 500 }),
          fetchAllPatients(200).catch(() => ({ patients: [] })),
          fetchActiveAlerts(50).catch(() => ({ alerts: [] })),
        ]);
        setActivities(activityRes?.activity || []);
        setPatients(patientsRes?.patients || []);
        setActiveAlertCount((alertsRes?.alerts || []).length);
      } catch (err) {
        setLoadError(err.message || 'Unable to load nurse activity audit log.');
      } finally {
        if (showLoader) setIsLoading(false);
      }
    },
    [datePreset, resolveDateRange]
  );

  useEffect(() => {
    if (datePreset !== 'custom') {
      loadActivityData(datePreset, { showLoader: true });
    }
  }, [datePreset, loadActivityData]);

  useEffect(() => {
    return connectWardRealtime({
      onEvent: (message) => {
        const type = message?.type;
        if (
          type === 'critical_alarm' ||
          type === 'alarm_acknowledged' ||
          type === 'alarm_resolved' ||
          type === 'device_status'
        ) {
          loadActivityData(datePreset, { showLoader: false });
        }
      },
    });
  }, [datePreset, loadActivityData]);

  const patientsById = useMemo(() => {
    const map = new Map();
    for (const p of patients) {
      map.set(p.id, p);
    }
    return map;
  }, [patients]);

  const nurseOptions = useMemo(() => {
    const map = new Map();
    if (user?.id) {
      map.set(String(user.id), user.fullName || user.username || `Staff #${user.id}`);
    }
    let hasSystem = false;
    for (const item of activities) {
      if (item.userId != null) {
        map.set(String(item.userId), formatNurseDisplayName(item));
      } else {
        hasSystem = true;
      }
    }
    const list = Array.from(map.entries())
      .map(([value, label]) => ({ value, label }))
      .sort((a, b) => a.label.localeCompare(b.label));
    if (hasSystem) {
      list.push({ value: 'system', label: 'System (Automated)' });
    }
    return list;
  }, [activities, user]);

  const wardOptions = useMemo(() => {
    const set = new Set();
    for (const p of patients) {
      if (p.ward) set.add(p.ward);
    }
    for (const item of activities) {
      if (item.metadata?.ward) set.add(item.metadata.ward);
    }
    return Array.from(set).sort((a, b) => a.localeCompare(b));
  }, [patients, activities]);

  const actionOptions = useMemo(() => {
    const set = new Set(KNOWN_ACTION_OPTIONS);
    for (const item of activities) {
      if (item.action) set.add(item.action);
    }
    return Array.from(set).map((value) => ({
      value,
      label: formatActivityActionLabel(value),
    }));
  }, [activities]);

  const summaryCounts = useMemo(() => {
    let acknowledgedCount = 0;
    let patientUpdatesCount = 0;
    let authEventsCount = 0;

    for (const item of activities) {
      if (item.action === 'alert_acknowledged') acknowledgedCount += 1;
      if (item.entityType === 'patient') patientUpdatesCount += 1;
      if (item.action === 'login' || item.action === 'logout') authEventsCount += 1;
    }

    return {
      totalCount: activities.length,
      acknowledgedCount,
      patientUpdatesCount,
      authEventsCount,
    };
  }, [activities]);

  const filteredAndSortedActivities = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();

    const filtered = activities.filter((item) => {
      if (!matchesActivityTab(item, activeTab)) return false;

      if (selectedUserFilter === 'system') {
        if (item.userId != null) return false;
      } else if (selectedUserFilter !== 'all') {
        if (String(item.userId) !== selectedUserFilter) return false;
      }

      if (selectedPatientFilter !== 'all') {
        if (String(item.patientId) !== selectedPatientFilter) return false;
      }

      if (selectedActionFilter !== 'all') {
        if (item.action !== selectedActionFilter) return false;
      }

      const patient = item.patientId ? patientsById.get(item.patientId) : null;
      const itemWard = patient?.ward || item.metadata?.ward || null;
      if (selectedWardFilter !== 'all' && itemWard !== selectedWardFilter) {
        return false;
      }

      if (q) {
        const nurse = formatNurseDisplayName(item).toLowerCase();
        const patientCode = (item.patientCode || patient?.patientCode || '').toLowerCase();
        const patientName = (patient?.fullName || '').toLowerCase();
        const bed = (patient?.bedNumber || item.metadata?.bedNumber || '').toLowerCase();
        const presentation = getActivityPresentation(item);
        const actionLabel = presentation.label.toLowerCase();
        const categoryLabel = presentation.categoryLabel.toLowerCase();
        const details = formatActivityDetails(item, patient).toLowerCase();
        const ward = (itemWard || '').toLowerCase();

        if (
          !nurse.includes(q) &&
          !patientCode.includes(q) &&
          !patientName.includes(q) &&
          !bed.includes(q) &&
          !actionLabel.includes(q) &&
          !categoryLabel.includes(q) &&
          !details.includes(q) &&
          !ward.includes(q)
        ) {
          return false;
        }
      }

      return true;
    });

    filtered.sort((a, b) => {
      const tsA = Date.parse(a.occurredAt || '') || 0;
      const tsB = Date.parse(b.occurredAt || '') || 0;
      if (tsA !== tsB) {
        return sortDir === 'asc' ? tsA - tsB : tsB - tsA;
      }
      return sortDir === 'asc' ? (a.id || 0) - (b.id || 0) : (b.id || 0) - (a.id || 0);
    });

    return filtered;
  }, [
    activities,
    activeTab,
    selectedUserFilter,
    selectedPatientFilter,
    selectedActionFilter,
    selectedWardFilter,
    searchQuery,
    sortDir,
    patientsById,
  ]);

  const totalPages = Math.max(1, Math.ceil(filteredAndSortedActivities.length / ACTIVITY_PAGE_SIZE));
  const safePage = Math.min(page, totalPages);

  const paginatedRows = useMemo(() => {
    const start = (safePage - 1) * ACTIVITY_PAGE_SIZE;
    return filteredAndSortedActivities.slice(start, start + ACTIVITY_PAGE_SIZE);
  }, [filteredAndSortedActivities, safePage]);

  function handleTabChange(nextTab) {
    setActiveTab(nextTab);
    setPage(1);
  }

  function handleExportCsv() {
    if (filteredAndSortedActivities.length === 0) return;

    const headers = [
      'Date & Time',
      'Nurse / Actor',
      'Action',
      'Patient ID',
      'Bed',
      'Ward',
      'Details',
      'Category',
    ];

    const csvRows = [
      headers.map(escapeCsvCell).join(','),
      ...filteredAndSortedActivities.map((item) => {
        const patient = item.patientId ? patientsById.get(item.patientId) : null;
        const presentation = getActivityPresentation(item);
        const patientCode = item.patientCode || patient?.patientCode || '';
        const bedNumber = patient?.bedNumber || item.metadata?.bedNumber || '';
        const ward = patient?.ward || item.metadata?.ward || '';

        return [
          item.occurredAt || '',
          formatNurseDisplayName(item),
          presentation.label,
          patientCode,
          bedNumber ? `Bed ${bedNumber}` : '',
          ward,
          formatActivityDetails(item, patient),
          presentation.categoryLabel,
        ]
          .map(escapeCsvCell)
          .join(',');
      }),
    ];

    const blob = new Blob([csvRows.join('\r\n')], { type: 'text/csv;charset=utf-8;' });
    const url = window.URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `sentinel-ward-nurse-activity-${new Date().toISOString().slice(0, 10)}.csv`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    window.URL.revokeObjectURL(url);
  }

  async function handleLogout() {
    if (!(await logout())) return;
    navigate('/login', { replace: true });
  }

  return (
    <div className="dash-layout">
      <DashboardSidebar
        activeNav="nurse-activity"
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
              <h1 className="dash-page-header__title">Nurse Activity</h1>
            </div>
            <p className="dash-page-header__subtitle">
              Audit trail of nurse actions, system events and patient record updates
            </p>
          </div>

          {loadError && (
            <div className="dash-error-banner" role="alert">
              <span>{loadError}</span>
              <button
                type="button"
                className="dash-error-banner__retry"
                onClick={() => loadActivityData(datePreset, { showLoader: true })}
              >
                Retry
              </button>
            </div>
          )}

          <ActivitySummaryCards
            totalCount={summaryCounts.totalCount}
            acknowledgedCount={summaryCounts.acknowledgedCount}
            patientUpdatesCount={summaryCounts.patientUpdatesCount}
            authEventsCount={summaryCounts.authEventsCount}
          />

          <div className="na-tabs-row">
            <div className="pb-view-tabs na-tabs" role="tablist" aria-label="Activity categories">
              {ACTIVITY_TABS.map((tab) => {
                const isActive = activeTab === tab.id;
                return (
                  <button
                    key={tab.id}
                    type="button"
                    role="tab"
                    aria-selected={isActive}
                    className={
                      isActive
                        ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                        : 'pb-view-tabs__btn'
                    }
                    onClick={() => handleTabChange(tab.id)}
                  >
                    <ActivityTabIcon id={tab.id} />
                    <span>{tab.label}</span>
                  </button>
                );
              })}
            </div>
          </div>

          <div className="na-filters-row" aria-label="Activity filters">
            <select
              className="pb-ward-select na-filter-select"
              aria-label="Filter by nurse"
              value={selectedUserFilter}
              onChange={(e) => {
                setSelectedUserFilter(e.target.value);
                setPage(1);
              }}
            >
              <option value="all">All Nurses</option>
              {nurseOptions.map((opt) => (
                <option key={opt.value} value={opt.value}>
                  {opt.label}
                </option>
              ))}
            </select>

            <select
              className="pb-ward-select na-filter-select"
              aria-label="Filter by patient"
              value={selectedPatientFilter}
              onChange={(e) => {
                setSelectedPatientFilter(e.target.value);
                setPage(1);
              }}
            >
              <option value="all">All Patients</option>
              {patients.map((p) => (
                <option key={p.id} value={String(p.id)}>
                  {p.patientCode} · Bed {p.bedNumber} ({p.fullName})
                </option>
              ))}
            </select>

            <select
              className="pb-ward-select na-filter-select"
              aria-label="Filter by action"
              value={selectedActionFilter}
              onChange={(e) => {
                setSelectedActionFilter(e.target.value);
                setPage(1);
              }}
            >
              <option value="all">All Actions</option>
              {actionOptions.map((opt) => (
                <option key={opt.value} value={opt.value}>
                  {opt.label}
                </option>
              ))}
            </select>

            <select
              className="pb-ward-select na-filter-select"
              aria-label="Filter by ward"
              value={selectedWardFilter}
              onChange={(e) => {
                setSelectedWardFilter(e.target.value);
                setPage(1);
              }}
            >
              <option value="all">All Wards</option>
              {wardOptions.map((ward) => (
                <option key={ward} value={ward}>
                  {ward}
                </option>
              ))}
            </select>

            <div className="na-date-select-wrap">
              <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.9" className="na-date-select-wrap__icon" aria-hidden="true">
                <rect x="3" y="4" width="18" height="17" rx="2" />
                <line x1="3" y1="9.5" x2="21" y2="9.5" />
                <line x1="8" y1="2.5" x2="8" y2="5.5" strokeLinecap="round" />
                <line x1="16" y1="2.5" x2="16" y2="5.5" strokeLinecap="round" />
              </svg>
              <select
                className="pb-ward-select na-date-select"
                aria-label="Select date range"
                value={datePreset}
                onChange={(e) => {
                  setDatePreset(e.target.value);
                  setPage(1);
                }}
              >
                <option value="today">Today</option>
                <option value="24h">Last 24 Hours</option>
                <option value="7d">Last 7 Days</option>
                <option value="30d">Last 30 Days</option>
                <option value="all">All Time</option>
                <option value="custom">Custom Range...</option>
              </select>
            </div>

            <div className="pb-search na-search">
              <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" className="pb-search__icon" aria-hidden="true">
                <circle cx="11" cy="11" r="7" />
                <line x1="16.5" y1="16.5" x2="21" y2="21" strokeLinecap="round" />
              </svg>
              <input
                type="search"
                className="pb-search__input na-search__input"
                placeholder="Search by nurse, patient, action or details..."
                aria-label="Search nurse activity logs"
                value={searchQuery}
                onChange={(e) => {
                  setSearchQuery(e.target.value);
                  setPage(1);
                }}
              />
            </div>
          </div>

          {datePreset === 'custom' && (
            <div className="hs-custom-range" aria-label="Custom activity date range">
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
                onClick={() => {
                  setPage(1);
                  loadActivityData('custom', { showLoader: true });
                }}
                disabled={isLoading}
              >
                Apply Range
              </button>
            </div>
          )}

          {isLoading ? (
            <div className="dash-empty-card" role="status">
              Loading nurse activity audit trail...
            </div>
          ) : (
            <ActivityLogTable
              rows={paginatedRows}
              totalCount={filteredAndSortedActivities.length}
              page={safePage}
              pageSize={ACTIVITY_PAGE_SIZE}
              sortDir={sortDir}
              patientsById={patientsById}
              onToggleSort={() => setSortDir((prev) => (prev === 'desc' ? 'asc' : 'desc'))}
              onPageChange={setPage}
              onExportCsv={handleExportCsv}
              onViewPatient={(pid) => navigate(`/patients/${pid}`)}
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
