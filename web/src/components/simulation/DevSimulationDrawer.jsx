import { useLocation } from 'react-router-dom';
import { env } from '../../config/env.js';
import { useAuth } from '../../hooks/useAuth.jsx';
import { useDevSimulation } from '../../hooks/useDevSimulation.jsx';

export function DevSimTopbarButton() {
  const { enabled, drawerOpen, setDrawerOpen, isRunning } = useDevSimulation();
  if (!import.meta.env.DEV || !enabled) return null;

  return (
    <button
      type="button"
      className={
        isRunning
          ? 'dash-topbar__devsim-btn dash-topbar__devsim-btn--active'
          : drawerOpen
            ? 'dash-topbar__devsim-btn dash-topbar__devsim-btn--open'
            : 'dash-topbar__devsim-btn'
      }
      onClick={() => setDrawerOpen((prev) => !prev)}
      aria-expanded={drawerOpen}
      title="Development-only DEMO / SIMULATION MODE workbench"
    >
      <span className="dash-topbar__devsim-dot" aria-hidden="true" />
      <span>{isRunning ? 'DEV SIM ACTIVE' : 'DEV SIM'}</span>
    </button>
  );
}

export function DevSimulationDrawer() {
  const { isAuthenticated } = useAuth();
  const location = useLocation();
  const {
    enabled,
    drawerOpen,
    setDrawerOpen,
    patients,
    selectedPatientId,
    setSelectedPatientId,
    activeSimulation,
    lastResultSummary,
    busy,
    error,
    initializeDemoPatients,
    runScenario,
    runMultipleAlarmTest,
    restoreNormal,
    stopSimulation,
    cleanUpSimulation,
  } = useDevSimulation();

  if (!import.meta.env.DEV || !enabled || !isAuthenticated) return null;
  if (location.pathname === '/' || location.pathname === '/login') return null;

  if (!drawerOpen) {
    return null;
  }

  const selectedPatient = patients.find((p) => String(p.id) === String(selectedPatientId)) || null;

  return (
    <section
      className="devsim-drawer"
      aria-label="Development telemetry simulator"
    >
      <div className="devsim-drawer__header">
        <div>
          <span className="devsim-drawer__badge">DEV ONLY</span>
          <h3 className="devsim-drawer__title">DEMO / SIMULATION MODE</h3>
        </div>
        <button
          type="button"
          className="devsim-drawer__close"
          onClick={() => setDrawerOpen(false)}
          aria-label="Minimize simulation drawer"
          title="Hide panel (simulation continues running)"
        >
          &minus;
        </button>
      </div>

      <p className="devsim-drawer__subtitle">
        Sends real simulated telemetry to <code>{env.apiBaseUrl}/api/dev/simulation/*</code> &rarr; <code>ingestTelemetry</code> &rarr; clinical thresholds &rarr; WebSocket &rarr; global alarm system.
      </p>

      {error && (
        <div className="devsim-drawer__error" role="alert">
          {error}
        </div>
      )}

      {/* Patient Selection */}
      <div className="devsim-drawer__section">
        <div className="devsim-drawer__label-row">
          <label htmlFor="devsim-patient-select" className="devsim-drawer__label">
            Target Patient
          </label>
          <button
            type="button"
            className="devsim-btn-link"
            onClick={initializeDemoPatients}
            disabled={busy}
          >
            + Ensure Sim Patients (B-01..B-03)
          </button>
        </div>

        <select
          id="devsim-patient-select"
          className="devsim-select"
          value={selectedPatientId}
          onChange={(e) => setSelectedPatientId(e.target.value)}
          disabled={busy}
        >
          {patients.length === 0 ? (
            <option value="">Click scenario or Ensure Sim Patients (Rahul, Priya, Amit)</option>
          ) : (
            patients.map((p) => (
              <option key={p.id} value={String(p.id)}>
                {p.fullName} — Bed {p.bedNumber || '—'} ({p.patientCode})
              </option>
            ))
          )}
        </select>
      </div>

      {/* Live Status Card */}
      <div className="devsim-status-card" aria-live="polite">
        {activeSimulation ? (
          <>
            <div className="devsim-status-card__top">
              <strong className="devsim-status-card__badge">SIMULATION ACTIVE</strong>
              <span>{activeSimulation.isSending ? 'Sending telemetry...' : 'Snapshot sent'}</span>
            </div>
            <div className="devsim-status-card__line">
              <strong>Patient:</strong> {activeSimulation.patientName} &bull;{' '}
              <strong>Bed:</strong> {activeSimulation.bedNumber}
            </div>
            <div className="devsim-status-card__line">
              <strong>Scenario:</strong> {activeSimulation.scenarioTitle}
            </div>
            <div className="devsim-status-card__metrics">
              <span>HR: {activeSimulation.heartRate} BPM</span>
              <span>SpO₂: {activeSimulation.spo2}{typeof activeSimulation.spo2 === 'number' ? '%' : ''}</span>
            </div>
            {activeSimulation.pausedReason && (
              <div className="devsim-status-card__note">{activeSimulation.pausedReason}</div>
            )}
          </>
        ) : (
          <div className="devsim-status-card__idle">
            <strong>IDLE</strong> —{' '}
            {selectedPatient
              ? `Ready for ${selectedPatient.fullName} (Bed ${selectedPatient.bedNumber || '—'})`
              : 'Select any scenario below to initialize SIM-P-101..103 & start'}
          </div>
        )}
      </div>

      {/* Scenario Controls */}
      <div className="devsim-drawer__section">
        <div className="devsim-drawer__label">Simulation Scenarios</div>
        <div className="devsim-actions-grid">
          <button
            type="button"
            className="devsim-btn devsim-btn--normal"
            disabled={busy}
            onClick={() => runScenario('normal')}
          >
            Normal Vitals
          </button>
          <button
            type="button"
            className="devsim-btn devsim-btn--critical"
            disabled={busy}
            onClick={() => runScenario('critical_high_hr')}
          >
            Critical: High HR
          </button>
          <button
            type="button"
            className="devsim-btn devsim-btn--critical"
            disabled={busy}
            onClick={() => runScenario('critical_low_hr')}
          >
            Critical: Low HR
          </button>
          <button
            type="button"
            className="devsim-btn devsim-btn--critical"
            disabled={busy}
            onClick={() => runScenario('critical_low_spo2')}
          >
            Critical: Low SpO₂
          </button>
          <button
            type="button"
            className="devsim-btn devsim-btn--warning"
            disabled={busy}
            onClick={() => runScenario('warning_stale')}
          >
            Warning: Stale Telemetry
          </button>
          <button
            type="button"
            className="devsim-btn devsim-btn--restore"
            disabled={busy}
            onClick={restoreNormal}
          >
            Restore Normal
          </button>
        </div>

        <button
          type="button"
          className="devsim-btn devsim-btn--multi"
          disabled={busy}
          onClick={runMultipleAlarmTest}
        >
          Multiple Alarm Test (2 Critical + 1 Warning)
        </button>

        <div className="devsim-footer-actions">
          <button
            type="button"
            className="devsim-btn devsim-btn--stop"
            disabled={busy || !activeSimulation}
            onClick={stopSimulation}
          >
            Stop Simulation
          </button>
          <button
            type="button"
            className="devsim-btn devsim-btn--cleanup"
            disabled={busy}
            onClick={cleanUpSimulation}
          >
            Clean Up Sim Data
          </button>
        </div>
      </div>

      {lastResultSummary && (
        <div className="devsim-drawer__result">{lastResultSummary}</div>
      )}
    </section>
  );
}
