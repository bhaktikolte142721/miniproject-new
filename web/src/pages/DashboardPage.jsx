import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { ActiveAlertsPanel } from '../components/dashboard/ActiveAlertsPanel.jsx';
import { DashboardSidebar } from '../components/dashboard/DashboardSidebar.jsx';
import { DashboardTopbar } from '../components/dashboard/DashboardTopbar.jsx';
import { PatientDetailModal } from '../components/dashboard/PatientDetailModal.jsx';
import { PatientMonitoringRow } from '../components/dashboard/PatientMonitoringRow.jsx';
import { WardSummaryCards } from '../components/dashboard/WardSummaryCards.jsx';
import { useAlarms } from '../hooks/useAlarms.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { checkBackendHealth, fetchClinicalThresholds } from '../services/authService.js';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  fetchActiveAlerts,
  fetchActivePatients,
  fetchRecentVitals,
} from '../services/wardService.js';
import { derivePatientDisplayStatus, formatRelativeTime, isTelemetryStale } from '../utils/wardStatus.js';

const MAX_SPARKLINE_POINTS = 14;

function groupVitalsByPatient(vitals = []) {
  const map = new Map();
  // API returns newest first; reverse so sparklines flow left-to-right chronologically
  const chronological = [...vitals].reverse();
  for (const v of chronological) {
    const bucket = map.get(v.patientId) || { hr: [], spo2: [] };
    if (typeof v.heartRate === 'number' && Number.isFinite(v.heartRate)) {
      bucket.hr.push(v.heartRate);
      if (bucket.hr.length > MAX_SPARKLINE_POINTS) bucket.hr.shift();
    }
    if (typeof v.spo2 === 'number' && Number.isFinite(v.spo2)) {
      bucket.spo2.push(v.spo2);
      if (bucket.spo2.length > MAX_SPARKLINE_POINTS) bucket.spo2.shift();
    }
    map.set(v.patientId, bucket);
  }
  return map;
}

