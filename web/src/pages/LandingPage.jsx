import { useCallback, useEffect, useMemo, useState } from 'react';
import { Link, useNavigate } from 'react-router-dom';
import heroHospitalBedImg from '../assets/hero-hospital-bed.jpg';
import {
  formatActivityActionLabel,
  formatActivityDetails,
} from '../components/activity/activityFormatters.js';
import { PatientTrendsChart } from '../components/landing/PatientTrendsChart.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { checkBackendHealth, fetchClinicalThresholds } from '../services/authService.js';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  acknowledgeWardAlert,
  fetchActiveAlerts,
  fetchActivePatients,
  fetchNurseActivity,
  fetchPatientAlerts,
  fetchPatientVitals,
} from '../services/wardService.js';
import { derivePatientDisplayStatus, formatRelativeTime } from '../utils/wardStatus.js';

const NORMAL_ECG_POINTS =
  '0,22 24,22 30,15 36,28 42,7 48,34 54,22 86,22 92,16 98,27 104,8 110,33 116,22 146,22 152,15 158,28 164,9 170,32 176,22 210,22';
const ALERT_ECG_POINTS =
  '0,22 18,22 24,13 30,31 36,5 42,36 48,22 72,22 78,13 84,31 90,6 96,35 102,22 126,22 132,12 138,31 144,6 150,35 156,22 180,22 186,15 192,29 198,22 210,22';

function BedIcon({ size = 18 }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="currentColor" aria-hidden="true">
      <path d="M2 7v11h2v-3h16v3h2v-6a4 4 0 0 0-4-4H9v4H4V7H2z" />
      <circle cx="6.5" cy="9.5" r="1.5" />
    </svg>
  );
}

function HeartIcon({ size = 18, color = 'currentColor' }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke={color} strokeWidth="1.9" aria-hidden="true">
      <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
    </svg>
  );
}

function LungsIcon({ size = 18, color = 'currentColor' }) {
  return (
    <svg viewBox="0 0 24 24" width={size} height={size} fill="none" stroke={color} strokeWidth="1.8" aria-hidden="true">
      <path d="M12 4v7" strokeLinecap="round" />
      <path d="M12 10c-2-1.5-5.5-2.2-7.2.4C3.5 12.4 3 16.2 4 18.8c.7 1.7 3.5 1.8 5.2.6 1.2-.8 1.8-2.4 1.8-4.4V10z" />
      <path d="M12 10c2-1.5 5.5-2.2 7.2.4 1.3 2 1.8 5.8.8 8.4-.7 1.7-3.5 1.8-5.2.6-1.2-.8-1.8-2.4-1.8-4.4V10z" />
    </svg>
  );
}

function mapDisplayStatusToLandingBadge(status) {
  if (status === 'critical' || status === 'warning') {
    return { label: 'ALERT', tone: 'alert' };
  }
  if (status === 'normal') {
    return { label: 'NORMAL', tone: 'normal' };
  }
  return { label: 'STALE', tone: 'stale' };
}

