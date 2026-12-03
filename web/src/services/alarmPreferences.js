export const ALARM_PREFERENCES_STORAGE_KEY = 'sentinel_alarm_preferences';

export const CRITICAL_SOUND_OPTIONS = Object.freeze([
  {
    id: 'critical_mp3',
    label: 'Critical Alarm (critical.mp3)',
    description: 'Plays /sounds/critical.mp3 every 2.0s until acknowledged',
    assetUrl: '/sounds/critical.mp3',
    fallbackPattern: 'clinical_pulse',
    intervalMs: 2000,
  },
  {
    id: 'critical_mp3_rapid',
    label: 'Rapid Critical Repeat (critical.mp3)',
    description: 'Plays /sounds/critical.mp3 at faster 1.4s cadence',
    assetUrl: '/sounds/critical.mp3',
    fallbackPattern: 'rapid_alert',
    intervalMs: 1400,
  },
]);

export const WARNING_SOUND_OPTIONS = Object.freeze([
  {
    id: 'warning_mp3',
    label: 'Warning Chime (warning.mp3)',
    description: 'Plays /sounds/warning.mp3 at calm 4.8s low-urgency cadence',
    assetUrl: '/sounds/warning.mp3',
    fallbackPattern: 'soft_warning',
    intervalMs: 4800,
  },
  {
    id: 'notification_mp3',
    label: 'Gentle Notice (notification.mp3)',
    description: 'Plays /sounds/notification.mp3 at slow 5.4s low-fatigue cadence',
    assetUrl: '/sounds/notification.mp3',
    fallbackPattern: 'gentle_beep',
    intervalMs: 5400,
  },
]);

export const DEFAULT_ALARM_PREFERENCES = Object.freeze({
  criticalSound: 'critical_mp3',
  warningSound: 'warning_mp3',
  soundEnabled: true,
  volume: 0.75,
});

const VALID_CRITICAL = new Set(CRITICAL_SOUND_OPTIONS.map((o) => o.id));
const VALID_WARNING = new Set(WARNING_SOUND_OPTIONS.map((o) => o.id));

const LEGACY_CRITICAL_MAP = Object.freeze({
  clinical_pulse: 'critical_mp3',
  urgent_double: 'critical_mp3',
  rapid_alert: 'critical_mp3_rapid',
});

const LEGACY_WARNING_MAP = Object.freeze({
  soft_warning: 'warning_mp3',
  gentle_beep: 'notification_mp3',
});

export function normalizeAlarmPreferences(raw) {
  const src = raw && typeof raw === 'object' ? raw : {};

  let criticalSound = DEFAULT_ALARM_PREFERENCES.criticalSound;
  if (VALID_CRITICAL.has(src.criticalSound)) {
    criticalSound = src.criticalSound;
  } else if (LEGACY_CRITICAL_MAP[src.criticalSound]) {
    criticalSound = LEGACY_CRITICAL_MAP[src.criticalSound];
  }

  let warningSound = DEFAULT_ALARM_PREFERENCES.warningSound;
  if (VALID_WARNING.has(src.warningSound)) {
    warningSound = src.warningSound;
  } else if (LEGACY_WARNING_MAP[src.warningSound]) {
    warningSound = LEGACY_WARNING_MAP[src.warningSound];
  }

  const soundEnabled =
    typeof src.soundEnabled === 'boolean'
      ? src.soundEnabled
      : DEFAULT_ALARM_PREFERENCES.soundEnabled;
  const parsedVol = typeof src.volume === 'number' && Number.isFinite(src.volume)
    ? Math.min(1, Math.max(0.1, src.volume))
    : DEFAULT_ALARM_PREFERENCES.volume;

  return {
    criticalSound,
    warningSound,
    soundEnabled,
    volume: Number(parsedVol.toFixed(2)),
  };
}

export function loadAlarmPreferences() {
  try {
    const raw = window.localStorage.getItem(ALARM_PREFERENCES_STORAGE_KEY);
    if (!raw) return { ...DEFAULT_ALARM_PREFERENCES };
    return normalizeAlarmPreferences(JSON.parse(raw));
  } catch {
    return { ...DEFAULT_ALARM_PREFERENCES };
  }
}

export function saveAlarmPreferences(nextPreferences) {
  const normalized = normalizeAlarmPreferences(nextPreferences);
  try {
    window.localStorage.setItem(ALARM_PREFERENCES_STORAGE_KEY, JSON.stringify(normalized));
  } catch {
    // Ignore storage quota errors in restricted browser modes
  }
  return normalized;
}
