import { apiRequest } from './apiClient.js';

export function checkBackendHealth() {
  return apiRequest('/api/health', { skipUnauthorizedHandler: true });
}

export function fetchClinicalThresholds() {
  return apiRequest('/api/health/thresholds', { skipUnauthorizedHandler: true });
}

export function loginWithCredentials({ username, password, rememberMe = false }) {
  return apiRequest('/api/auth/login', {
    method: 'POST',
    body: { username, password, rememberMe },
    skipUnauthorizedHandler: true,
  });
}

export function fetchCurrentUser() {
  return apiRequest('/api/auth/me', {
    method: 'GET',
    skipUnauthorizedHandler: true,
  });
}

export function logoutSession() {
  return apiRequest('/api/auth/logout', {
    method: 'POST',
    skipUnauthorizedHandler: true,
  });
}
