import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { DashboardSidebar } from '../components/dashboard/DashboardSidebar.jsx';
import { DashboardTopbar } from '../components/dashboard/DashboardTopbar.jsx';
import { DeviceConnectionCard } from '../components/patient-detail/DeviceConnectionCard.jsx';
import { PatientHistoryTableCard } from '../components/patient-detail/PatientHistoryTableCard.jsx';
import { PatientIdentityBanner } from '../components/patient-detail/PatientIdentityBanner.jsx';
import { PatientInfoCard } from '../components/patient-detail/PatientInfoCard.jsx';
import { PatientLiveVitals } from '../components/patient-detail/PatientLiveVitals.jsx';
import { PatientRecentAlertsCard } from '../components/patient-detail/PatientRecentAlertsCard.jsx';
import { PatientVitalTrendsCard } from '../components/patient-detail/PatientVitalTrendsCard.jsx';
import { UpdateNotesModal } from '../components/patient-detail/UpdateNotesModal.jsx';
import { useAlarms } from '../hooks/useAlarms.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { fetchClinicalThresholds } from '../services/authService.js';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  fetchPatientAlerts,
  fetchPatientDetails,
  fetchPatientVitals,
  updatePatientNotes,
} from '../services/wardService.js';
import { derivePatientDisplayStatus, isTelemetryStale } from '../utils/wardStatus.js';

const RANGE_HOURS = {
  '1h': 1,
  '6h': 6,
  '24h': 24,
};

