import { useNavigate } from 'react-router-dom';

const NAV_ITEMS = [
  { id: 'live-ward', label: 'Live Ward' },
  { id: 'patients-beds', label: 'Patients & Beds' },
  { id: 'alerts', label: 'Alerts' },
  { id: 'patient-history', label: 'Patient History' },
  { id: 'nurse-activity', label: 'Nurse Activity' },
];

function NavIcon({ id }) {
  switch (id) {
    case 'live-ward':
      return (
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
          <rect x="2.5" y="4" width="19" height="13" rx="2" />
          <path d="M8 21h8M12 17v4" strokeLinecap="round" />
          <polyline points="6 10.5 9.5 10.5 11 7.5 13 13 14.5 10.5 18 10.5" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      );
    case 'patients-beds':
      return (
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
          <circle cx="6.2" cy="10.5" r="1.4" fill="currentColor" stroke="none" />
        </svg>
      );
    case 'alerts':
      return (
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" strokeLinejoin="round" />
          <path d="M13.73 21a2 2 0 0 1-3.46 0" strokeLinecap="round" />
        </svg>
      );
    case 'patient-history':
      return (
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path d="M3 12a9 9 0 1 0 3-6.7L3 8" strokeLinecap="round" strokeLinejoin="round" />
          <polyline points="3 3 3 8 8 8" strokeLinecap="round" strokeLinejoin="round" />
          <polyline points="12 7 12 12 15.5 14" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      );
    default:
      return (
        <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <rect x="5" y="4" width="14" height="16" rx="2" />
          <path d="M9 4h6v2.5H9z" />
          <line x1="8.5" y1="10.5" x2="15.5" y2="10.5" strokeLinecap="round" />
          <line x1="8.5" y1="14.5" x2="13.5" y2="14.5" strokeLinecap="round" />
        </svg>
      );
  }
}

export function DashboardSidebar({
  activeNav = 'live-ward',
  activeAlertCount = 0,
  onSelectNav,
  isOpenMobile = false,
  onCloseMobile,
  systemStatus = null,
}) {
  const navigate = useNavigate();

  function handleNavClick(id) {
    onCloseMobile?.();
    if (id === 'live-ward' && activeNav !== 'live-ward') {
      navigate('/app');
      return;
    }
    if (id === 'patients-beds' && activeNav !== 'patients-beds') {
      navigate('/patients');
      return;
    }
    if (id === 'alerts' && activeNav !== 'alerts') {
      navigate('/alerts');
      return;
    }
    if (id === 'patient-history' && activeNav !== 'patient-history') {
      navigate('/history');
      return;
    }
    if (id === 'nurse-activity' && activeNav !== 'nurse-activity') {
      navigate('/activity');
      return;
    }
    onSelectNav?.(id);
  }

  return (
    <>
      {isOpenMobile && (
        <div
          className="dash-sidebar-backdrop"
          onClick={onCloseMobile}
          aria-hidden="true"
        />
      )}
      <aside className={isOpenMobile ? 'dash-sidebar dash-sidebar--open' : 'dash-sidebar'}>
        <div className="dash-sidebar__brand">
          <div className="dash-sidebar__brand-icon" aria-hidden="true">
            <svg viewBox="0 0 46 36" width="38" height="30">
              <polyline
                points="2,20 11,20 15,9 20,30 25,6 30,24 34,20 44,20"
                fill="none"
                stroke="#f2b334"
                strokeWidth="3"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </svg>
          </div>
          <div>
            <div className="dash-sidebar__title">
              SENTINEL-<span>Ward</span>
            </div>
            <div className="dash-sidebar__subtitle">
              Wireless Patient Vitals Monitoring System
            </div>
          </div>
        </div>

        <nav className="dash-sidebar__nav" aria-label="Ward monitoring sections">
          {NAV_ITEMS.map((item) => {
            const isActive = item.id === activeNav;
            return (
              <button
                key={item.id}
                type="button"
                className={
                  isActive
                    ? 'dash-sidebar__link dash-sidebar__link--active'
                    : 'dash-sidebar__link'
                }
                onClick={() => handleNavClick(item.id)}
              >
                <NavIcon id={item.id} />
                <span className="dash-sidebar__link-text">{item.label}</span>
                {item.id === 'alerts' && activeAlertCount > 0 && (
                  <span className="dash-sidebar__badge" aria-label={`${activeAlertCount} active alerts`}>
                    {activeAlertCount}
                  </span>
                )}
              </button>
            );
          })}
        </nav>

        {systemStatus && (
          <div className="dash-sidebar__sys" aria-label="System status">
            <div className="dash-sidebar__sys-label">SYSTEM STATUS</div>
            <div className="dash-sidebar__sys-list">
              <span className="dash-sidebar__sys-item">
                <span
                  className={
                    systemStatus.backendOnline === true
                      ? 'dash-sidebar__sys-dot dash-sidebar__sys-dot--ok'
                      : systemStatus.backendOnline === false
                        ? 'dash-sidebar__sys-dot dash-sidebar__sys-dot--err'
                        : 'dash-sidebar__sys-dot'
                  }
                  aria-hidden="true"
                />
                Backend
              </span>
              <span className="dash-sidebar__sys-item">
                <span
                  className={
                    systemStatus.wsStatus === 'connected'
                      ? 'dash-sidebar__sys-dot dash-sidebar__sys-dot--ok'
                      : 'dash-sidebar__sys-dot dash-sidebar__sys-dot--warn'
                  }
                  aria-hidden="true"
                />
                WebSocket
              </span>
              <span className="dash-sidebar__sys-item">
                <span
                  className={
                    systemStatus.databaseOnline === true
                      ? 'dash-sidebar__sys-dot dash-sidebar__sys-dot--ok'
                      : systemStatus.databaseOnline === false
                        ? 'dash-sidebar__sys-dot dash-sidebar__sys-dot--err'
                        : 'dash-sidebar__sys-dot'
                  }
                  aria-hidden="true"
                />
                Database
              </span>
            </div>
            <div className="dash-sidebar__sys-ver">v1.0.0</div>
          </div>
        )}

        <div className="dash-sidebar__wave" aria-hidden="true">
          <svg viewBox="0 0 220 90" preserveAspectRatio="none" className="dash-sidebar__wave-svg">
            <path
              d="M0,45 C60,15 140,70 220,30 L220,90 L0,90 Z"
              fill="rgba(22, 54, 86, 0.48)"
            />
            <polyline
              points="0,46 38,46 46,34 54,58 63,20 72,68 80,46 112,46 160,52"
              fill="none"
              stroke="#f2b334"
              strokeWidth="2.2"
              strokeLinecap="round"
              strokeLinejoin="round"
            />
          </svg>
        </div>
      </aside>
    </>
  );
}