function formatClockTime(isoString) {
  if (!isoString) return '—';
  const ts = Date.parse(isoString);
  if (Number.isNaN(ts)) return '—';
  return new Date(ts).toLocaleTimeString('en-GB', {
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

export function LandingPage() {
  const navigate = useNavigate();
  const { isAuthenticated, isInitializing } = useAuth();

  const [systemOnline, setSystemOnline] = useState(null);
  const [staleAfterSeconds, setStaleAfterSeconds] = useState(30);
  const [patients, setPatients] = useState([]);
  const [alerts, setAlerts] = useState([]);
  const [focusPatientAlerts, setFocusPatientAlerts] = useState([]);
  const [trendRange, setTrendRange] = useState('1h');
  const [trendVitals, setTrendVitals] = useState([]);
  const [activities, setActivities] = useState([]);
  const [acknowledgingId, setAcknowledgingId] = useState(null);
  const [isLoadingData, setIsLoadingData] = useState(false);
  const [isLoadingTrends, setIsLoadingTrends] = useState(false);
  const [nowMs, setNowMs] = useState(() => Date.now());

  // Public system health check
  useEffect(() => {
    let active = true;
    checkBackendHealth()
      .then((res) => {
        if (!active) return;
        setSystemOnline(Boolean(res?.ok));
      })
      .catch(() => {
        if (active) setSystemOnline(false);
      });
    return () => {
      active = false;
    };
  }, []);

  const loadAuthenticatedPreview = useCallback(async () => {
    if (!isAuthenticated) return;
    setIsLoadingData(true);
    try {
      const [thresholdsRes, patRes, alertRes, actRes] = await Promise.all([
        fetchClinicalThresholds().catch(() => null),
        fetchActivePatients(20).catch(() => ({ patients: [] })),
        fetchActiveAlerts(20).catch(() => ({ alerts: [] })),
        fetchNurseActivity({ limit: 5 }).catch(() => ({ activity: [] })),
      ]);
      if (thresholdsRes?.clinicalThresholds?.telemetry?.staleAfterSeconds > 0) {
        setStaleAfterSeconds(thresholdsRes.clinicalThresholds.telemetry.staleAfterSeconds);
      }
      setPatients(patRes?.patients || []);
      setAlerts(alertRes?.alerts || []);
      setActivities(actRes?.activity || []);
    } finally {
      setIsLoadingData(false);
    }
  }, [isAuthenticated]);

  useEffect(() => {
    if (isInitializing) return;
    if (!isAuthenticated) {
      setPatients([]);
      setAlerts([]);
      setFocusPatientAlerts([]);
      setTrendVitals([]);
      setActivities([]);
      return;
    }
    loadAuthenticatedPreview();
  }, [isInitializing, isAuthenticated, loadAuthenticatedPreview]);

  // Select primary focus patient (prioritize a patient with active alerts, else first patient)
  const focusPatient = useMemo(() => {
    if (patients.length === 0) return null;
    const alertingId = alerts[0]?.patientId;
    if (alertingId) {
      const match = patients.find((p) => p.id === alertingId);
      if (match) return match;
    }
    return patients[0];
  }, [patients, alerts]);

  const loadFocusPatientVitals = useCallback(async () => {
    if (!isAuthenticated || !focusPatient?.id) {
      setTrendVitals([]);
      setFocusPatientAlerts([]);
      return;
    }

    const hours = trendRange === '24h' ? 24 : trendRange === '6h' ? 6 : 1;
    const now = new Date();
    const from = new Date(now.getTime() - hours * 3600_000).toISOString();
    const to = now.toISOString();

    setIsLoadingTrends(true);
    try {
      const [vitalsRes, pAlertsRes] = await Promise.all([
        fetchPatientVitals(focusPatient.id, 200, { from, to }).catch(() => ({ vitals: [] })),
        fetchPatientAlerts(focusPatient.id, 10).catch(() => ({ alerts: [] })),
      ]);
      setTrendVitals(vitalsRes?.vitals || []);
      setFocusPatientAlerts(pAlertsRes?.alerts || []);
    } finally {
      setIsLoadingTrends(false);
    }
  }, [isAuthenticated, focusPatient?.id, trendRange]);

  useEffect(() => {
    loadFocusPatientVitals();
  }, [loadFocusPatientVitals]);

  // WebSocket updates when signed in
  useEffect(() => {
    if (!isAuthenticated) return undefined;
    return connectWardRealtime({
      onEvent: (msg) => {
        const { type, payload } = msg || {};
        if (!type || !payload) return;

        if (type === 'vitals_update' && payload.vital) {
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
          if (focusPatient?.id === v.patientId) {
            setTrendVitals((prev) => [v, ...prev.filter((item) => item.id !== v.id)].slice(0, 200));
          }
        } else if (type === 'critical_alarm' && payload.alert) {
          setAlerts((prev) => [payload.alert, ...prev.filter((a) => a.id !== payload.alert.id)]);
          fetchNurseActivity({ limit: 5 })
            .then((res) => setActivities(res?.activity || []))
            .catch(() => {});
        } else if (
          (type === 'alarm_acknowledged' || type === 'alarm_resolved') &&
          payload.alert
        ) {
          setAlerts((prev) => prev.filter((a) => a.id !== payload.alert.id));
          fetchNurseActivity({ limit: 5 })
            .then((res) => setActivities(res?.activity || []))
            .catch(() => {});
        }
      },
    });
  }, [isAuthenticated, focusPatient?.id]);

  useEffect(() => {
    const timer = window.setInterval(() => setNowMs(Date.now()), 10_000);
    return () => window.clearInterval(timer);
  }, []);

  const alertsByPatientId = useMemo(() => {
    const map = new Map();
    for (const a of alerts) {
      const list = map.get(a.patientId) || [];
      list.push(a);
      map.set(a.patientId, list);
    }
    return map;
  }, [alerts]);

  const patientsById = useMemo(() => {
    const map = new Map();
    for (const p of patients) {
      map.set(p.id, p);
    }
    return map;
  }, [patients]);

  const bedDisplayList = useMemo(() => {
    return patients.map((p) => {
      const pAlerts = alertsByPatientId.get(p.id) || [];
      const status = derivePatientDisplayStatus(p, pAlerts, staleAfterSeconds, nowMs);
      const badge = mapDisplayStatusToLandingBadge(status);
      return { patient: p, status, badge };
    });
  }, [patients, alertsByPatientId, staleAfterSeconds, nowMs]);

  const previewSlots = useMemo(() => {
    if (!isAuthenticated) {
      return [0, 1, 2].map((idx) => ({
        key: `slot-${idx + 1}`,
        bedLabel: `Bed 0${idx + 1}`,
        badge: { label: 'SIGN IN', tone: 'stale' },
        hr: '—',
        spo2: '—',
        waveType: 'none',
      }));
    }

    const filled = bedDisplayList.slice(0, 3).map(({ patient, badge }) => {
      const v = patient.latestVital;
      const isStale = badge.tone === 'stale';
      return {
        key: `patient-${patient.id}`,
        bedLabel: patient.bedNumber ? `Bed ${patient.bedNumber}` : patient.patientCode,
        badge,
        hr: !isStale && v?.heartRate != null ? String(Math.round(v.heartRate)) : '—',
        spo2: !isStale && v?.spo2 != null ? `${Math.round(v.spo2)}%` : '—',
        waveType: isStale ? 'none' : badge.tone,
      };
    });

    while (filled.length < 3) {
      const slotNum = filled.length + 1;
      filled.push({
        key: `empty-${slotNum}`,
        bedLabel: `Bed 0${slotNum}`,
        badge: { label: 'NO SIGNAL', tone: 'stale' },
        hr: '—',
        spo2: '—',
        waveType: 'none',
      });
    }

    return filled;
  }, [isAuthenticated, bedDisplayList]);

  async function handleAcknowledgeBannerAlert(alertId) {
    if (!isAuthenticated) {
      navigate('/login');
      return;
    }
    setAcknowledgingId(alertId);
    try {
      await acknowledgeWardAlert(alertId);
      setAlerts((prev) => prev.filter((a) => a.id !== alertId));
      const actRes = await fetchNurseActivity({ limit: 5 }).catch(() => null);
      if (actRes?.activity) setActivities(actRes.activity);
    } finally {
      setAcknowledgingId(null);
    }
  }

  function scrollToSection(id) {
    const el = document.getElementById(id);
    if (el) {
      el.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
  }

  function handlePrimaryEntry() {
    navigate(isAuthenticated ? '/app' : '/login');
  }

  const latestFocusVital = focusPatient?.latestVital || null;
  const focusLastAlert = focusPatientAlerts[0] || alerts.find((a) => a.patientId === focusPatient?.id) || null;

  const statusText = useMemo(() => {
    if (systemOnline === false) return 'System Offline • Server Unreachable';
    if (isAuthenticated && systemOnline !== null) {
      return `System Online • ${patients.length} ${patients.length === 1 ? 'Bed' : 'Beds'} Connected`;
    }
    if (systemOnline) return 'System Online • Telemetry Ready';
    return 'Connecting to Monitoring Server...';
  }, [systemOnline, isAuthenticated, patients.length]);

  const timelineItems = useMemo(() => {
    if (!isAuthenticated) {
      return [
        {
          id: 'auth-notice',
          time: '—',
          action: 'Sign in to inspect the live nurse activity audit trail.',
          badgeLabel: 'Protected',
          tone: 'info',
        },
      ];
    }

    if (activities.length === 0) {
      return [
        {
          id: 'empty-activity',
          time: '—',
          action: isLoadingData ? 'Loading ward activity log...' : 'No nurse activity recorded yet.',
          badgeLabel: 'Audit Log',
          tone: 'info',
        },
      ];
    }

    return activities.slice(0, 3).map((item) => {
      const p = item.patientId ? patientsById.get(item.patientId) : null;
      const bedNum = p?.bedNumber || item.metadata?.bedNumber || null;
      const tone =
        item.action === 'alert_resolved'
          ? 'normal'
          : item.entityType === 'alert'
            ? 'alert'
            : 'info';

      return {
        id: item.id,
        time: formatClockTime(item.occurredAt),
        action: formatActivityActionLabel(item.action) +
          (item.patientCode || p?.patientCode ? ` — ${formatActivityDetails(item, p)}` : ''),
        badgeLabel: bedNum ? `Bed ${bedNum}` : item.entityType === 'user' ? 'System' : 'Ward',
        tone,
      };
    });
  }, [isAuthenticated, activities, isLoadingData, patientsById]);

  return (
    <div id="top" className="landing-page">
      {/* =================================================================
          Top Header & Full-Bleed Realistic Navy Hero
         ================================================================= */}
      <header className="landing-hero">
        <div className="landing-hero__media" aria-hidden="true">
          <img
            src={heroHospitalBedImg}
            alt=""
            className="landing-hero__photo"
          />
          <div className="landing-hero__scrim" />
        </div>

        <div className="landing-container landing-hero__inner">
          <nav className="landing-nav" aria-label="Primary navigation">
            <a
              href="#top"
              className="landing-nav__brand"
              onClick={(e) => {
                e.preventDefault();
                scrollToSection('top');
              }}
            >
              <svg viewBox="0 0 64 58" className="landing-nav__logo-svg" aria-hidden="true">
                <path
                  d="M36 12 C42 9, 49 12, 52 18"
                  fill="none"
                  stroke="#f2b334"
                  strokeWidth="3.2"
                  strokeLinecap="round"
                />
                <path
                  d="M39 5 C48 1, 57 5, 61 14"
                  fill="none"
                  stroke="#f2b334"
                  strokeWidth="3.2"
                  strokeLinecap="round"
                />
                <path
                  d="M27 51 C27 51, 6 38.5, 6 22.5 C6 14.8, 12 9, 19.2 9 C23.3 9, 26.2 11.1, 27.5 13.5 C28.8 11.1, 31.7 9, 35.8 9 C43 9, 49 14.8, 49 22.5 C49 38.5, 28 51, 27 51 Z"
                  fill="none"
                  stroke="#dde7f2"
                  strokeWidth="3.2"
                  strokeLinejoin="round"
                />
                <polyline
                  points="10,27 19,27 22.5,19 26.5,35.5 31,15.5 35,31.5 38,27 45.5,27"
                  fill="none"
                  stroke="#f2b334"
                  strokeWidth="2.8"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
              </svg>
              <div>
                <div className="landing-nav__brand-title">
                  SENTINEL-<span>Ward</span>
                </div>
                <div className="landing-nav__brand-sub">Wireless Vitals Monitoring</div>
              </div>
            </a>

            <div className="landing-nav__links">
              <a
                href="#top"
                className="landing-nav__link landing-nav__link--active"
                onClick={(e) => {
                  e.preventDefault();
                  scrollToSection('top');
                }}
              >
                Home
              </a>
              <a
                href="#live-ward-preview"
                className="landing-nav__link"
                onClick={(e) => {
                  e.preventDefault();
                  scrollToSection('live-ward-preview');
                }}
              >
                Live Ward
              </a>
              <a
                href="#every-bed"
                className="landing-nav__link"
                onClick={(e) => {
                  e.preventDefault();
                  scrollToSection('every-bed');
                }}
              >
                Patients
              </a>
              <a
                href="#patient-history"
                className="landing-nav__link"
                onClick={(e) => {
                  e.preventDefault();
                  scrollToSection('patient-history');
                }}
              >
                Records
              </a>
              <Link to={isAuthenticated ? '/app' : '/login'} className="landing-nav__login-btn">
                <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <circle cx="12" cy="8" r="3.8" />
                  <path d="M5.5 19.5c1.5-3.4 3.8-4.8 6.5-4.8s5 1.4 6.5 4.8" strokeLinecap="round" />
                </svg>
                <span>{isAuthenticated ? 'Dashboard' : 'Login'}</span>
              </Link>
            </div>
          </nav>

          <div className="landing-hero__copy">
            <h1 className="landing-hero__title">
              Wireless Vitals
              <span>Monitoring</span>
            </h1>
            <p className="landing-hero__subtitle">
              Real-time visibility of patient vital signs across every monitored bed.
            </p>

            <div className="landing-hero__actions">
              <button
                type="button"
                className="landing-btn-primary"
                onClick={handlePrimaryEntry}
              >
                <span>Enter Monitoring System</span>
                <span aria-hidden="true">&rarr;</span>
              </button>

              <button
                type="button"
                className="landing-btn-secondary"
                onClick={() => scrollToSection('live-ward-preview')}
              >
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                  <path d="M2 12s3.8-6.2 10-6.2S22 12 22 12s-3.8 6.2-10 6.2S2 12 2 12z" />
                  <circle cx="12" cy="12" r="2.8" />
                </svg>
                <span>View Live Ward</span>
              </button>
            </div>

            <div className="landing-hero__status">
              <span
                className={
                  systemOnline === false
                    ? 'landing-hero__status-dot landing-hero__status-dot--offline'
                    : 'landing-hero__status-dot'
                }
                aria-hidden="true"
              />
              <span>{statusText}</span>
            </div>
          </div>
        </div>

        {/* Sweeping yellow curve & integrated ECG waveform separating hero & cream workspace */}
        <svg
          className="landing-hero__wave"
          viewBox="0 0 1440 132"
          preserveAspectRatio="none"
          aria-hidden="true"
        >
          <path
            d="M0,114 C320,130 680,104 1020,56 C1220,27 1350,8 1440,2 L1440,132 L0,132 Z"
            fill="#f7f0e6"
          />
          <path
            d="M0,106 C320,124 680,98 1020,48 C1220,19 1350,0 1440,0 L1440,14 C1350,21 1220,40 1020,69 C680,114 320,132 0,115 Z"
            fill="#f2b334"
          />
          <polyline
            points="108,84 166,84 174,67 182,98 190,48 198,96 206,84 268,84"
            fill="none"
            stroke="#f2b334"
            strokeWidth="2.5"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
      </header>

      <main className="landing-main">
        {/* =================================================================
            Section 2: Live Ward Preview
           ================================================================= */}
        <section id="live-ward-preview" className="landing-section">
          <div className="landing-container">
            <div className="landing-section__heading-group">
              <span className="landing-section__bar" aria-hidden="true" />
              <div>
                <h2 className="landing-section__title">Live Ward Preview</h2>
                <p className="landing-section__subtitle">
                  Real-time vitals from all connected beds.
                </p>
              </div>
            </div>

            <div className="landing-bed-grid">
              {previewSlots.map((card) => {
                const isAlert = card.badge.tone === 'alert';
                return (
                  <article
                    key={card.key}
                    className={
                      isAlert
                        ? 'landing-bed-card landing-bed-card--alert'
                        : 'landing-bed-card'
                    }
                  >
                    <div className="landing-bed-card__top">
                      <div className="landing-bed-card__name">
                        <BedIcon size={17} />
                        <span>{card.bedLabel}</span>
                      </div>
                      <span className={`landing-pill landing-pill--${card.badge.tone}`}>
                        {card.badge.label}
                      </span>
                    </div>

                    <div className="landing-bed-card__metrics">
                      <div className="landing-bed-card__metric">
                        <HeartIcon
                          size={17}
                          color={isAlert ? '#c8372d' : '#1f3644'}
                        />
                        <div>
                          <div className="landing-bed-card__label">HR</div>
                          <div
                            className={
                              isAlert
                                ? 'landing-bed-card__value landing-bed-card__value--alert'
                                : 'landing-bed-card__value'
                            }
                          >
                            {card.hr} {card.hr !== '—' && <span>BPM</span>}
                          </div>
                        </div>
                      </div>

                      <div className="landing-bed-card__metric">
                        <LungsIcon
                          size={17}
                          color={isAlert ? '#586772' : '#1f3644'}
                        />
                        <div>
                          <div className="landing-bed-card__label">
                            SpO<sub>2</sub>
                          </div>
                          <div
                            className={
                              isAlert
                                ? 'landing-bed-card__value landing-bed-card__value--alert'
                                : 'landing-bed-card__value'
                            }
                          >
                            {card.spo2}
                          </div>
                        </div>
                      </div>
                    </div>

                    <div className="landing-bed-card__wave">
                      {card.waveType === 'none' ? (
                        <svg viewBox="0 0 210 42" className="landing-bed-card__wave-svg" aria-hidden="true">
                          <line
                            x1="6"
                            y1="22"
                            x2="204"
                            y2="22"
                            stroke="#94a3b8"
                            strokeWidth="2"
                            strokeDasharray="6 6"
                            strokeLinecap="round"
                          />
                        </svg>
                      ) : (
                        <svg viewBox="0 0 210 42" className="landing-bed-card__wave-svg" aria-hidden="true">
                          <polyline
                            points={isAlert ? ALERT_ECG_POINTS : NORMAL_ECG_POINTS}
                            fill="none"
                            stroke={isAlert ? '#d9483b' : '#25b864'}
                            strokeWidth="2.1"
                            strokeLinecap="round"
                            strokeLinejoin="round"
                          />
                        </svg>
                      )}
                    </div>
                  </article>
                );
              })}
            </div>
          </div>
        </section>

        {/* =================================================================
            Section 3: Attention Required Banner
           ================================================================= */}
        <section className="landing-section landing-section--tight">
          <div className="landing-container">
            <div className="landing-attention-banner">
              <div className="landing-attention-banner__left">
                <svg viewBox="0 0 40 36" width="40" height="36" fill="none" stroke="#f2b334" strokeWidth="2.5" aria-hidden="true">
                  <path d="M20 3L3 33h34L20 3z" strokeLinejoin="round" />
                  <line x1="20" y1="13" x2="20" y2="23" strokeLinecap="round" />
                  <circle cx="20" cy="28" r="1.4" fill="#f2b334" stroke="none" />
                </svg>
                <span className="landing-attention-banner__divider" aria-hidden="true" />
                <h2 className="landing-attention-banner__title">
                  Attention
                  <span>Required</span>
                </h2>
              </div>

              <div className="landing-attention-banner__items">
                {!isAuthenticated ? (
                  <div className="landing-attention-item">
                    <div className="landing-attention-item__info">
                      <span className="landing-attention-item__bed-icon">
                        <BedIcon size={20} />
                      </span>
                      <div>
                        <div className="landing-attention-item__bed">Protected Ward Alerts</div>
                        <div className="landing-attention-item__detail">
                          Sign in with authorized ward credentials to view and acknowledge active alerts.
                        </div>
                      </div>
                    </div>
                    <button
                      type="button"
                      className="landing-attention-item__ack"
                      onClick={() => navigate('/login')}
                    >
                      Sign In
                    </button>
                  </div>
                ) : alerts.length === 0 ? (
                  <div className="landing-attention-item">
                    <div className="landing-attention-item__info">
                      <span className="landing-attention-item__bed-icon">
                        <BedIcon size={20} />
                      </span>
                      <div>
                        <div className="landing-attention-item__bed">All Monitored Beds Clear</div>
                        <div className="landing-attention-item__detail">
                          No active alarms or stale signals currently require attention.
                        </div>
                      </div>
                    </div>
                    <span className="landing-pill landing-pill--normal">NORMAL</span>
                  </div>
                ) : (
                  alerts.slice(0, 2).map((alert) => {
                    const p = patientsById.get(alert.patientId);
                    const bedLabel = p?.bedNumber ? `Bed ${p.bedNumber}` : alert.patientCode || 'Patient';
                    const isStaleAlert =
                      alert.alertType === 'telemetry_stale' ||
                      alert.alertType === 'telemetry_missing' ||
                      alert.alertType === 'device_offline';

                    return (
                      <div key={alert.id} className="landing-attention-item">
                        <div className="landing-attention-item__info">
                          <span className="landing-attention-item__bed-icon">
                            <BedIcon size={20} />
                          </span>
                          <div>
                            <div className="landing-attention-item__bed">{bedLabel}</div>
                            <div className="landing-attention-item__detail">
                              {alert.message}
                            </div>
                          </div>
                        </div>
                        {isStaleAlert ? (
                          <span className="landing-pill landing-pill--stale">STALE</span>
                        ) : (
                          <button
                            type="button"
                            className="landing-attention-item__ack"
                            disabled={acknowledgingId === alert.id}
                            onClick={() => handleAcknowledgeBannerAlert(alert.id)}
                          >
                            {acknowledgingId === alert.id ? '...' : 'Acknowledge'}
                          </button>
                        )}
                      </div>
                    );
                  })
                )}
              </div>
            </div>
          </div>
        </section>

        {/* =================================================================
            Section 4: Every Bed, One View
           ================================================================= */}
        <section id="every-bed" className="landing-section">
          <div className="landing-container">
            <div className="landing-section__heading-group">
              <span className="landing-section__icon-badge" aria-hidden="true">
                <BedIcon size={22} />
              </span>
              <div>
                <h2 className="landing-section__title">Every Bed, One View</h2>
                <p className="landing-section__subtitle">
                  Current vital signs and connection status of all beds.
                </p>
              </div>
            </div>

            <div className="landing-card landing-table-card">
              <table className="landing-table">
                <thead>
                  <tr>
                    <th>
                      <span className="landing-table__th-inner">
                        <BedIcon size={16} />
                        Bed
                      </span>
                    </th>
                    <th>
                      <span className="landing-table__th-inner">
                        <HeartIcon size={15} color="#dbe6ed" />
                        HR (BPM)
                      </span>
                    </th>
                    <th>
                      <span className="landing-table__th-inner">
                        <LungsIcon size={15} color="#dbe6ed" />
                        SpO<sub>2</sub> (%)
                      </span>
                    </th>
                    <th>
                      <span className="landing-table__th-inner">
                        <svg viewBox="0 0 24 24" width="15" height="15" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                          <polyline points="2 12 7 12 10 5 14 19 17 12 22 12" strokeLinecap="round" strokeLinejoin="round" />
                        </svg>
                        Status
                      </span>
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {!isAuthenticated ? (
                    <tr>
                      <td className="landing-table__bed-cell">
                        <BedIcon size={17} />
                        <span>—</span>
                      </td>
                      <td className="landing-text-bold">—</td>
                      <td className="landing-text-bold">—</td>
                      <td>
                        <span className="landing-pill landing-pill--stale">SIGN IN REQUIRED</span>
                      </td>
                    </tr>
                  ) : bedDisplayList.length === 0 ? (
                    <tr>
                      <td colSpan="4" className="landing-table__empty">
                        No active monitored beds returned by backend.
                      </td>
                    </tr>
                  ) : (
                    bedDisplayList.map(({ patient, badge }) => {
                      const v = patient.latestVital;
                      const isStale = badge.tone === 'stale';
                      const isAlert = badge.tone === 'alert';
                      const hrText =
                        !isStale && v?.heartRate != null ? String(Math.round(v.heartRate)) : '—';
                      const spo2Text =
                        !isStale && v?.spo2 != null ? `${Math.round(v.spo2)}%` : '—';

                      return (
                        <tr
                          key={patient.id}
                          className={isAlert ? 'landing-table__row--alert' : ''}
                        >
                          <td className="landing-table__bed-cell">
                            <BedIcon size={17} />
                            <span>
                              {patient.bedNumber ? `Bed ${patient.bedNumber}` : patient.patientCode}
                            </span>
                          </td>
                          <td
                            className={
                              isAlert
                                ? 'landing-text-danger landing-text-bold'
                                : 'landing-text-bold'
                            }
                          >
                            {hrText}
                          </td>
                          <td className="landing-text-bold">{spo2Text}</td>
                          <td>
                            <span className={`landing-pill landing-pill--${badge.tone}`}>
                              {badge.label}
                            </span>
                          </td>
                        </tr>
                      );
                    })
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </section>

        {/* =================================================================
            Section 5: Patient Trends
           ================================================================= */}
        <section className="landing-section">
          <div className="landing-container">
            <PatientTrendsChart
              bedNumber={focusPatient?.bedNumber || null}
              vitals={trendVitals}
              range={trendRange}
              onRangeChange={setTrendRange}
              isAuthenticated={isAuthenticated}
              isLoading={isLoadingTrends}
            />
          </div>
        </section>

        {/* =================================================================
            Section 6: Patient History
           ================================================================= */}
        <section id="patient-history" className="landing-section">
          <div className="landing-container">
            <div className="landing-section__heading-group">
              <span className="landing-section__icon-badge" aria-hidden="true">
                <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2">
                  <path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7z" />
                </svg>
              </span>
              <div>
                <h2 className="landing-section__title">Patient History</h2>
              </div>
            </div>

            <div className="landing-card landing-history-card">
              <div className="landing-history-card__patient">
                <div className="landing-history-card__patient-row">
                  <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                    <circle cx="12" cy="8" r="3.8" />
                    <path d="M5 19.5c1.5-3.4 4-4.8 7-4.8s5.5 1.4 7 4.8" strokeLinecap="round" />
                  </svg>
                  <strong>
                    {focusPatient ? `Patient ${focusPatient.patientCode}` : 'Patient —'}
                  </strong>
                </div>
                <div className="landing-history-card__patient-row">
                  <BedIcon size={18} />
                  <span>
                    {focusPatient?.bedNumber ? `Bed ${focusPatient.bedNumber}` : 'Bed —'}
                  </span>
                </div>
              </div>

              <div className="landing-history-card__details">
                <div className="landing-history-card__row">
                  <span className="landing-history-card__key">
                    <HeartIcon size={16} color="#5e6b76" />
                    Latest HR
                  </span>
                  <strong>
                    {latestFocusVital?.heartRate != null
                      ? `${Math.round(latestFocusVital.heartRate)} BPM`
                      : '—'}
                  </strong>
                </div>
                <div className="landing-history-card__row">
                  <span className="landing-history-card__key">
                    <LungsIcon size={16} color="#5e6b76" />
                    Latest SpO<sub>2</sub>
                  </span>
                  <strong>
                    {latestFocusVital?.spo2 != null
                      ? `${Math.round(latestFocusVital.spo2)}%`
                      : '—'}
                  </strong>
                </div>
                <div className="landing-history-card__row">
                  <span className="landing-history-card__key">
                    <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="#5e6b76" strokeWidth="1.9" aria-hidden="true">
                      <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" />
                      <path d="M13.73 21a2 2 0 0 1-3.46 0" />
                    </svg>
                    Last Alert
                  </span>
                  <strong className={focusLastAlert ? 'landing-text-danger' : ''}>
                    {focusLastAlert ? focusLastAlert.message : '—'}
                  </strong>
                </div>
                <div className="landing-history-card__row">
                  <span className="landing-history-card__key">
                    <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="#5e6b76" strokeWidth="1.9" aria-hidden="true">
                      <circle cx="12" cy="12" r="9" />
                      <polyline points="12 7 12 12 15.5 14" strokeLinecap="round" />
                    </svg>
                    Last Updated
                  </span>
                  <strong>
                    {latestFocusVital?.recordedAt
                      ? formatRelativeTime(latestFocusVital.recordedAt, nowMs)
                      : '—'}
                  </strong>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* =================================================================
            Section 7: Nurse Activity
           ================================================================= */}
        <section className="landing-section">
          <div className="landing-container">
            <div className="landing-section__heading-group">
              <span className="landing-section__icon-badge" aria-hidden="true">
                <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="2">
                  <rect x="5" y="4" width="14" height="17" rx="2" />
                  <path d="M9 4.5h6v2.5H9z" />
                  <line x1="9" y1="11" x2="15" y2="11" strokeLinecap="round" />
                  <line x1="9" y1="15" x2="13.5" y2="15" strokeLinecap="round" />
                </svg>
              </span>
              <div>
                <h2 className="landing-section__title">Nurse Activity</h2>
                <p className="landing-section__subtitle">Timeline of key actions in the ward.</p>
              </div>
            </div>

            <div className="landing-timeline">
              {timelineItems.map((item) => (
                <div key={item.id} className="landing-timeline__item">
                  <span className="landing-timeline__dot" aria-hidden="true" />
                  <div className="landing-timeline__card">
                    <span className="landing-timeline__time">{item.time}</span>
                    <span className="landing-timeline__action">{item.action}</span>
                    <span className={`landing-timeline__bed landing-timeline__bed--${item.tone}`}>
                      <BedIcon size={15} />
                      <span>{item.badgeLabel}</span>
                    </span>
                  </div>
                </div>
              ))}
            </div>
          </div>
        </section>
      </main>

      {/* =================================================================
          Section 8: Bottom Curved CTA Footer
         ================================================================= */}
      <footer className="landing-footer">
        <svg
          className="landing-footer__top-wave"
          viewBox="0 0 1440 100"
          preserveAspectRatio="none"
          aria-hidden="true"
        >
          <path
            d="M0,45 C420,105 980,85 1440,0 L1440,100 L0,100 Z"
            fill="#0d243a"
          />
          <path
            d="M0,36 C420,96 980,76 1440,0 L1440,14 C980,88 420,108 0,48 Z"
            fill="#f2b334"
          />
        </svg>

        <div className="landing-container landing-footer__content">
          <div className="landing-footer__tagline">
            <svg viewBox="0 0 56 50" width="44" height="40" aria-hidden="true">
              <path
                d="M28 45 C28 45, 5 32.5, 5 17.5 C5 10.5, 10.5 5, 17.2 5 C21.2 5, 24.4 7, 28 11 C31.6 7, 34.8 5, 38.8 5 C45.5 5, 51 10.5, 51 17.5 C51 32.5, 28 45, 28 45 Z"
                fill="none"
                stroke="#f2b334"
                strokeWidth="3"
                strokeLinejoin="round"
              />
              <polyline
                points="10,23 19,23 22.5,15 26.5,31 31,12 35,27 38,23 46,23"
                fill="none"
                stroke="#f2b334"
                strokeWidth="2.6"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </svg>
            <p className="landing-footer__headline">
              Monitor. <span>Respond.</span> Record.
            </p>
          </div>

          <button
            type="button"
            className="landing-btn-primary landing-btn-primary--footer"
            onClick={handlePrimaryEntry}
          >
            <span>Enter Monitoring System</span>
            <span aria-hidden="true">&rarr;</span>
          </button>
        </div>

        <svg
          className="landing-footer__bottom-wave"
          viewBox="0 0 1440 44"
          preserveAspectRatio="none"
          aria-hidden="true"
        >
          <path
            d="M0,6 C360,26 840,42 1440,18 L1440,30 C840,48 360,34 0,14 Z"
            fill="#f2b334"
          />
        </svg>
      </footer>
    </div>
  );
}
