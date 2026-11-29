import { apiRequest } from './apiClient.js';

export function checkBackendHealth() {
  return apiRequest('/api/health', { skipUnauthorizedHandler: true });
}

export function loginWithCredentials({ username, password }) {
  return apiRequest('/api/auth/login', {
    method: 'POST',
    body: { username, password },
    token: null,
    skipUnauthorizedHandler: true,
  });
}

export function fetchCurrentUser(tokenOverride = undefined) {
  return apiRequest('/api/auth/me', {
    method: 'GET',
    token: tokenOverride,
    skipUnauthorizedHandler: true,
  });
}

export function logoutSession(tokenOverride = undefined) {
  return apiRequest('/api/auth/logout', {
    method: 'POST',
    token: tokenOverride,
    skipUnauthorizedHandler: true,
  });
}
