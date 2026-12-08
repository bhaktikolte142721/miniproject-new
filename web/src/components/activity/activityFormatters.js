const ALERT_TYPE_LABELS = {
  heart_rate_high: 'High Heart Rate',
  heart_rate_low: 'Low Heart Rate',
  spo2_low: 'Low SpO₂',
  telemetry_stale: 'No Recent Signal',
  telemetry_missing: 'Missing Telemetry',
  device_offline: 'Device Offline',
};

const ACTION_CONFIG = {
  alert_acknowledged: {
    label: 'Alert Acknowledged',
    tone: 'alert_ack',
    categoryLabel: 'Alert Action',
    categoryTone: 'alert',
    icon: 'bell',
  },
  alert_resolved: {
    label: 'Alert Resolved',
    tone: 'resolved',
    categoryLabel: 'Alert Action',
    categoryTone: 'alert',
    icon: 'check',
  },
  telemetry_alert_triggered: {
    label: 'Alert Triggered',
    tone: 'alert_ack',
    categoryLabel: 'Alert Action',
    categoryTone: 'alert',
    icon: 'warning',
  },
  patient_updated: {
    label: 'Notes / Record Updated',
    tone: 'patient',
    categoryLabel: 'Patient Update',
    categoryTone: 'patient',
    icon: 'pencil',
  },
  patient_created: {
    label: 'Patient Admitted',
    tone: 'patient',
    categoryLabel: 'Patient Update',
    categoryTone: 'patient',
    icon: 'pencil',
  },
  patient_status_changed: {
    label: 'Status Changed',
    tone: 'nurse',
    categoryLabel: 'Patient Update',
    categoryTone: 'patient',
    icon: 'eye',
  },
  login: {
    label: 'Login',
    tone: 'auth',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'login',
  },
  logout: {
    label: 'Logout',
    tone: 'auth',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'logout',
  },
  login_failed: {
    label: 'Failed Login',
    tone: 'alert_ack',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'warning',
  },
  login_rate_limited: {
    label: 'Login Throttled',
    tone: 'alert_ack',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'warning',
  },
  device_registered: {
    label: 'Device Registered',
    tone: 'system',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'chip',
  },
  device_updated: {
    label: 'Device Updated',
    tone: 'system',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'chip',
  },
  user_created: {
    label: 'User Created',
    tone: 'system',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'user',
  },
  user_activated: {
    label: 'User Activated',
    tone: 'system',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'user',
  },
  user_deactivated: {
    label: 'User Deactivated',
    tone: 'system',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'user',
  },
};

export function formatActivityActionLabel(action) {
  if (!action) return 'Unknown Action';
  if (ACTION_CONFIG[action]) return ACTION_CONFIG[action].label;
  return String(action)
    .split('_')
    .filter(Boolean)
    .map((part) => part.charAt(0).toUpperCase() + part.slice(1))
    .join(' ');
}

export function getActivityPresentation(item) {
  const cfg = ACTION_CONFIG[item?.action];
  if (cfg) return cfg;

  const entityType = item?.entityType;
  if (entityType === 'alert') {
    return {
      label: formatActivityActionLabel(item?.action),
      tone: 'alert_ack',
      categoryLabel: 'Alert Action',
      categoryTone: 'alert',
      icon: 'bell',
    };
  }
  if (entityType === 'patient') {
    return {
      label: formatActivityActionLabel(item?.action),
      tone: 'patient',
      categoryLabel: 'Patient Update',
      categoryTone: 'patient',
      icon: 'pencil',
    };
  }
  return {
    label: formatActivityActionLabel(item?.action),
    tone: 'system',
    categoryLabel: 'System Event',
    categoryTone: 'system',
    icon: 'chip',
  };
}

export function matchesActivityTab(item, tab) {
  if (!item || tab === 'all') return true;
  if (tab === 'nurse') {
    return item.userId != null && (item.entityType === 'alert' || item.entityType === 'patient');
  }
  if (tab === 'patient') {
    return item.entityType === 'patient';
  }
  if (tab === 'alert') {
    return item.entityType === 'alert';
  }
  if (tab === 'system') {
    return (
      item.entityType === 'user' ||
      item.entityType === 'device' ||
      item.entityType === 'system' ||
      item.userId == null
    );
  }
  return true;
}

