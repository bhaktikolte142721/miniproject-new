import { apiRequest } from './apiClient.js';

export function fetchActivePatients(limit = 100) {
  return apiRequest(`/api/patients?status=active&limit=${limit}`);
}

export function fetchAllPatients(limit = 200) {
  return apiRequest(`/api/patients?limit=${limit}`);
}

export function fetchDevices(limit = 200) {
  return apiRequest(`/api/devices?limit=${limit}`);
}

export function addHardwareBed(values) {
  return apiRequest('/api/patients/hardware-bed', { method: 'POST', body: values });
}

export function fetchPatientDetails(patientId) {
  return apiRequest(`/api/patients/${patientId}`);
}

export function fetchPatientVitals(patientId, limit = 12, { from = null, to = null } = {}) {
  const params = new URLSearchParams({ limit: String(limit) });
  if (from) params.set('from', from);
  if (to) params.set('to', to);
  return apiRequest(`/api/patients/${patientId}/vitals?${params.toString()}`);
}

export function fetchPatientAlerts(patientId, limit = 20, { from = null, to = null } = {}) {
  const params = new URLSearchParams({
    patientId: String(patientId),
    limit: String(limit),
  });
  if (from) params.set('from', from);
  if (to) params.set('to', to);
  return apiRequest(`/api/alerts?${params.toString()}`);
}

export function updatePatientNotes(patientId, notes) {
  return apiRequest(`/api/patients/${patientId}`, {
    method: 'PATCH',
    body: { notes },
  });
}

export function fetchRecentVitals(limit = 200) {
  return apiRequest(`/api/vitals?limit=${limit}`);
}

export function fetchActiveAlerts(limit = 50) {
  return apiRequest(`/api/alerts?status=active&limit=${limit}`);
}

export function fetchAllAlerts(limit = 200) {
  return apiRequest(`/api/alerts?limit=${limit}`);
}

export function acknowledgeWardAlert(alertId, note = null) {
  return apiRequest(`/api/alerts/${alertId}/acknowledge`, {
    method: 'POST',
    body: note ? { note } : {},
  });
}

export function resolveWardAlert(alertId, note = null) {
  return apiRequest(`/api/alerts/${alertId}/resolve`, {
    method: 'POST',
    body: note ? { note } : {},
  });
}

export function fetchNurseActivity({
  userId = null,
  patientId = null,
  alertId = null,
  action = null,
  entityType = null,
  from = null,
  to = null,
  limit = 500,
  offset = 0,
} = {}) {
  const params = new URLSearchParams({
    limit: String(limit),
    offset: String(offset),
  });
  if (userId != null) params.set('userId', String(userId));
  if (patientId != null) params.set('patientId', String(patientId));
  if (alertId != null) params.set('alertId', String(alertId));
  if (action) params.set('action', action);
  if (entityType) params.set('entityType', entityType);
  if (from) params.set('from', from);
  if (to) params.set('to', to);
  return apiRequest(`/api/activity?${params.toString()}`);
}
