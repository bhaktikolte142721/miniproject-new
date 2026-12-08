import { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { registerUnauthorizedHandler } from '../services/apiClient.js';
import {
  fetchCurrentUser,
  loginWithCredentials,
  logoutSession,
} from '../services/authService.js';
import { clearLegacyToken } from '../services/tokenStorage.js';
import { formatAuthErrorMessage } from '../utils/errorMessages.js';

const AuthContext = createContext(null);

export function AuthProvider({ children }) {
  const [user, setUser] = useState(null);
  const [isInitializing, setIsInitializing] = useState(true);
  const [sessionNotice, setSessionNotice] = useState('');

  const clearLocalSession = useCallback((notice = '') => {
    setUser(null);
    if (notice) {
      setSessionNotice(notice);
    }
  }, []);

  useEffect(() => {
    registerUnauthorizedHandler((err) => {
      clearLocalSession(formatAuthErrorMessage(err));
    });

    return () => registerUnauthorizedHandler(null);
  }, [clearLocalSession]);

  useEffect(() => {
    let active = true;

    async function restoreSession() {
      clearLegacyToken();
      try {
        const data = await fetchCurrentUser();
        if (active) {
          setUser(data.user);
          setSessionNotice('');
        }
      } catch (err) {
        if (active) {
          clearLocalSession(err.status === 401 ? '' : formatAuthErrorMessage(err));
        }
      } finally {
        if (active) {
          setIsInitializing(false);
        }
      }
    }

    restoreSession();
    return () => {
      active = false;
    };
  }, [clearLocalSession]);

  const login = useCallback(async ({ username, password, rememberMe }) => {
    setSessionNotice('');
    const { user: authenticatedUser } = await loginWithCredentials({ username, password, rememberMe });
    setUser(authenticatedUser);
    return authenticatedUser;
  }, []);

  const logout = useCallback(async () => {
    try {
      await logoutSession();
    } catch (err) {
      if (err.status !== 401 && err.code !== 'USER_INACTIVE') {
        window.alert('Sign-out could not be confirmed. Check your connection and try again.');
        return false;
      }
    }
    clearLocalSession('');
    return true;
  }, [clearLocalSession]);

  const clearSessionNotice = useCallback(() => {
    setSessionNotice('');
  }, []);

  const value = {
    user,
    isAuthenticated: Boolean(user),
    isInitializing,
    sessionNotice,
    clearSessionNotice,
    login,
    logout,
  };

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const ctx = useContext(AuthContext);
  if (!ctx) {
    throw new Error('useAuth must be used within an AuthProvider');
  }
  return ctx;
}
