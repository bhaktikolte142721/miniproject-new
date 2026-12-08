const LEGACY_TOKEN_KEY = 'sentinel_ward_auth_token';

export function clearLegacyToken() {
  window.localStorage.removeItem(LEGACY_TOKEN_KEY);
  window.sessionStorage.removeItem(LEGACY_TOKEN_KEY);
}
