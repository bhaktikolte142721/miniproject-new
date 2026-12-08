import { useEffect, useState } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { useAlarms } from '../../hooks/useAlarms.jsx';
import { useAuth } from '../../hooks/useAuth.jsx';
import { extractAlarmVitalSummary, formatAlarmTitle } from '../../services/alarmService.js';
import { formatRelativeTime } from '../../utils/wardStatus.js';

export function GlobalAlarmOverlay() {
  const { isAuthenticated } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const {
    activeAlarms,
    activeCriticalAlarms,
    activeWarningAlarms,
    patientsById,
    wsStatus,
    acknowledgingId,
    actionError,
    clearActionError,
    acknowledgeAlarm,
    testAlarm,
    stopTestAlarm,
    audioBlocked,
    unlockAudio,
    preferences,
  } = useAlarms();

  const [selectedIndex, setSelectedIndex] = useState(0);
  const [warningMinimized, setWarningMinimized] = useState(false);

  // Never allow minimizing when any critical alarm or test alarm is present
  const hasCriticalOrTest = Boolean(testAlarm) || activeCriticalAlarms.length > 0;

  useEffect(() => {
    if (hasCriticalOrTest) {
      setWarningMinimized(false);
    }
  }, [hasCriticalOrTest]);

  useEffect(() => {
    if (selectedIndex >= activeAlarms.length && activeAlarms.length > 0) {
      setSelectedIndex(0);
    }
  }, [selectedIndex, activeAlarms.length]);

  if (!isAuthenticated) return null;

  const isPublicRoute = location.pathname === '/' || location.pathname === '/login';
  if (isPublicRoute) return null;

  const isConnectionLost = wsStatus === 'reconnecting' || wsStatus === 'disconnected';
  const connectionNotice = isConnectionLost ? (
    <div className="global-ws-banner" role="alert" aria-live="assertive">
      <span aria-hidden="true">⚠</span>
      <span>
        {wsStatus === 'reconnecting'
          ? 'Live stream disconnected — reconnecting automatically. Telemetry and alarms may be delayed.'
          : 'Live monitoring connection lost. Refresh or check network before relying on displayed vitals.'}
      </span>
    </div>
  ) : null;

  const primaryAlarm = testAlarm || activeAlarms[selectedIndex] || activeAlarms[0] || null;
  if (!primaryAlarm) return connectionNotice;

  const isCritical = primaryAlarm.severity === 'critical';
  const isTest = Boolean(primaryAlarm.isTest);
  const patient = primaryAlarm.patientId ? patientsById.get(primaryAlarm.patientId) : null;
  const bedLabel = primaryAlarm.bedNumber
    ? `Bed ${primaryAlarm.bedNumber}`
    : primaryAlarm.patientCode || 'Unassigned';
  const vitalSummary = extractAlarmVitalSummary(primaryAlarm, patient);

  if (!hasCriticalOrTest && warningMinimized) {
    return (
      <>
        {connectionNotice}
        <div className="global-alarm-pill-wrap" role="status" aria-live="polite">
          <button
            type="button"
            className="global-alarm-pill"
            onClick={() => setWarningMinimized(false)}
          >
            <span aria-hidden="true">⚠</span>
            <span>
              {activeWarningAlarms.length} Warning{' '}
              {activeWarningAlarms.length === 1 ? 'Alert' : 'Alerts'} Active
            </span>
          </button>
        </div>
      </>
    );
  }

  return (
    <>
      {connectionNotice}
      <aside
      className={
        isCritical
          ? 'global-alarm-dock global-alarm-dock--critical'
          : 'global-alarm-dock global-alarm-dock--warning'
      }
      role={isCritical ? 'alertdialog' : 'status'}
      aria-live={isCritical ? 'assertive' : 'polite'}
      aria-label={isCritical ? 'Critical clinical alarm' : 'Telemetry warning alarm'}
    >
      <div className="global-alarm-dock__header">
        <div className="global-alarm-dock__badge">
          <span aria-hidden="true">{isCritical ? '🔴' : '⚠️'}</span>
          <span>
            {isTest
              ? `TEST ${isCritical ? 'CRITICAL' : 'WARNING'} ALARM`
              : isCritical
                ? 'CRITICAL ALERT'
                : 'WARNING ALERT'}
          </span>
        </div>

        <div className="global-alarm-dock__counts">
          {!isTest && activeAlarms.length > 1 && (
            <div className="global-alarm-dock__pager">
              <button
                type="button"
                className="global-alarm-dock__pager-btn"
                onClick={() =>
                  setSelectedIndex((prev) => (prev - 1 + activeAlarms.length) % activeAlarms.length)
                }
                aria-label="Previous active alarm"
              >
                &lsaquo;
              </button>
              <span>
                {Math.min(selectedIndex + 1, activeAlarms.length)} / {activeAlarms.length}
              </span>
              <button
                type="button"
                className="global-alarm-dock__pager-btn"
                onClick={() => setSelectedIndex((prev) => (prev + 1) % activeAlarms.length)}
                aria-label="Next active alarm"
              >
                &rsaquo;
              </button>
            </div>
          )}

          {!hasCriticalOrTest && (
            <button
              type="button"
              className="global-alarm-dock__min-btn"
              onClick={() => setWarningMinimized(true)}
              aria-label="Minimize warning alert"
              title="Minimize warning alert"
            >
              &minus;
            </button>
          )}
        </div>
      </div>

      <div className="global-alarm-dock__body">
        <div className="global-alarm-dock__meta-row">
          <strong className="global-alarm-dock__bed">{bedLabel}</strong>
          <span className="global-alarm-dock__patient">
            {primaryAlarm.patientName}
            {primaryAlarm.patientCode ? ` (${primaryAlarm.patientCode})` : ''}
          </span>
          <span className="global-alarm-dock__time">
            {formatRelativeTime(primaryAlarm.triggeredAt)}
          </span>
        </div>

        <div className="global-alarm-dock__title">{formatAlarmTitle(primaryAlarm)}</div>
        <div className="global-alarm-dock__detail">{vitalSummary}</div>

        {!isTest && activeCriticalAlarms.length > 0 && (
          <div className="global-alarm-dock__summary-line">
            {activeCriticalAlarms.length} Critical &bull; {activeWarningAlarms.length} Warning active
          </div>
        )}

        {actionError && (
          <div className="global-alarm-dock__error" role="alert">
            <span>{actionError}</span>
            <button type="button" onClick={clearActionError} aria-label="Dismiss alarm error">
              &times;
            </button>
          </div>
        )}

        {audioBlocked && preferences.soundEnabled && (
          <button
            type="button"
            className="global-alarm-dock__unlock-btn"
            onClick={unlockAudio}
          >
            🔇 Browser paused autoplay &mdash; Click to Enable Alarm Sound
          </button>
        )}

        <div className="global-alarm-dock__actions">
          {isTest ? (
            <button
              type="button"
              className="global-alarm-dock__btn-primary"
              onClick={stopTestAlarm}
            >
              Stop Test Alarm
            </button>
          ) : (
            <>
              <button
                type="button"
                className="global-alarm-dock__btn-primary"
                disabled={acknowledgingId === primaryAlarm.id}
                onClick={() => acknowledgeAlarm(primaryAlarm.id).catch(() => {})}
              >
                {acknowledgingId === primaryAlarm.id ? 'Acknowledging...' : 'Acknowledge'}
              </button>

              {primaryAlarm.patientId && (
                <button
                  type="button"
                  className="global-alarm-dock__btn-secondary"
                  onClick={() => navigate(`/patients/${primaryAlarm.patientId}`)}
                >
                  View Patient
                </button>
              )}

              <button
                type="button"
                className="global-alarm-dock__btn-secondary"
                onClick={() => navigate('/alerts')}
              >
                Alerts
              </button>
            </>
          )}
        </div>
      </div>
    </aside>
    </>
  );
}