export function DashboardPage() {
  const { user, logout } = useAuth();
  const { acknowledgeAlarm } = useAlarms();
  const navigate = useNavigate();

  const [patients, setPatients] = useState([]);
  const [alerts, setAlerts] = useState([]);
  const [vitalsByPatient, setVitalsByPatient] = useState(() => new Map());
  const [staleAfterSeconds, setStaleAfterSeconds] = useState(30);
  const [isLoading, setIsLoading] = useState(true);
  const [isRefreshing, setIsRefreshing] = useState(false);
  const [loadError, setLoadError] = useState('');
  const [ackError, setAckError] = useState('');
  const [acknowledgingId, setAcknowledgingId] = useState(null);
  const [selectedPatientId, setSelectedPatientId] = useState(null);
  const [wsStatus, setWsStatus] = useState('connecting');
  const [systemHealth, setSystemHealth] = useState({ backendOnline: null, databaseOnline: null });
  const [lastSyncedAt, setLastSyncedAt] = useState(null);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const [activeNav, setActiveNav] = useState('live-ward');
  const [navNotice, setNavNotice] = useState('');
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);

  const loadDashboardData = useCallback(async ({ silent = false } = {}) => {
    if (silent) {
      setIsRefreshing(true);
    } else {
      setIsLoading(true);
    }
    setLoadError('');

    try {
      const [healthRes, thresholdsRes, patientsRes, alertsRes, vitalsRes] = await Promise.all([
        checkBackendHealth().catch(() => null),
        fetchClinicalThresholds().catch(() => null),
        fetchActivePatients(100),
        fetchActiveAlerts(50),
        fetchRecentVitals(200),
      ]);

      const backendStaleSec =
        thresholdsRes?.clinicalThresholds?.telemetry?.staleAfterSeconds ??
        healthRes?.clinicalThresholds?.telemetry?.staleAfterSeconds;
      if (typeof backendStaleSec === 'number' && backendStaleSec > 0) {
        setStaleAfterSeconds(backendStaleSec);
      }

      setSystemHealth({
        backendOnline: Boolean(healthRes?.ok),
        databaseOnline: Boolean(healthRes?.database?.connected),
      });

      setPatients(patientsRes?.patients || []);
      setAlerts(alertsRes?.alerts || []);
      setVitalsByPatient(groupVitalsByPatient(vitalsRes?.vitals || []));
      setLastSyncedAt(new Date().toISOString());
    } catch (err) {
      setLoadError(err.message || 'Unable to load Live Ward telemetry from the server.');
    } finally {
      setIsLoading(false);
      setIsRefreshing(false);
    }
  }, []);

  useEffect(() => {
    loadDashboardData();
  }, [loadDashboardData]);

  useEffect(() => {
    if (!import.meta.env.DEV) return undefined;
    const handleWardSync = () => loadDashboardData({ silent: true });
    window.addEventListener('sentinel:ward-sync', handleWardSync);
    return () => window.removeEventListener('sentinel:ward-sync', handleWardSync);
  }, [loadDashboardData]);

  // Clock tick only updates relative time labels and checks staleness against backend staleAfterSeconds
  useEffect(() => {
    const timer = window.setInterval(() => {
      setNowMs(Date.now());
    }, 5000);
    return () => window.clearInterval(timer);
  }, []);

  // Subscribe to real-time WebSocket events from the backend
  useEffect(() => {
    const disconnect = connectWardRealtime({
      onStatusChange: (status) => setWsStatus(status),
      onEvent: (message) => {
        const { type, payload } = message || {};
        if (!type || !payload) return;

        if (type === 'vitals_update' && payload.vital) {
          const incoming = payload.vital;
          let foundExisting = false;
          setPatients((prev) => {
            foundExisting = prev.some((p) => p.id === incoming.patientId);
            return prev.map((p) =>
              p.id === incoming.patientId
                ? {
                    ...p,
                    latestVital: {
                      id: incoming.id,
                      heartRate: incoming.heartRate,
                      spo2: incoming.spo2,
                      telemetryStatus: incoming.telemetryStatus,
                      clinicalStatus: incoming.clinicalStatus,
                      recordedAt: incoming.recordedAt,
                    },
                  }
                : p
            );
          });
          if (!foundExisting) {
            loadDashboardData({ silent: true });
          }

          setVitalsByPatient((prev) => {
            const next = new Map(prev);
            const current = next.get(incoming.patientId) || { hr: [], spo2: [] };
            const hr = [...current.hr];
            const spo2 = [...current.spo2];
            if (typeof incoming.heartRate === 'number' && Number.isFinite(incoming.heartRate)) {
              hr.push(incoming.heartRate);
              if (hr.length > MAX_SPARKLINE_POINTS) hr.shift();
            }
            if (typeof incoming.spo2 === 'number' && Number.isFinite(incoming.spo2)) {
              spo2.push(incoming.spo2);
              if (spo2.length > MAX_SPARKLINE_POINTS) spo2.shift();
            }
            next.set(incoming.patientId, { hr, spo2 });
            return next;
          });

          setLastSyncedAt(new Date().toISOString());
        } else if (type === 'critical_alarm' && payload.alert) {
          const incomingAlert = payload.alert;
          setAlerts((prev) => {
            const filtered = prev.filter((a) => a.id !== incomingAlert.id);
            return incomingAlert.status === 'active' ? [incomingAlert, ...filtered] : filtered;
          });
          setLastSyncedAt(new Date().toISOString());
        } else if (
          (type === 'alarm_acknowledged' || type === 'alarm_resolved') &&
          payload.alert
        ) {
          const updatedAlert = payload.alert;
          setAlerts((prev) => prev.filter((a) => a.id !== updatedAlert.id));
          setLastSyncedAt(new Date().toISOString());
        } else if (type === 'device_status' && payload.device) {
          const updatedDevice = payload.device;
          setPatients((prev) =>
            prev.map((p) =>
              p.assignedDeviceId === updatedDevice.id
                ? {
                    ...p,
                    assignedDevice: {
                      id: updatedDevice.id,
                      deviceUid: updatedDevice.deviceUid,
                      deviceName: updatedDevice.deviceName,
                      deviceType: updatedDevice.deviceType,
                      status: updatedDevice.status,
                      lastSeenAt: updatedDevice.lastSeenAt,
                    },
                  }
                : p
            )
          );
        }
      },
    });

    return disconnect;
  }, []);

  const patientsById = useMemo(() => {
    const map = new Map();
    for (const p of patients) {
      map.set(p.id, p);
    }
    return map;
  }, [patients]);

  const alertsByPatientId = useMemo(() => {
    const map = new Map();
    for (const a of alerts) {
      const list = map.get(a.patientId) || [];
      list.push(a);
      map.set(a.patientId, list);
    }
    return map;
  }, [alerts]);

  const patientDisplayRows = useMemo(() => {
    return patients.map((patient) => {
      const pAlerts = alertsByPatientId.get(patient.id) || [];
      const displayStatus = derivePatientDisplayStatus(
        patient,
        pAlerts,
        staleAfterSeconds,
        nowMs
      );
      return { patient, displayStatus };
    });
  }, [patients, alertsByPatientId, staleAfterSeconds, nowMs]);

  const summaryCounts = useMemo(() => {
    let monitoring = 0;
    let noSignal = 0;
    for (const row of patientDisplayRows) {
      if (row.displayStatus === 'no_signal' || isTelemetryStale(row.patient.latestVital, staleAfterSeconds, nowMs)) {
        noSignal += 1;
      } else {
        monitoring += 1;
      }
    }
    return {
      beds: patients.length,
      monitoring,
      activeAlerts: alerts.length,
      noSignal,
      reporting: monitoring,
    };
  }, [patientDisplayRows, patients.length, alerts.length, staleAfterSeconds, nowMs]);

  const wardLabel = useMemo(() => {
    const wards = Array.from(new Set(patients.map((p) => p.ward).filter(Boolean)));
    if (wards.length === 1) return wards[0];
    if (wards.length > 1) return `${wards.length} Wards`;
    return 'Ward 2';
  }, [patients]);

  const wardHeadingSubtitle = `${wardLabel} • Real-time monitoring`;

  async function handleAcknowledgeAlert(alertId) {
    setAckError('');
    setAcknowledgingId(alertId);
    try {
      const updated = await acknowledgeAlarm(alertId);
      if (updated) {
        setAlerts((prev) => prev.filter((a) => a.id !== updated.id));
      }
    } catch (err) {
      setAckError(err.message || 'Unable to acknowledge alert.');
    } finally {
      setAcknowledgingId(null);
    }
  }

  async function handleLogout() {
    if (!(await logout())) return;
    navigate('/login', { replace: true });
  }

  function handleSelectNav(navId) {
    if (navId === 'live-ward') {
      setActiveNav('live-ward');
      setNavNotice('');
      return;
    }
    if (navId === 'alerts') {
      navigate('/alerts');
    }
  }

  return (
    <div className="dash-layout">
      <DashboardSidebar
        activeNav={activeNav}
        activeAlertCount={alerts.length}
        onSelectNav={handleSelectNav}
        isOpenMobile={mobileMenuOpen}
        onCloseMobile={() => setMobileMenuOpen(false)}
        systemStatus={{
          backendOnline: systemHealth.backendOnline,
          wsStatus,
          databaseOnline: systemHealth.databaseOnline,
        }}
      />

      <div className="dash-workspace pb-workspace">
        <DashboardTopbar
          user={user}
          activeAlertCount={alerts.length}
          onAlertBellClick={() => navigate('/alerts')}
          onLogout={handleLogout}
          onOpenMobileSidebar={() => setMobileMenuOpen(true)}
        />

        <main className="dash-main pb-main">
          <div className="dash-page-header">
            <div className="dash-page-header__title-row">
              <span className="dash-page-header__bar" aria-hidden="true" />
              <h1 className="dash-page-header__title">Live Ward</h1>
            </div>
            <p className="dash-page-header__subtitle">{wardHeadingSubtitle}</p>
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
              <button
                type="button"
                className="dash-error-banner__retry"
                onClick={() => loadDashboardData()}
              >
                Retry
              </button>
            </div>
          )}

          <WardSummaryCards
            bedsCount={summaryCounts.beds}
            normalCount={summaryCounts.monitoring}
            activeAlertsCount={summaryCounts.activeAlerts}
            noSignalCount={summaryCounts.noSignal}
          />

          <div className="dash-system-strip" role="status" aria-label="Ward system status">
            <div className="dash-system-strip__group">
              <span className="dash-system-strip__ward">
                {wardLabel.toUpperCase()} &bull; SYSTEM STATUS
              </span>
              <span className="dash-system-strip__item">
                <span
                  className={
                    systemHealth.backendOnline === true
                      ? 'dash-status-dot dash-status-dot--ok'
                      : systemHealth.backendOnline === false
                        ? 'dash-status-dot dash-status-dot--err'
                        : 'dash-status-dot dash-status-dot--idle'
                  }
                  aria-hidden="true"
                />
                <span>
                  {systemHealth.backendOnline === true
                    ? 'Backend Connected'
                    : systemHealth.backendOnline === false
                      ? 'Backend Offline'
                      : 'Backend Checking'}
                </span>
              </span>
              <span className="dash-system-strip__item">
                <span
                  className={
                    wsStatus === 'connected'
                      ? 'dash-status-dot dash-status-dot--ok'
                      : wsStatus === 'disconnected'
                        ? 'dash-status-dot dash-status-dot--warn'
                        : 'dash-status-dot dash-status-dot--idle'
                  }
                  aria-hidden="true"
                />
                <span>
                  {wsStatus === 'connected'
                    ? 'WebSocket Connected'
                    : `WebSocket ${wsStatus}`}
                </span>
              </span>
              <span className="dash-system-strip__item">
                <span
                  className={
                    systemHealth.databaseOnline === true
                      ? 'dash-status-dot dash-status-dot--ok'
                      : systemHealth.databaseOnline === false
                        ? 'dash-status-dot dash-status-dot--err'
                        : 'dash-status-dot dash-status-dot--idle'
                  }
                  aria-hidden="true"
                />
                <span>
                  {systemHealth.databaseOnline === true
                    ? 'Database Online'
                    : systemHealth.databaseOnline === false
                      ? 'Database Offline'
                      : 'Database Checking'}
                </span>
              </span>
              <span className="dash-system-strip__item">
                <span
                  className={
                    summaryCounts.reporting > 0
                      ? 'dash-status-dot dash-status-dot--ok'
                      : 'dash-status-dot dash-status-dot--idle'
                  }
                  aria-hidden="true"
                />
                <span>
                  {summaryCounts.reporting}{' '}
                  {summaryCounts.reporting === 1 ? 'Device' : 'Devices'} Reporting
                </span>
              </span>
            </div>
            <span className="dash-system-strip__updated">
              {lastSyncedAt ? `Updated ${formatRelativeTime(lastSyncedAt, nowMs)}` : 'Syncing...'}
            </span>
          </div>

          <ActiveAlertsPanel
            alerts={alerts}
            patientsById={patientsById}
            acknowledgingId={acknowledgingId}
            ackError={ackError}
            onAcknowledge={handleAcknowledgeAlert}
            onViewPatient={(pid) => setSelectedPatientId(pid)}
            lastSyncedAt={lastSyncedAt}
            nowMs={nowMs}
          />

          <section className="dash-monitoring" aria-label="Patient monitoring">
            <div className="dash-monitoring__header">
              <div className="dash-monitoring__title-row">
                <span className="dash-monitoring__bar" aria-hidden="true" />
                <h2 className="dash-monitoring__title">Patient Monitoring</h2>
              </div>

              <div className="dash-monitoring__sync">
                <button
                  type="button"
                  className="dash-refresh-btn"
                  onClick={() => loadDashboardData({ silent: true })}
                  disabled={isRefreshing || isLoading}
                >
                  <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                    <polyline points="23 4 23 10 17 10" strokeLinecap="round" strokeLinejoin="round" />
                    <path d="M20.49 15a9 9 0 1 1-2.12-9.36L23 10" strokeLinecap="round" strokeLinejoin="round" />
                  </svg>
                  <span>{isRefreshing ? 'Refreshing...' : 'Refresh'}</span>
                </button>
                <span className="dash-monitoring__sync-text">
                  <span className={`dash-ws-dot dash-ws-dot--${wsStatus}`} aria-hidden="true" />
                  {wsStatus === 'connected' ? 'Connected' : `WebSocket ${wsStatus}`} &bull;{' '}
                  {lastSyncedAt ? `Dashboard sync ${formatRelativeTime(lastSyncedAt, nowMs)}` : 'Syncing...'}
                </span>
              </div>
            </div>

            {isLoading ? (
              <div className="dash-empty-card" role="status">
                Loading active ward beds and telemetry...
              </div>
            ) : patientDisplayRows.length === 0 ? (
              <div className="dash-empty-card">
                <strong>No active patients in the ward</strong>
                <p>
                  No active patient records were found in SQLite. Admit a patient via the backend API to begin live monitoring.
                </p>
              </div>
            ) : (
              <div className="dash-monitoring__list">
                {patientDisplayRows.map(({ patient, displayStatus }) => {
                  const series = vitalsByPatient.get(patient.id) || { hr: [], spo2: [] };
                  return (
                    <PatientMonitoringRow
                      key={patient.id}
                      patient={patient}
                      displayStatus={displayStatus}
                      patientAlerts={alertsByPatientId.get(patient.id) || []}
                      staleAfterSeconds={staleAfterSeconds}
                      hrHistory={series.hr}
                      spo2History={series.spo2}
                      onSelectPatient={(pid) => setSelectedPatientId(pid)}
                      nowMs={nowMs}
                    />
                  );
                })}
              </div>
            )}
          </section>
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

      <PatientDetailModal
        patientId={selectedPatientId}
        onClose={() => setSelectedPatientId(null)}
      />
    </div>
  );
}
