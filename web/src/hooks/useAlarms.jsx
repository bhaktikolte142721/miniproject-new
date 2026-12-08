import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import { alarmAudio } from '../services/alarmAudio.js';
import {
  DEFAULT_ALARM_PREFERENCES,
  loadAlarmPreferences,
  saveAlarmPreferences,
} from '../services/alarmPreferences.js';
import {
  acknowledgeAlarmViaApi,
  resolveAlarmViaApi,
  sortAlarmsByClinicalPriority,
} from '../services/alarmService.js';
import { connectWardRealtime } from '../services/realtimeClient.js';
import { fetchActivePatients, fetchAllAlerts } from '../services/wardService.js';
import { useAuth } from './useAuth.jsx';

const AlarmContext = createContext(null);

export function AlarmProvider({ children }) {
  const { isAuthenticated, isInitializing } = useAuth();

  const [alerts, setAlerts] = useState([]);
  const [patients, setPatients] = useState([]);
  const [wsStatus, setWsStatus] = useState('disconnected');
  const [acknowledgingId, setAcknowledgingId] = useState(null);
  const [resolvingId, setResolvingId] = useState(null);
  const [actionError, setActionError] = useState('');

  const [preferences, setPreferences] = useState(() => loadAlarmPreferences());
  const [preferencesModalOpen, setPreferencesModalOpen] = useState(false);
  const [testAlarm, setTestAlarm] = useState(null);
  const [audioBlocked, setAudioBlocked] = useState(false);
  const [audioError, setAudioError] = useState('');
  const prevWsStatusRef = useRef('disconnected');

  useEffect(() => {
    const unsubBlocked = alarmAudio.subscribeBlockedState(setAudioBlocked);
    const unsubError = alarmAudio.subscribeErrorState(setAudioError);
    return () => {
      unsubBlocked();
      unsubError();
    };
  }, []);

  const syncInitialAlarmState = useCallback(async () => {
    if (!isAuthenticated) return;
    try {
      const [alertsRes, patientsRes] = await Promise.all([
        fetchAllAlerts(200).catch(() => ({ alerts: [] })),
        fetchActivePatients(100).catch(() => ({ patients: [] })),
      ]);
      setAlerts(alertsRes?.alerts || []);
      setPatients(patientsRes?.patients || []);
    } catch {
      // Handled silently; pages show specific load errors if unreachable
    }
  }, [isAuthenticated]);

  useEffect(() => {
    if (isInitializing) return undefined;

    if (!isAuthenticated) {
      setAlerts([]);
      setPatients([]);
      setTestAlarm(null);
      setPreferencesModalOpen(false);
      setWsStatus('disconnected');
      alarmAudio.unbindPassiveAutoUnlock();
      alarmAudio.stopAll({ reason: 'logged_out' });
      return undefined;
    }

    alarmAudio.bindPassiveAutoUnlock();
    syncInitialAlarmState();

    const disconnect = connectWardRealtime({
      onStatusChange: (nextStatus) => {
        const previous = prevWsStatusRef.current;
        prevWsStatusRef.current = nextStatus;
        setWsStatus(nextStatus);
        if (
          nextStatus === 'connected' &&
          (previous === 'reconnecting' || previous === 'disconnected')
        ) {
          syncInitialAlarmState();
        }
      },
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

    return () => {
      disconnect();
      alarmAudio.unbindPassiveAutoUnlock();
      alarmAudio.stopAll({ reason: 'provider_unmount' });
    };
  }, [isAuthenticated, isInitializing, syncInitialAlarmState]);

  const patientsById = useMemo(() => {
    const map = new Map();
    for (const p of patients) {
      map.set(p.id, p);
    }
    return map;
  }, [patients]);

  const activeAlarms = useMemo(() => {
    return sortAlarmsByClinicalPriority(alerts.filter((a) => a.status === 'active'));
  }, [alerts]);

  const activeCriticalAlarms = useMemo(
    () => activeAlarms.filter((a) => a.severity === 'critical'),
    [activeAlarms]
  );

  const activeWarningAlarms = useMemo(
    () => activeAlarms.filter((a) => a.severity !== 'critical'),
    [activeAlarms]
  );

  const primaryCriticalId = activeCriticalAlarms[0]?.id ?? null;
  const primaryWarningId = activeWarningAlarms[0]?.id ?? null;
  const lastAudioMetaRef = useRef({ alarmId: null, lifecycleState: null });

  // Single-channel alarm sound synchronization
  useEffect(() => {
    if (!isAuthenticated || !preferences.soundEnabled) {
      alarmAudio.stopAll({
        alarmId: lastAudioMetaRef.current.alarmId,
        lifecycleState: lastAudioMetaRef.current.lifecycleState,
        reason: !isAuthenticated ? 'unauthenticated' : 'sound_disabled',
      });
      lastAudioMetaRef.current = { alarmId: null, lifecycleState: null };
      return;
    }

    if (testAlarm?.severity === 'critical' || activeCriticalAlarms.length > 0) {
      const alarmId = testAlarm?.severity === 'critical' ? testAlarm.id : primaryCriticalId;
      const lifecycleState = testAlarm?.severity === 'critical' ? 'test' : 'active';
      lastAudioMetaRef.current = { alarmId, lifecycleState };
      alarmAudio.startAlarmChannel({
        mode: 'critical',
        patternId: preferences.criticalSound,
        volume: preferences.volume,
        alarmId,
        lifecycleState,
      });
      return;
    }

    if (testAlarm?.severity === 'warning' || activeWarningAlarms.length > 0) {
      const alarmId = testAlarm?.severity === 'warning' ? testAlarm.id : primaryWarningId;
      const lifecycleState = testAlarm?.severity === 'warning' ? 'test' : 'active';
      lastAudioMetaRef.current = { alarmId, lifecycleState };
      alarmAudio.startAlarmChannel({
        mode: 'warning',
        patternId: preferences.warningSound,
        volume: preferences.volume,
        alarmId,
        lifecycleState,
      });
      return;
    }

    alarmAudio.stopAll({
      alarmId: lastAudioMetaRef.current.alarmId,
      lifecycleState: 'cleared',
      reason: 'no_active_alarms',
    });
    lastAudioMetaRef.current = { alarmId: null, lifecycleState: null };
  }, [
    isAuthenticated,
    preferences.soundEnabled,
    preferences.criticalSound,
    preferences.warningSound,
    preferences.volume,
    activeCriticalAlarms.length,
    activeWarningAlarms.length,
    primaryCriticalId,
    primaryWarningId,
    testAlarm,
  ]);

  const updatePreferences = useCallback((partial) => {
    alarmAudio.unlockAudio();
    setPreferences((prev) => saveAlarmPreferences({ ...prev, ...partial }));
  }, []);

  const resetPreferences = useCallback(() => {
    alarmAudio.unlockAudio();
    setPreferences(saveAlarmPreferences({ ...DEFAULT_ALARM_PREFERENCES }));
  }, []);

  const acknowledgeAlarm = useCallback(async (alertId, note = null) => {
    setActionError('');
    setAcknowledgingId(alertId);
    alarmAudio.unlockAudio();
    try {
      const res = await acknowledgeAlarmViaApi(alertId, note);
      if (res?.alert) {
        setAlerts((prev) => prev.map((a) => (a.id === res.alert.id ? res.alert : a)));
      }
      return res?.alert || null;
    } catch (err) {
      setActionError(err.message || 'Unable to acknowledge alert.');
      throw err;
    } finally {
      setAcknowledgingId(null);
    }
  }, []);

  const resolveAlarm = useCallback(async (alertId, note = null) => {
    setActionError('');
    setResolvingId(alertId);
    alarmAudio.unlockAudio();
    try {
      const res = await resolveAlarmViaApi(alertId, note);
      if (res?.alert) {
        setAlerts((prev) => prev.map((a) => (a.id === res.alert.id ? res.alert : a)));
      }
      return res?.alert || null;
    } catch (err) {
      setActionError(err.message || 'Unable to resolve alert.');
      throw err;
    } finally {
      setResolvingId(null);
    }
  }, []);

  const triggerTestAlarm = useCallback((severity = 'critical') => {
    alarmAudio.unlockAudio();
    const isCritical = severity === 'critical';
    setTestAlarm({
      id: isCritical ? 'test-critical-alarm' : 'test-warning-alarm',
      isTest: true,
      severity: isCritical ? 'critical' : 'warning',
      alertType: isCritical ? 'spo2_low' : 'telemetry_stale',
      patientId: null,
      patientName: 'Test Simulation',
      patientCode: 'TEST',
      bedNumber: 'SIM',
      ward: 'Alarm Audio Check',
      message: isCritical
        ? 'TEST CRITICAL ALARM — Simulated critical SpO₂ / HR alarm (no database alert created)'
        : 'TEST WARNING ALARM — Simulated stale telemetry warning (no database alert created)',
      triggeredAt: new Date().toISOString(),
      status: 'active',
    });
  }, []);

  const stopTestAlarm = useCallback(() => {
    setTestAlarm(null);
  }, []);

  const unlockAudio = useCallback(() => {
    return alarmAudio.unlockAudio();
  }, []);

  const value = {
    alerts,
    activeAlarms,
    activeCriticalAlarms,
    activeWarningAlarms,
    patientsById,
    wsStatus,
    acknowledgingId,
    resolvingId,
    actionError,
    clearActionError: () => setActionError(''),
    acknowledgeAlarm,
    resolveAlarm,
    refreshAlarms: syncInitialAlarmState,
    preferences,
    updatePreferences,
    resetPreferences,
    preferencesModalOpen,
    setPreferencesModalOpen,
    testAlarm,
    triggerTestAlarm,
    stopTestAlarm,
    audioBlocked,
    audioError,
    unlockAudio,
  };

  return <AlarmContext.Provider value={value}>{children}</AlarmContext.Provider>;
}

export function useAlarms() {
  const ctx = useContext(AlarmContext);
  if (!ctx) {
    throw new Error('useAlarms must be used within an AlarmProvider');
  }
  return ctx;
}
