import { formatRelativeTime } from '../../utils/wardStatus.js';

function formatDeviceType(deviceType) {
  if (deviceType === 'esp32_gateway') return 'ESP32 (Gateway)';
  if (deviceType === 'pro_mini_node') return 'Pro Mini + nRF24L01 (Node)';
  return deviceType || '—';
}

export function DeviceConnectionCard({
  patient,
  displayStatus,
  isSignalStale = false,
  latestSignalQuality = null,
  nowMs = Date.now(),
}) {
  const device = patient.assignedDevice;
  const noRecentSignal = isSignalStale || displayStatus === 'no_signal';

  let connectionLabel = '—';
  let connectionTone = 'neutral';
  if (device) {
    if (device.status === 'offline') {
      connectionLabel = 'Offline / No Signal';
      connectionTone = 'stale';
    } else if (device.status === 'maintenance' || device.status === 'decommissioned') {
      connectionLabel = device.status.charAt(0).toUpperCase() + device.status.slice(1);
      connectionTone = 'stale';
    } else if (noRecentSignal || device.status === 'stale') {
      connectionLabel = patient.latestVital ? 'Stale Telemetry' : 'No Recent Signal';
      connectionTone = 'warning';
    } else {
      connectionLabel = 'Online';
      connectionTone = 'online';
    }
  }

  const signalDisplay =
    typeof latestSignalQuality === 'number'
      ? noRecentSignal
        ? `${latestSignalQuality}% (last packet)`
        : `${latestSignalQuality}%`
      : '—';

  const lastDataIso = patient.latestVital?.recordedAt || device?.lastSeenAt || null;

  return (
    <section className="pd-card" aria-label="Device and connection">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2">
              <path d="M2 8.8A15 15 0 0 1 22 8.8" strokeLinecap="round" />
              <path d="M5.5 12.6a10 10 0 0 1 13 0" strokeLinecap="round" />
              <path d="M9.2 16.3a5 5 0 0 1 5.6 0" strokeLinecap="round" />
              <circle cx="12" cy="19.5" r="1.2" fill="currentColor" stroke="none" />
            </svg>
          </span>
          <h2 className="pd-card__title">Device &amp; Connection</h2>
        </div>
      </div>

      <dl className="pd-kv-list">
        <div className="pd-kv-list__row">
          <dt className="pd-kv-list__key">Device ID</dt>
          <dd className="pd-kv-list__val">{device?.deviceUid || '—'}</dd>
        </div>
        <div className="pd-kv-list__row">
          <dt className="pd-kv-list__key">Device Type</dt>
          <dd className="pd-kv-list__val">{device ? formatDeviceType(device.deviceType) : '—'}</dd>
        </div>
        <div className="pd-kv-list__row">
          <dt className="pd-kv-list__key">Connection</dt>
          <dd className="pd-kv-list__val">
            <span className={`pd-conn-badge pd-conn-badge--${connectionTone}`}>
              <span className="pd-conn-badge__dot" aria-hidden="true" />
              {connectionLabel}
            </span>
          </dd>
        </div>
        <div className="pd-kv-list__row">
          <dt className="pd-kv-list__key">Signal Quality</dt>
          <dd className="pd-kv-list__val">{signalDisplay}</dd>
        </div>
        <div className="pd-kv-list__row">
          <dt className="pd-kv-list__key">Last Data Received</dt>
          <dd className="pd-kv-list__val">
            {lastDataIso ? formatRelativeTime(lastDataIso, nowMs) : '—'}
          </dd>
        </div>
      </dl>
    </section>
  );
}