export function PatientDetailPage() {
  const { id } = useParams();
  const navigate = useNavigate();
  const { user, logout } = useAuth();
  const { acknowledgeAlarm, resolveAlarm } = useAlarms();

  const patientId = Number.parseInt(id || '', 10);

  const [patient, setPatient] = useState(null);
  const [recentVitals, setRecentVitals] = useState([]);
  const [trendVitals, setTrendVitals] = useState([]);
  const [alerts, setAlerts] = useState([]);
  const [timeRange, setTimeRange] = useState('1h');
  const [staleAfterSeconds, setStaleAfterSeconds] = useState(30);

  const [isLoading, setIsLoading] = useState(true);
  const [isLoadingTrends, setIsLoadingTrends] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');
  const [acknowledgingId, setAcknowledgingId] = useState(null);
  const [resolvingId, setResolvingId] = useState(null);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [bannerNotice, setBannerNotice] = useState('');

  const [notesModalOpen, setNotesModalOpen] = useState(false);
  const [isSavingNotes, setIsSavingNotes] = useState(false);
  const [notesError, setNotesError] = useState('');

  const loadTrendWindow = useCallback(
    async (rangeKey) => {
      if (!Number.isInteger(patientId) || patientId <= 0) return;
      setIsLoadingTrends(true);
      try {
        const hours = RANGE_HOURS[rangeKey] || 1;
        const toIso = new Date().toISOString();
        const fromIso = new Date(Date.now() - hours * 3600_000).toISOString();
        const res = await fetchPatientVitals(patientId, 200, { from: fromIso, to: toIso });
        setTrendVitals(res.vitals || []);
      } catch {
        // Keep existing chart data if range reload fails transiently
      } finally {
        setIsLoadingTrends(false);
      }
    },
    [patientId]
  );

  const loadData = useCallback(async () => {
    if (!Number.isInteger(patientId) || patientId <= 0) {
      setErrorMessage('Invalid patient ID.');
      setIsLoading(false);
      return;
    }

    setIsLoading(true);
    setErrorMessage('');
    try {
      const hours = RANGE_HOURS[timeRange] || 1;
      const toIso = new Date().toISOString();
      const fromIso = new Date(Date.now() - hours * 3600_000).toISOString();

      const [thresholdsRes, patRes, recentRes, trendRes, alertsRes] = await Promise.all([
        fetchClinicalThresholds().catch(() => null),
        fetchPatientDetails(patientId),
        fetchPatientVitals(patientId, 20),
        fetchPatientVitals(patientId, 200, { from: fromIso, to: toIso }),
        fetchPatientAlerts(patientId, 20),
      ]);

      const backendStale = thresholdsRes?.clinicalThresholds?.telemetry?.staleAfterSeconds;
      if (typeof backendStale === 'number' && backendStale > 0) {
        setStaleAfterSeconds(backendStale);
      }

      setPatient(patRes.patient);
      setRecentVitals(recentRes.vitals || []);
      setTrendVitals(trendRes.vitals || []);
      setAlerts(alertsRes.alerts || []);
    } catch (err) {
      setErrorMessage(err.message || 'Unable to load patient record.');
    } finally {
      setIsLoading(false);
    }
  }, [patientId, timeRange]);

  useEffect(() => {
    loadData();
  }, [loadData]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      setNowMs(Date.now());
    }, 5000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    if (!Number.isInteger(patientId) || patientId <= 0) return undefined;

    return connectWardRealtime({
      onReconnect: () => loadData(),
      onEvent: (msg) => {
        const { type, payload } = msg || {};
        if (!type || !payload) return;

        if (type === 'vitals_update' && payload.vital?.patientId === patientId) {
          const v = payload.vital;
          setPatient((prev) =>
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
          setRecentVitals((prev) => [v, ...prev.filter((item) => item.id !== v.id)].slice(0, 20));
          setTrendVitals((prev) => [v, ...prev.filter((item) => item.id !== v.id)].slice(0, 200));
        } else if (type === 'critical_alarm' && payload.alert?.patientId === patientId) {
          setAlerts((prev) => [payload.alert, ...prev.filter((a) => a.id !== payload.alert.id)]);
        } else if (
          (type === 'alarm_acknowledged' || type === 'alarm_resolved') &&
          payload.alert?.patientId === patientId
        ) {
          setAlerts((prev) =>
            prev.map((a) => (a.id === payload.alert.id ? payload.alert : a))
          );
        } else if (type === 'device_status' && payload.device) {
          setPatient((prev) => {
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
  }, [loadData, patientId]);

  const activeAlerts = useMemo(
    () => alerts.filter((a) => a.status === 'active'),
    [alerts]
  );

  const displayStatus = useMemo(() => {
    if (!patient) return 'no_signal';
    return derivePatientDisplayStatus(patient, activeAlerts, staleAfterSeconds, nowMs);
  }, [patient, activeAlerts, staleAfterSeconds, nowMs]);

  const isSignalStale = useMemo(() => {
    if (!patient) return true;
    return isTelemetryStale(patient.latestVital, staleAfterSeconds, nowMs);
  }, [patient, staleAfterSeconds, nowMs]);

  const hrHistory = useMemo(
    () =>
      [...recentVitals]
        .reverse()
        .map((v) => v.heartRate)
        .filter((v) => typeof v === 'number' && Number.isFinite(v))
        .slice(-14),
    [recentVitals]
  );

  const spo2History = useMemo(
    () =>
      [...recentVitals]
        .reverse()
        .map((v) => v.spo2)
        .filter((v) => typeof v === 'number' && Number.isFinite(v))
        .slice(-14),
    [recentVitals]
  );

  async function handleAcknowledge(alertId) {
    setAcknowledgingId(alertId);
    try {
      const updated = await acknowledgeAlarm(alertId);
      if (updated) {
        setAlerts((prev) => prev.map((a) => (a.id === updated.id ? updated : a)));
      }
    } catch (err) {
      setBannerNotice(err.message || 'Unable to acknowledge alert.');
    } finally {
      setAcknowledgingId(null);
    }
  }

  async function handleResolve(alertId) {
    setResolvingId(alertId);
    try {
      const updated = await resolveAlarm(alertId);
      if (updated) {
        setAlerts((prev) => prev.map((a) => (a.id === updated.id ? updated : a)));
      }
    } catch (err) {
      setBannerNotice(err.message || 'Unable to resolve alert.');
    } finally {
      setResolvingId(null);
    }
  }

  async function handleSaveNotes(nextNotes) {
    setIsSavingNotes(true);
    setNotesError('');
    try {
      const res = await updatePatientNotes(patientId, nextNotes);
      if (res?.patient) {
        setPatient(res.patient);
      }
      setNotesModalOpen(false);
      setBannerNotice('Patient notes updated and recorded in nurse activity.');
    } catch (err) {
      setNotesError(err.message || 'Unable to update patient notes.');
    } finally {
      setIsSavingNotes(false);
    }
  }

  function handleChangeTimeRange(nextRange) {
    setTimeRange(nextRange);
    loadTrendWindow(nextRange);
  }

  async function handleLogout() {
    if (!(await logout())) return;
    navigate('/login', { replace: true });
  }

  const latestSignalQuality = recentVitals[0]?.signalQuality ?? null;

  return (
    <div className="dash-layout">
      <DashboardSidebar
        activeNav="patients-beds"
        activeAlertCount={activeAlerts.length}
        isOpenMobile={mobileMenuOpen}
        onCloseMobile={() => setMobileMenuOpen(false)}
      />

      <div className="dash-workspace pb-workspace">
        <DashboardTopbar
          user={user}
          activeAlertCount={activeAlerts.length}
          onAlertBellClick={() => navigate('/alerts')}
          onLogout={handleLogout}
          onOpenMobileSidebar={() => setMobileMenuOpen(true)}
        />

        <main className="dash-main pb-main">
          <div className="pd-top-nav">
            <Link to="/patients" className="pd-back-pill">
              &larr; Back to Patients &amp; Beds
            </Link>
          </div>

          <div className="pd-header-row">
            <div className="dash-page-header pd-header-copy">
              <div className="dash-page-header__title-row">
                <span className="dash-page-header__bar" aria-hidden="true" />
                <h1 className="dash-page-header__title">Patient Detail</h1>
              </div>
              <p className="dash-page-header__subtitle">
                Complete vitals, trends, alerts and history for the selected patient
              </p>
            </div>

            <div className="pd-header-actions">
              <button
                type="button"
                className="pd-btn-outline"
                onClick={() => {
                  setNotesError('');
                  setNotesModalOpen(true);
                }}
                disabled={!patient || isLoading}
              >
                <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <path d="M12 20h9" strokeLinecap="round" />
                  <path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4L16.5 3.5z" strokeLinejoin="round" />
                </svg>
                <span>Update Notes</span>
              </button>

              <button
                type="button"
                className="pd-btn-mustard"
                onClick={() =>
                  setBannerNotice(
                    'Manual activity entry (POST /api/activity) is not supported by the backend yet. Actions such as Update Notes and alert acknowledgements are audited automatically.'
                  )
                }
                title="Manual activity creation endpoint is not available in the current backend; clinical actions are audited automatically."
              >
                <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <rect x="5" y="4" width="14" height="16" rx="2" />
                  <path d="M9 4h6v2.5H9z" />
                  <line x1="9" y1="11" x2="15" y2="11" strokeLinecap="round" />
                  <line x1="9" y1="15" x2="13" y2="15" strokeLinecap="round" />
                </svg>
                <span>Record Activity</span>
              </button>
            </div>
          </div>

          {bannerNotice && (
            <div className="dash-notice" role="status">
              <span>{bannerNotice}</span>
              <button
                type="button"
                className="dash-notice__close"
                onClick={() => setBannerNotice('')}
                aria-label="Dismiss notice"
              >
                &times;
              </button>
            </div>
          )}

          {isLoading ? (
            <div className="dash-empty-card" role="status">
              Loading patient telemetry, alerts, and vital history...
            </div>
          ) : errorMessage ? (
            <div className="dash-error-banner" role="alert">
              <span>{errorMessage}</span>
              <button type="button" className="dash-error-banner__retry" onClick={loadData}>
                Retry
              </button>
            </div>
          ) : (
            patient && (
              <>
                <PatientIdentityBanner
                  patient={patient}
                  displayStatus={displayStatus}
                  isSignalStale={isSignalStale}
                  nowMs={nowMs}
                />

                <PatientLiveVitals
                  patient={patient}
                  displayStatus={displayStatus}
                  isSignalStale={isSignalStale}
                  staleAfterSeconds={staleAfterSeconds}
                  alerts={alerts}
                  hrHistory={hrHistory}
                  spo2History={spo2History}
                  nowMs={nowMs}
                />

                <div className="pd-split-grid">
                  <PatientVitalTrendsCard
                    vitals={trendVitals}
                    timeRange={timeRange}
                    onChangeTimeRange={handleChangeTimeRange}
                    isLoading={isLoadingTrends}
                  />
                  <PatientInfoCard patient={patient} />
                </div>

                <div className="pd-split-grid">
                  <PatientRecentAlertsCard
                    alerts={alerts}
                    patient={patient}
                    acknowledgingId={acknowledgingId}
                    resolvingId={resolvingId}
                    onAcknowledge={handleAcknowledge}
                    onResolve={handleResolve}
                    onViewAll={() => navigate('/alerts')}
                  />
                  <DeviceConnectionCard
                    patient={patient}
                    displayStatus={displayStatus}
                    isSignalStale={isSignalStale}
                    latestSignalQuality={latestSignalQuality}
                    nowMs={nowMs}
                  />
                </div>

                <PatientHistoryTableCard
                  vitals={recentVitals}
                  onViewFullHistory={() => navigate(`/history?patientId=${patient.id}`)}
                />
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

      <UpdateNotesModal
        isOpen={notesModalOpen}
        initialNotes={patient?.notes || ''}
        isSaving={isSavingNotes}
        errorMessage={notesError}
        onSave={handleSaveNotes}
        onClose={() => setNotesModalOpen(false)}
      />
    </div>
  );
}
