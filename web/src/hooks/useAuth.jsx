import { createContext, useCallback, useContext, useEffect, useState } from 'react';
import { registerUnauthorizedHandler } from '../services/apiClient.js';
import {
  fetchCurrentUser,
  loginWithCredentials,
  logoutSession,
} from '../services/authService.js';
import {
  clearStoredToken,
  getStoredToken,
  setStoredToken,
} from '../services/tokenStorage.js';
import { formatAuthErrorMessage } from '../utils/errorMessages.js';

const AuthContext = createContext(null);

export function AuthProvider({ children }) {
  const [user, setUser] = useState(null);
  const [isInitializing, setIsInitializing] = useState(true);
  const [sessionNotice, setSessionNotice] = useState('');

  const clearLocalSession = useCallback((notice = '') => {
    clearStoredToken();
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
      const token = getStoredToken();
      if (!token) {
        if (active) setIsInitializing(false);
        return;
      }

      try {
        const data = await fetchCurrentUser(token);
        if (active) {
          setUser(data.user);
          setSessionNotice('');
        }
      } catch (err) {
        if (active) {
          clearLocalSession(formatAuthErrorMessage(err));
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
    const loginResult = await loginWithCredentials({ username, password });
    setStoredToken(loginResult.token, rememberMe);

    try {
      const meResult = await fetchCurrentUser(loginResult.token);
      setUser(meResult.user);
      return meResult.user;
    } catch (err) {
      clearStoredToken();
      setUser(null);
      throw err;
    }
  }, []);

  const logout = useCallback(async () => {
    const token = getStoredToken();
    try {
      if (token) {
        await logoutSession(token);
      }
    } catch {
      // Clear local session even if backend token already expired or server is unreachable
    } finally {
      clearLocalSession('');
    }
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
