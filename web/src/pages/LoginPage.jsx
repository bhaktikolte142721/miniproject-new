import { useState } from 'react';
import { useLocation, useNavigate } from 'react-router-dom';
import { BrandLogo } from '../components/BrandLogo.jsx';
import { LoginPreviewIllustration } from '../components/LoginPreviewIllustration.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { formatAuthErrorMessage } from '../utils/errorMessages.js';

export function LoginPage() {
  const { login, sessionNotice, clearSessionNotice } = useAuth();
  const navigate = useNavigate();
  const location = useLocation();

  const [username, setUsername] = useState('');
  const [password, setPassword] = useState('');
  const [rememberMe, setRememberMe] = useState(false);
  const [showPassword, setShowPassword] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [formError, setFormError] = useState('');

  const displayError = formError || sessionNotice;

  async function handleSubmit(event) {
    event.preventDefault();
    clearSessionNotice();

    const trimmedUsername = username.trim();
    if (!trimmedUsername || !password) {
      setFormError('Please enter both your Nurse ID and password.');
      return;
    }

    setFormError('');
    setIsSubmitting(true);

    try {
      await login({
        username: trimmedUsername,
        password,
        rememberMe,
      });

      const targetPath = location.state?.from?.pathname || '/app';
      navigate(targetPath, { replace: true });
    } catch (err) {
      setFormError(formatAuthErrorMessage(err));
    } finally {
      setIsSubmitting(false);
    }
  }

  return (
    <div className="login-page">
      {/* Full-viewport curved background layer matching the approved design */}
      <svg
        className="login-page__backdrop-svg"
        viewBox="0 0 1440 810"
        preserveAspectRatio="none"
        aria-hidden="true"
      >
        {/* Warm cream left region */}
        <path
          d="M0,0 L565,0 C640,140 692,235 640,395 C602,510 662,648 708,810 L0,810 Z"
          fill="#f6f0e8"
        />
        {/* Sweeping golden-amber S-curve accent ribbon */}
        <path
          d="M542,0 L588,0 C665,140 715,245 662,400 C622,516 688,650 742,810 L692,810 C642,648 585,510 622,392 C670,240 618,140 542,0 Z"
          fill="#f0b237"
        />
        {/* Bottom-left deep navy-teal corner wave */}
        <path
          d="M0,715 C120,730 225,792 435,810 L0,810 Z"
          fill="#0e2937"
        />
        {/* Bottom-left ECG pulse accent line */}
        <polyline
          points="0,762 28,762 36,742 44,782 53,722 61,772 68,762 128,762 178,770"
          fill="none"
          stroke="#f0b237"
          strokeWidth="2.4"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
        {/* Bottom-right golden-amber sweeping ribbon */}
        <path
          d="M930,810 C1120,785 1295,742 1440,670 L1440,810 Z"
          fill="#f0b237"
        />
      </svg>

      <div className="login-page__container">
        <section className="login-panel" aria-label="Ward staff sign in">
          <div className="login-panel__inner">
            <BrandLogo />

            <div className="login-panel__header">
              <div className="login-panel__title-row">
                <span className="login-panel__accent-bar" aria-hidden="true" />
                <h1 className="login-panel__title">Welcome back</h1>
              </div>
              <p className="login-panel__subtitle">
                Secure access to your ward monitoring system.
              </p>
            </div>

            <form className="login-form" onSubmit={handleSubmit} noValidate>
              {displayError && (
                <div className="login-form__error" role="alert">
                  {displayError}
                </div>
              )}

              <div className="login-field">
                <span className="login-field__icon" aria-hidden="true">
                  <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8">
                    <circle cx="12" cy="8" r="4" />
                    <path d="M5 20c1.4-3.6 4-5.2 7-5.2s5.6 1.6 7 5.2" strokeLinecap="round" />
                  </svg>
                </span>
                <input
                  id="login-username"
                  name="username"
                  type="text"
                  className="login-field__input"
                  placeholder="Nurse ID / Email"
                  aria-label="Nurse ID / Email"
                  autoComplete="username"
                  value={username}
                  onChange={(e) => {
                    setUsername(e.target.value);
                    if (formError) setFormError('');
                  }}
                  disabled={isSubmitting}
                />
              </div>

              <div className="login-field">
                <span className="login-field__icon" aria-hidden="true">
                  <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="1.8">
                    <rect x="5" y="11" width="14" height="9" rx="2" />
                    <path d="M8 11V7.8a4 4 0 0 1 8 0V11" strokeLinecap="round" />
                    <circle cx="12" cy="15.5" r="1" fill="currentColor" stroke="none" />
                  </svg>
                </span>
                <input
                  id="login-password"
                  name="password"
                  type={showPassword ? 'text' : 'password'}
                  className="login-field__input login-field__input--with-toggle"
                  placeholder="Password"
                  aria-label="Password"
                  autoComplete="current-password"
                  value={password}
                  onChange={(e) => {
                    setPassword(e.target.value);
                    if (formError) setFormError('');
                  }}
                  disabled={isSubmitting}
                />
                <button
                  type="button"
                  className="login-field__toggle"
                  onClick={() => setShowPassword((prev) => !prev)}
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                  disabled={isSubmitting}
                >
                  {showPassword ? (
                    <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" strokeWidth="1.8">
                      <path d="M2 12s3.8-6.5 10-6.5S22 12 22 12s-3.8 6.5-10 6.5S2 12 2 12z" />
                      <circle cx="12" cy="12" r="3" />
                    </svg>
                  ) : (
                    <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" strokeWidth="1.8">
                      <path d="M17.94 17.94A10.6 10.6 0 0 1 12 18.5C5.8 18.5 2 12 2 12a17.6 17.6 0 0 1 4.18-4.76" strokeLinecap="round" />
                      <path d="M9.9 5.7A9.8 9.8 0 0 1 12 5.5c6.2 0 10 6.5 10 6.5a17.5 17.5 0 0 1-2.55 3.45" strokeLinecap="round" />
                      <path d="M14.12 14.12a3 3 0 0 1-4.24-4.24" strokeLinecap="round" />
                      <line x1="3" y1="3" x2="21" y2="21" strokeLinecap="round" />
                    </svg>
                  )}
                </button>
              </div>

              <label className="login-remember" htmlFor="login-remember">
                <input
                  id="login-remember"
                  type="checkbox"
                  className="login-remember__checkbox"
                  checked={rememberMe}
                  onChange={(e) => setRememberMe(e.target.checked)}
                  disabled={isSubmitting}
                />
                <span className="login-remember__label">Remember me</span>
              </label>

              <button
                type="submit"
                className="login-submit"
                disabled={isSubmitting}
              >
                <span>{isSubmitting ? 'Signing in...' : 'Login'}</span>
                {!isSubmitting && (
                  <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="currentColor" strokeWidth="2.1" aria-hidden="true">
                    <path d="M14 4h4a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-4" strokeLinecap="round" />
                    <path d="M4 12h11" strokeLinecap="round" />
                    <path d="M11 8l4 4-4 4" strokeLinecap="round" strokeLinejoin="round" />
                  </svg>
                )}
              </button>
            </form>

            <div className="login-security-note">
              <div className="login-security-note__icon" aria-hidden="true">
                <svg viewBox="0 0 28 32" width="24" height="27">
                  <path
                    d="M14 2L3 6.5V15c0 7.1 4.7 13.4 11 15.2C20.3 28.4 25 22.1 25 15V6.5L14 2z"
                    fill="#e4ede5"
                    stroke="#6b8f74"
                    strokeWidth="2"
                    strokeLinejoin="round"
                  />
                  <rect x="9.5" y="14.5" width="9" height="6.5" rx="1.4" fill="#5e8267" />
                  <path
                    d="M11.4 14.5V12.6a2.6 2.6 0 0 1 5.2 0v1.9"
                    fill="none"
                    stroke="#5e8267"
                    strokeWidth="1.8"
                    strokeLinecap="round"
                  />
                </svg>
              </div>
              <span className="login-security-note__divider" aria-hidden="true" />
              <p className="login-security-note__text">
                Authorized ward staff only. Activity is logged for patient safety and system security.
              </p>
            </div>
          </div>
        </section>

        <section className="login-showcase" aria-hidden="true">
          <LoginPreviewIllustration />
        </section>
      </div>
    </div>
  );
}
