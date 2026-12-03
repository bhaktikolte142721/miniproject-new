import { useAlarms } from '../../hooks/useAlarms.jsx';
import {
  CRITICAL_SOUND_OPTIONS,
  WARNING_SOUND_OPTIONS,
} from '../../services/alarmPreferences.js';

export function AlarmPreferencesModal() {
  const {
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
  } = useAlarms();

  if (!preferencesModalOpen) return null;

  return (
    <div
      className="dash-modal-backdrop"
      role="dialog"
      aria-modal="true"
      aria-label="Alarm preferences"
    >
      <div className="dash-modal alpref-modal">
        <div className="dash-modal__header">
          <div>
            <h2 className="dash-modal__title">Alarm Preferences</h2>
            <p className="dash-modal__subtitle">
              Configure bedside alarm audio, volume, and run test alarms
            </p>
          </div>
          <button
            type="button"
            className="dash-modal__close"
            onClick={() => setPreferencesModalOpen(false)}
            aria-label="Close alarm preferences"
          >
            &times;
          </button>
        </div>

        <div className="dash-modal__body alpref-body">
          {/* Master Sound Toggle + Volume */}
          <div className="alpref-section">
            <div className="alpref-row">
              <div>
                <div className="alpref-label">Alarm Sound</div>
                <div className="alpref-hint">
                  Visual critical alerts always remain active regardless of mute state.
                </div>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={preferences.soundEnabled}
                className={
                  preferences.soundEnabled
                    ? 'alpref-switch alpref-switch--on'
                    : 'alpref-switch'
                }
                onClick={() =>
                  updatePreferences({ soundEnabled: !preferences.soundEnabled })
                }
              >
                <span>{preferences.soundEnabled ? 'Sound ON' : 'Sound OFF'}</span>
              </button>
            </div>

            <div className="alpref-volume-row">
              <label htmlFor="alpref-volume" className="alpref-label">
                Volume ({Math.round(preferences.volume * 100)}%)
              </label>
              <input
                id="alpref-volume"
                type="range"
                min="10"
                max="100"
                step="5"
                value={Math.round(preferences.volume * 100)}
                onChange={(e) =>
                  updatePreferences({ volume: Number(e.target.value) / 100 })
                }
                disabled={!preferences.soundEnabled}
              />
            </div>

            {audioBlocked && preferences.soundEnabled && (
              <button
                type="button"
                className="global-alarm-dock__unlock-btn"
                onClick={unlockAudio}
              >
                Click to unlock browser audio playback
              </button>
            )}

            {audioError && (
              <div className="global-alarm-dock__error" role="status">
                <span>{audioError}</span>
              </div>
            )}
          </div>

          {/* Critical Alarm Sound Preset */}
          <div className="alpref-section">
            <div className="alpref-label">
              Critical Alarm Audio (HR &lt; 50, HR &gt; 100, SpO₂ &lt; 92%) &mdash; <code>/sounds/critical.mp3</code>
            </div>
            <div className="alpref-options-grid">
              {CRITICAL_SOUND_OPTIONS.map((opt) => {
                const selected = preferences.criticalSound === opt.id;
                return (
                  <button
                    key={opt.id}
                    type="button"
                    className={selected ? 'alpref-option alpref-option--selected' : 'alpref-option'}
                    onClick={() => updatePreferences({ criticalSound: opt.id })}
                  >
                    <strong>{opt.label}</strong>
                    <span>{opt.description}</span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Warning Alarm Sound Preset */}
          <div className="alpref-section">
            <div className="alpref-label">
              Warning Alarm Audio (Stale / Missing / Offline) &mdash; <code>/sounds/warning.mp3</code>
            </div>
            <div className="alpref-options-grid">
              {WARNING_SOUND_OPTIONS.map((opt) => {
                const selected = preferences.warningSound === opt.id;
                return (
                  <button
                    key={opt.id}
                    type="button"
                    className={selected ? 'alpref-option alpref-option--selected' : 'alpref-option'}
                    onClick={() => updatePreferences({ warningSound: opt.id })}
                  >
                    <strong>{opt.label}</strong>
                    <span>{opt.description}</span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Test Alarms */}
          <div className="alpref-section">
            <div className="alpref-label">Alarm Audio &amp; Banner Verification</div>
            <div className="alpref-hint">
              Test alarms preview the global UI and selected local MP3 asset without creating database alerts. Normal notifications use <code>/sounds/notification.mp3</code>; Web Audio synthesis is used automatically as fallback if an audio file fails to load.
            </div>
            <div className="alpref-test-actions">
              <button
                type="button"
                className="alpref-btn-test-critical"
                onClick={() => triggerTestAlarm('critical')}
              >
                TEST CRITICAL ALARM
              </button>
              <button
                type="button"
                className="alpref-btn-test-warning"
                onClick={() => triggerTestAlarm('warning')}
              >
                TEST WARNING ALARM
              </button>
              {testAlarm && (
                <button
                  type="button"
                  className="alpref-btn-outline"
                  onClick={stopTestAlarm}
                >
                  Stop Test
                </button>
              )}
            </div>
          </div>

          <div className="alpref-footer">
            <button
              type="button"
              className="alpref-btn-outline"
              onClick={resetPreferences}
            >
              Reset Defaults
            </button>
            <button
              type="button"
              className="hs-view-history-btn"
              onClick={() => setPreferencesModalOpen(false)}
            >
              Done
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
