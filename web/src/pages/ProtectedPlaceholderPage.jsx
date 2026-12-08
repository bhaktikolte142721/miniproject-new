import { useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { useAuth } from '../hooks/useAuth.jsx';

export function ProtectedPlaceholderPage() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();
  const [isLoggingOut, setIsLoggingOut] = useState(false);

  async function handleLogout() {
    setIsLoggingOut(true);
    if (!(await logout())) {
      setIsLoggingOut(false);
      return;
    }
    navigate('/login', { replace: true });
  }

  return (
    <main className="app-placeholder">
      <section className="app-placeholder__card">
        <p className="app-placeholder__eyebrow">Protected Session Verified</p>
        <h1 className="app-placeholder__title">SENTINEL-Ward Application</h1>
        <p className="app-placeholder__meta">
          Signed in as <strong>{user?.fullName}</strong> ({user?.username}) &middot; Role:{' '}
          <span>{user?.role}</span>
        </p>
        <button
          type="button"
          className="app-placeholder__logout"
          onClick={handleLogout}
          disabled={isLoggingOut}
        >
          {isLoggingOut ? 'Signing out...' : 'Logout'}
        </button>
      </section>
    </main>
  );
}
