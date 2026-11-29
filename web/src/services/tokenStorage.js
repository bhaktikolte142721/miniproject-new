const TOKEN_KEY = 'sentinel_ward_auth_token';

export function getStoredToken() {
  return window.localStorage.getItem(TOKEN_KEY) || window.sessionStorage.getItem(TOKEN_KEY) || null;
}

export function setStoredToken(token, rememberMe = false) {
  clearStoredToken();
  if (!token) return;
  if (rememberMe) {
    window.localStorage.setItem(TOKEN_KEY, token);
  } else {
    window.sessionStorage.setItem(TOKEN_KEY, token);
  }
}

export function clearStoredToken() {
  window.localStorage.removeItem(TOKEN_KEY);
  window.sessionStorage.removeItem(TOKEN_KEY);
}