export function formatNurseDisplayName(item) {
  if (!item) return 'System';
  if (item.userFullName) return item.userFullName;
  if (item.username) return item.username;
  if (item.userId != null) return `Staff #${item.userId}`;
  return 'System';
}

export function formatActivityTimestamp(isoString) {
  if (!isoString) return '—';
  const d = new Date(isoString);
  if (Number.isNaN(d.getTime())) return String(isoString);
  const datePart = d.toLocaleDateString('en-GB', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  });
  const timePart = d.toLocaleTimeString('en-GB', {
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
  return `${datePart}, ${timePart}`;
}

export function formatActivityDetails(item, patient = null) {
  if (!item) return '—';
  const meta = item.metadata && typeof item.metadata === 'object' ? item.metadata : {};
  const alertTitle = ALERT_TYPE_LABELS[meta.alertType] || meta.alertType || 'ward alert';

  switch (item.action) {
    case 'alert_acknowledged':
      return meta.note
        ? `Acknowledged ${alertTitle} — "${meta.note}"`
        : `Acknowledged ${alertTitle}`;

    case 'alert_resolved':
      return meta.note
        ? `Resolved ${alertTitle} — "${meta.note}"`
        : `Resolved ${alertTitle} alert`;

    case 'telemetry_alert_triggered': {
      const readings = [];
      if (typeof meta.heartRate === 'number') readings.push(`HR ${Math.round(meta.heartRate)} bpm`);
      if (typeof meta.spo2 === 'number') readings.push(`SpO₂ ${Math.round(meta.spo2)}%`);
      return readings.length > 0
        ? `Triggered ${alertTitle} (${readings.join(', ')})`
        : `Triggered ${alertTitle}`;
    }

    case 'patient_created': {
      const code = meta.patientCode || item.patientCode || patient?.patientCode || 'patient';
      const ward = meta.ward || patient?.ward;
      const bed = meta.bedNumber || patient?.bedNumber;
      const location = [ward, bed ? `Bed ${bed}` : null].filter(Boolean).join(' · ');
      return location ? `Admitted ${code} to ${location}` : `Admitted ${code}`;
    }

    case 'patient_updated': {
      const updates = [];
      if (meta.ward) updates.push(`Ward: ${meta.ward}`);
      if (meta.bedNumber) updates.push(`Bed ${meta.bedNumber}`);
      if (meta.assignedDeviceId != null) updates.push(`Device #${meta.assignedDeviceId}`);
      return updates.length > 0
        ? `Updated patient details / notes (${updates.join(', ')})`
        : 'Updated patient record and observation notes';
    }

    case 'patient_status_changed':
      return `Status changed from ${meta.previousStatus || '—'} to ${meta.newStatus || '—'}`;

    case 'login':
      return `User logged in (${meta.username || item.username || 'staff'}${
        meta.role ? ` · ${meta.role}` : ''
      })`;

    case 'logout':
      return 'User logged out from the system';

    case 'login_failed':
      return `Failed login attempt (${meta.username || 'unknown'}${
        meta.reason ? ` · ${String(meta.reason).replace(/_/g, ' ')}` : ''
      })`;

    case 'login_rate_limited':
      return `Login rate limit triggered${meta.username ? ` (${meta.username})` : ''}`;

    case 'device_registered':
      return `Registered ${meta.deviceType || 'sensor'} ${meta.deviceUid || item.deviceUid || ''}`.trim();

    case 'device_updated':
      return `Device ${meta.deviceUid || item.deviceUid || ''} status: ${
        meta.previousStatus || '—'
      } → ${meta.newStatus || '—'}`.trim();

    case 'user_created':
      return `Created ${meta.role || 'user'} account (${meta.username || '—'})`;

    case 'user_activated':
      return `Activated user account (${meta.username || '—'})`;

    case 'user_deactivated':
      return `Deactivated user account (${meta.username || '—'})`;

    default:
      return formatActivityActionLabel(item.action);
  }
}
