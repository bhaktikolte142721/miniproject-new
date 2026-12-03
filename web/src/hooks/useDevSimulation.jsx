import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useRef,
  useState,
} from 'react';
import { env } from '../config/env.js';
import {
  cleanupDevSimulationData,
  fetchDevSimulationStatus,
  IS_DEV_SIMULATION_ENABLED,
  sendDevSimulatedTelemetry,
  setupDevSimulationPatients,
  SIMULATION_SCENARIOS,
} from '../services/devSimulationService.js';
import { fetchActivePatients } from '../services/wardService.js';
import { useAlarms } from './useAlarms.jsx';
import { useAuth } from './useAuth.jsx';

const DevSimulationContext = createContext({
  enabled: false,
  drawerOpen: false,
  setDrawerOpen: () => {},
  isRunning: false,
});

export function DevSimulationProvider({ children }) {
  const { isAuthenticated } = useAuth();
  const { refreshAlarms } = useAlarms();

  const [drawerOpen, setDrawerOpen] = useState(false);
  const [patients, setPatients] = useState([]);
  const [selectedPatientId, setSelectedPatientId] = useState('');
  const [activeSimulation, setActiveSimulation] = useState(null);
  const [lastResultSummary, setLastResultSummary] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const timerRef = useRef(null);
  const runIdRef = useRef(0);

  const clearSimTimer = useCallback(() => {
    if (timerRef.current) {
      window.clearInterval(timerRef.current);
      timerRef.current = null;
    }
  }, []);

  const stopSimulation = useCallback(() => {
    runIdRef.current += 1;
    clearSimTimer();
    setActiveSimulation((prev) =>
      prev
        ? {
            ...prev,
            isSending: false,
            stopped: true,
          }
        : null
    );
    setActiveSimulation(null);
  }, [clearSimTimer]);

  const loadPatientsList = useCallback(async () => {
    if (!IS_DEV_SIMULATION_ENABLED || !isAuthenticated) return [];
    let statusRes = null;
    try {
      statusRes = await fetchDevSimulationStatus();
      setError('');
    } catch (err) {
      if (err?.status === 404 || err?.status === 403) {
        setError(
          `Simulation API unavailable at ${env.apiBaseUrl} (${err.message}). Restart Vite dev server so it uses local backend http://127.0.0.1:3000 with NODE_ENV=development.`
        );
      } else {
        setError(err?.message || `Unable to reach simulation API at ${env.apiBaseUrl}.`);
      }
    }

    const activeRes = await fetchActivePatients(100).catch(() => ({ patients: [] }));
    const simFromStatus = statusRes?.simPatients || [];
    const simFromActive = (activeRes?.patients || []).filter((p) =>
      p.patientCode?.startsWith('SIM-P-')
    );
    const list = simFromStatus.length > 0 ? simFromStatus : simFromActive;
    setPatients(list);
    setSelectedPatientId((prev) => {
      if (prev && list.some((p) => String(p.id) === String(prev))) return prev;
      const defaultSim = list.find((p) => p.patientCode === 'SIM-P-101') || list[0];
      return defaultSim ? String(defaultSim.id) : '';
    });
    return list;
  }, [isAuthenticated]);

  useEffect(() => {
    if (!IS_DEV_SIMULATION_ENABLED || !isAuthenticated) {
      stopSimulation();
      setDrawerOpen(false);
      setPatients([]);
      setSelectedPatientId('');
      setError('');
      setLastResultSummary('');
      return undefined;
    }
    return () => {
      clearSimTimer();
    };
  }, [isAuthenticated, stopSimulation, clearSimTimer]);

  useEffect(() => {
    if (drawerOpen && isAuthenticated && IS_DEV_SIMULATION_ENABLED) {
      loadPatientsList();
    }
  }, [drawerOpen, isAuthenticated, loadPatientsList]);

  const ensureSimPatients = useCallback(async () => {
    const setupRes = await setupDevSimulationPatients();
    const [list] = await Promise.all([loadPatientsList(), refreshAlarms()]);
    window.dispatchEvent(new CustomEvent('sentinel:ward-sync'));
    const simList = setupRes?.patients || list.filter((p) => p.patientCode?.startsWith('SIM-P-'));
    return { simList, allPatients: list.length > 0 ? list : simList };
  }, [loadPatientsList, refreshAlarms]);

  const resolveSelectedOrDefaultPatient = useCallback(async () => {
    let currentList = patients;
    if (!currentList.length) {
      const { simList, allPatients } = await ensureSimPatients();
      currentList = allPatients;
      const firstSim = simList[0] || allPatients[0];
      if (firstSim) {
        setSelectedPatientId(String(firstSim.id));
        return firstSim;
      }
    }
    const found = currentList.find((p) => String(p.id) === String(selectedPatientId));
    if (found) return found;
    const { simList, allPatients } = await ensureSimPatients();
    const fallback = simList[0] || allPatients[0];
    if (fallback) setSelectedPatientId(String(fallback.id));
    return fallback;
  }, [patients, selectedPatientId, ensureSimPatients]);

  const dispatchScenarioPacket = useCallback(async (patient, scenario) => {
    const recordedAt = scenario.staleOffsetMs
      ? new Date(Date.now() - scenario.staleOffsetMs).toISOString()
      : new Date().toISOString();

    const res = await sendDevSimulatedTelemetry({
      patientId: patient.id,
      patientCode: patient.patientCode,
      heartRate: scenario.heartRate,
      spo2: scenario.spo2,
      telemetryStatus: scenario.telemetryStatus,
      recordedAt,
    });

    const clinical = res?.vital?.clinicalStatus || 'unknown';
    const triggeredCount = res?.triggeredAlerts?.length || 0;
    const activeCount = res?.activeAlerts?.length || 0;
    setLastResultSummary(
      `Ingested for ${patient.fullName} -> clinicalStatus=${clinical}, triggered=${triggeredCount}, active=${activeCount}`
    );
    return res;
  }, []);

  const runScenario = useCallback(
    async (scenarioId) => {
      if (!IS_DEV_SIMULATION_ENABLED) return;
      const scenario = SIMULATION_SCENARIOS[scenarioId];
      if (!scenario) return;

      setError('');
      setBusy(true);
      clearSimTimer();
      const myRunId = ++runIdRef.current;

      try {
        const patient = await resolveSelectedOrDefaultPatient();
        if (!patient) {
          throw new Error('No simulation patient available.');
        }

        await dispatchScenarioPacket(patient, scenario);
        if (myRunId !== runIdRef.current) return;

        setActiveSimulation({
          mode: 'single',
          patientId: patient.id,
          patientName: patient.fullName,
          patientCode: patient.patientCode,
          bedNumber: patient.bedNumber || '—',
          scenarioId: scenario.id,
          scenarioTitle: scenario.title,
          heartRate: scenario.heartRate,
          spo2: scenario.spo2,
          isStale: scenario.id === 'warning_stale',
          isSending: scenario.repeatIntervalMs > 0,
          pausedReason: '',
        });

        if (scenario.repeatIntervalMs > 0) {
          timerRef.current = window.setInterval(async () => {
            if (myRunId !== runIdRef.current) return;
            try {
              await dispatchScenarioPacket(patient, scenario);
            } catch {
              // Transient error handled on next tick
            }
          }, scenario.repeatIntervalMs);
        }
      } catch (err) {
        setError(err?.message || 'Failed to send simulated telemetry.');
      } finally {
        setBusy(false);
      }
    },
    [clearSimTimer, resolveSelectedOrDefaultPatient, dispatchScenarioPacket]
  );

  const runMultipleAlarmTest = useCallback(async () => {
    if (!IS_DEV_SIMULATION_ENABLED) return;
    setError('');
    setBusy(true);
    clearSimTimer();
    const myRunId = ++runIdRef.current;

    try {
      const { simList } = await ensureSimPatients();
      const patA = simList.find((p) => p.patientCode === 'SIM-P-101') || simList[0];
      const patB = simList.find((p) => p.patientCode === 'SIM-P-102') || simList[1];
      const patC = simList.find((p) => p.patientCode === 'SIM-P-103') || simList[2];

      if (!patA || !patB || !patC) {
        throw new Error('Expected 3 simulation patients (Rahul, Priya, Amit).');
      }

      // Patient A: Low SpO2 (87%) -> Critical
      await dispatchScenarioPacket(patA, SIMULATION_SCENARIOS.critical_low_spo2);
      // Patient B: High HR (125 bpm) -> Critical
      await dispatchScenarioPacket(patB, SIMULATION_SCENARIOS.critical_high_hr);
      // Patient C: Stale telemetry (>30s) -> Warning
      await dispatchScenarioPacket(patC, SIMULATION_SCENARIOS.warning_stale);

      if (myRunId !== runIdRef.current) return;

      setActiveSimulation({
        mode: 'multi',
        patientId: null,
        patientName: `${patA.fullName}, ${patB.fullName}, ${patC.fullName}`,
        patientCode: 'SIM-P-101..103',
        bedNumber: 'B-01, B-02, B-03',
        scenarioId: 'multiple_alarm_test',
        scenarioTitle: 'Multiple Alarm Test (2 Critical + 1 Warning)',
        heartRate: '125 / 78',
        spo2: '87% / Stale',
        isStale: false,
        isSending: false,
        pausedReason:
          'Patient A (SpO₂ 87% Critical), Patient B (HR 125 Critical), Patient C (Stale >30s Warning) dispatched.',
      });
    } catch (err) {
      setError(err?.message || 'Failed to run Multiple Alarm Test.');
    } finally {
      setBusy(false);
    }
  }, [clearSimTimer, ensureSimPatients, dispatchScenarioPacket]);

  const restoreNormal = useCallback(async () => {
    if (!IS_DEV_SIMULATION_ENABLED) return;
    setError('');
    setBusy(true);
    clearSimTimer();
    const myRunId = ++runIdRef.current;

    try {
      const normalScenario = SIMULATION_SCENARIOS.normal;
      if (activeSimulation?.mode === 'multi') {
        const simOnly = patients.filter((p) => p.patientCode?.startsWith('SIM-P-'));
        for (const p of simOnly) {
          await dispatchScenarioPacket(p, normalScenario);
        }
        if (myRunId !== runIdRef.current) return;
        setActiveSimulation({
          mode: 'multi',
          patientId: null,
          patientName: 'All Sim Patients',
          patientCode: 'SIM-P-101..103',
          bedNumber: 'B-01..B-03',
          scenarioId: 'normal',
          scenarioTitle: 'Restored Normal Vitals (Ready to Resolve)',
          heartRate: 72,
          spo2: 98,
          isStale: false,
          isSending: false,
          pausedReason: 'Clinical vitals restored to HR 72 / SpO₂ 98%. Acknowledged alerts can now be resolved.',
        });
      } else {
        await runScenario('normal');
      }
    } catch (err) {
      setError(err?.message || 'Unable to restore normal telemetry.');
    } finally {
      setBusy(false);
    }
  }, [clearSimTimer, activeSimulation?.mode, patients, dispatchScenarioPacket, runScenario]);

  const initializeDemoPatients = useCallback(async () => {
    if (!IS_DEV_SIMULATION_ENABLED) return;
    setError('');
    setBusy(true);
    try {
      await ensureSimPatients();
      setLastResultSummary('Simulation patients ready: Rahul Sharma (B-01), Priya Patil (B-02), Amit Shah (B-03).');
    } catch (err) {
      setError(err?.message || 'Unable to initialize simulation patients.');
    } finally {
      setBusy(false);
    }
  }, [ensureSimPatients]);

  const cleanUpSimulation = useCallback(async () => {
    if (!IS_DEV_SIMULATION_ENABLED) return;
    setError('');
    setBusy(true);
    stopSimulation();
    try {
      const summary = await cleanupDevSimulationData();
      await Promise.all([loadPatientsList(), refreshAlarms()]);
      window.dispatchEvent(new CustomEvent('sentinel:ward-sync'));
      setLastResultSummary(
        `Cleaned up SIM data (${summary.removedPatients} patients, ${summary.removedAlerts} alerts, ${summary.removedVitals} vitals).`
      );
    } catch (err) {
      setError(err?.message || 'Failed to clean up simulation data.');
    } finally {
      setBusy(false);
    }
  }, [stopSimulation, loadPatientsList, refreshAlarms]);

  const value = {
    enabled: IS_DEV_SIMULATION_ENABLED,
    drawerOpen,
    setDrawerOpen,
    patients,
    selectedPatientId,
    setSelectedPatientId,
    activeSimulation,
    isRunning: Boolean(activeSimulation),
    lastResultSummary,
    busy,
    error,
    initializeDemoPatients,
    runScenario,
    runMultipleAlarmTest,
    restoreNormal,
    stopSimulation,
    cleanUpSimulation,
  };

  return (
    <DevSimulationContext.Provider value={value}>
      {children}
    </DevSimulationContext.Provider>
  );
}

export function useDevSimulation() {
  return useContext(DevSimulationContext);
}
