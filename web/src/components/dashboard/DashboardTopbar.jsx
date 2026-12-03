import { useEffect, useRef, useState } from 'react';
import { useAlarms } from '../../hooks/useAlarms.jsx';
import { DevSimTopbarButton } from '../simulation/DevSimulationDrawer.jsx';

export function DashboardTopbar({
  user,
  activeAlertCount = 0,
  onAlertBellClick,
  onLogout,
  onOpenMobileSidebar,
}) {
  const { preferences, activeAlarms, setPreferencesModalOpen, unlockAudio } = useAlarms();
  const displayAlertCount = Math.max(activeAlertCount, activeAlarms.length);
  const [menuOpen, setMenuOpen] = useState(false);
  const [isLoggingOut, setIsLoggingOut] = useState(false);
  const menuRef = useRef(null);

  useEffect(() => {
    function handleOutsideClick(event) {
      if (menuRef.current && !menuRef.current.contains(event.target)) {
        setMenuOpen(false);
      }
    }
    document.addEventListener('mousedown', handleOutsideClick);
    return () => document.removeEventListener('mousedown', handleOutsideClick);
  }, []);

  async function handleLogoutClick() {
    setIsLoggingOut(true);
    try {
      await onLogout();
    } finally {
      setIsLoggingOut(false);
      setMenuOpen(false);
    }
  }

  const roleLabel = user?.role === 'admin' ? 'Ward Administrator' : 'Ward Nurse';

  return (
    <header className="dash-topbar">
      <button
        type="button"
        className="dash-topbar__menu-btn"
        onClick={onOpenMobileSidebar}
        aria-label="Open navigation menu"
      >
        <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2">
          <line x1="3" y1="6" x2="21" y2="6" strokeLinecap="round" />
          <line x1="3" y1="12" x2="21" y2="12" strokeLinecap="round" />
          <line x1="3" y1="18" x2="21" y2="18" strokeLinecap="round" />
        </svg>
      </button>

      <div className="dash-topbar__right">
        {import.meta.env.DEV ? <DevSimTopbarButton /> : null}

        <button
          type="button"
          className={
            preferences.soundEnabled
              ? 'dash-topbar__sound-btn'
              : 'dash-topbar__sound-btn dash-topbar__sound-btn--muted'
          }
          onClick={() => {
            unlockAudio();
            setPreferencesModalOpen(true);
          }}
          aria-label="Open alarm sound preferences"
          title={
            preferences.soundEnabled
              ? 'Alarm sound ON — configure preferences & test alarms'
              : 'Alarm sound muted — configure preferences & test alarms'
          }
        >
          {preferences.soundEnabled ? (
            <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
              <polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5" strokeLinejoin="round" />
              <path d="M15.5 8.5a5 5 0 0 1 0 7" strokeLinecap="round" />
              <path d="M18.5 5.5a9 9 0 0 1 0 13" strokeLinecap="round" />
            </svg>
          ) : (
            <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
              <polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5" strokeLinejoin="round" />
              <line x1="22" y1="9" x2="16" y2="15" strokeLinecap="round" />
              <line x1="16" y1="9" x2="22" y2="15" strokeLinecap="round" />
            </svg>
          )}
        </button>

        <button
          type="button"
          className="dash-topbar__bell"
          onClick={() => {
            unlockAudio();
            onAlertBellClick?.();
          }}
          aria-label={
            displayAlertCount > 0
              ? `${displayAlertCount} active alerts`
              : 'No active alerts'
          }
        >
          <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="1.9">
            <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
            <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
          </svg>
          {displayAlertCount > 0 && <span className="dash-topbar__bell-dot" />}
        </button>

        <div className="dash-topbar__profile" ref={menuRef}>
          <button
            type="button"
            className="dash-topbar__profile-btn"
            onClick={() => setMenuOpen((prev) => !prev)}
            aria-expanded={menuOpen}
            aria-haspopup="menu"
          >
            <span className="dash-topbar__avatar" aria-hidden="true">
              <svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor">
                <circle cx="12" cy="8.2" r="3.8" />
                <path d="M4.5 20c1.4-3.7 4.2-5.4 7.5-5.4s6.1 1.7 7.5 5.4" />
              </svg>
            </span>
            <span className="dash-topbar__user-meta">
              <span className="dash-topbar__user-name">{user?.fullName || user?.username || 'Ward Staff'}</span>
              <span className="dash-topbar__user-role">{roleLabel}</span>
            </span>
            <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
              <polyline points="6 9 12 15 18 9" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </button>

          {menuOpen && (
            <div className="dash-topbar__dropdown" role="menu">
              <div className="dash-topbar__dropdown-header">
                Signed in as <strong>@{user?.username}</strong>
              </div>
              <button
                type="button"
                role="menuitem"
                className="dash-topbar__dropdown-item dash-topbar__dropdown-item--neutral"
                onClick={() => {
                  setMenuOpen(false);
                  unlockAudio();
                  setPreferencesModalOpen(true);
                }}
              >
                Alarm Preferences
              </button>
              <button
                type="button"
                role="menuitem"
                className="dash-topbar__dropdown-item"
                onClick={handleLogoutClick}
                disabled={isLoggingOut}
              >
                {isLoggingOut ? 'Signing out...' : 'Logout'}
              </button>
            </div>
          )}
        </div>
      </div>
    </header>
  );
}
