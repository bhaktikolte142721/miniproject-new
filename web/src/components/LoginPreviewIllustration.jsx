const PREVIEW_ROWS = [
  {
    bed: 'Bed 01',
    id: 'ID: P1024',
    hr: '78',
    spo2: '98%',
    waveColor: '#25b864',
    wavePoints: '0,22 22,22 28,22 33,14 38,29 44,6 50,35 55,22 76,22 82,16 88,26 94,10 100,32 106,22 128,22',
  },
  {
    bed: 'Bed 02',
    id: 'ID: P1025',
    hr: '92',
    spo2: '97%',
    waveColor: '#f2b334',
    wavePoints: '0,22 20,22 26,16 32,28 38,7 44,34 50,22 72,22 78,15 84,29 90,9 96,31 102,22 128,22',
  },
  {
    bed: 'Bed 03',
    id: 'ID: P1026',
    hr: '70',
    spo2: '99%',
    waveColor: '#25b864',
    wavePoints: '0,22 24,22 30,15 35,28 41,7 47,33 53,22 76,22 82,17 88,27 94,8 100,33 106,22 128,22',
  },
];

export function LoginPreviewIllustration() {
  return (
    <div className="login-preview" aria-hidden="true">
      <div className="login-preview__tablet">
        <div className="login-preview__screen">
          {/* Tablet top header */}
          <div className="login-preview__topbar">
            <div className="login-preview__topbar-brand">
              <svg viewBox="0 0 36 32" className="login-preview__mini-logo">
                <path
                  d="M18 28 C18 28, 4 20, 4 11 C4 6.5, 7.5 3.5, 11.8 3.5 C14.3 3.5, 16.5 4.8, 18 6.8 C19.5 4.8, 21.7 3.5, 24.2 3.5 C28.5 3.5, 32 6.5, 32 11 C32 20, 18 28, 18 28 Z"
                  fill="none"
                  stroke="#dde7f2"
                  strokeWidth="2.2"
                />
                <polyline
                  points="7,15 13,15 15.5,10 18.5,20 21.5,8 24,17 26,15 29,15"
                  fill="none"
                  stroke="#f2b334"
                  strokeWidth="2"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                />
              </svg>
              <span className="login-preview__topbar-title">
                SENTINEL-<span>Ward</span>
              </span>
            </div>

            <div className="login-preview__topbar-actions">
              <span className="login-preview__bell">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.8">
                  <path d="M18 8a6 6 0 0 0-12 0c0 7-3 9-3 9h18s-3-2-3-9" />
                  <path d="M13.73 21a2 2 0 0 1-3.46 0" />
                </svg>
                <span className="login-preview__bell-dot" />
              </span>
              <span className="login-preview__avatar">
                <svg viewBox="0 0 24 24" width="15" height="15" fill="currentColor">
                  <circle cx="12" cy="8.5" r="4" />
                  <path d="M4.5 20.5c1.5-3.8 4.4-5.5 7.5-5.5s6 1.7 7.5 5.5" />
                </svg>
              </span>
            </div>
          </div>

          <div className="login-preview__body">
            {/* Tablet mini left icon rail */}
            <div className="login-preview__rail">
              <div className="login-preview__rail-item login-preview__rail-item--active">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="#ffffff" strokeWidth="1.9" strokeLinejoin="round">
                  <path d="M12 3.5L3.5 10.5V20h5.5v-5.5h6V20h5.5v-9.5L12 3.5z" />
                </svg>
              </div>
              <div className="login-preview__rail-item">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor">
                  <circle cx="9" cy="8" r="3.2" />
                  <path d="M3 19c0-3.2 2.7-5 6-5s6 1.8 6 5" />
                  <circle cx="17" cy="9" r="2.4" />
                  <path d="M16.5 14.5c2.4.4 4.5 1.8 4.5 4.5" />
                </svg>
              </div>
              <div className="login-preview__rail-item">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor">
                  <path d="M3 7v11h2v-3h14v3h2v-6a4 4 0 0 0-4-4H9v4H5V7H3z" />
                </svg>
              </div>
              <div className="login-preview__rail-item">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor">
                  <rect x="4" y="12" width="3.5" height="8" rx="1" />
                  <rect x="10.2" y="7" width="3.5" height="13" rx="1" />
                  <rect x="16.5" y="4" width="3.5" height="16" rx="1" />
                </svg>
              </div>
              <div className="login-preview__rail-item">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2">
                  <circle cx="12" cy="12" r="3" />
                  <path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9c.26.6.79 1 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" />
                </svg>
              </div>
            </div>

            {/* Tablet content area */}
            <div className="login-preview__content">
              <div className="login-preview__heading">
                <span className="login-preview__live-dot" />
                <span>Live Ward Monitoring</span>
              </div>

              <div className="login-preview__rows">
                {PREVIEW_ROWS.map((row) => (
                  <div key={row.bed} className="login-preview__row">
                    <div className="login-preview__bed-col">
                      <svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" className="login-preview__bed-icon">
                        <path d="M2 7v11h2v-3h16v3h2v-6a4 4 0 0 0-4-4H9v4H4V7H2z" />
                        <circle cx="6.5" cy="9.5" r="1.5" />
                      </svg>
                      <div>
                        <div className="login-preview__bed-name">{row.bed}</div>
                        <div className="login-preview__bed-id">{row.id}</div>
                      </div>
                    </div>

                    <div className="login-preview__metric-col">
                      <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="#cf534b" strokeWidth="1.9" className="login-preview__hr-icon">
                        <path d="M12 20.5s-7.5-4.7-9.2-9.7C1.7 7.6 3.8 4.5 7 4.5c2 0 3.7 1.1 5 2.7 1.3-1.6 3-2.7 5-2.7 3.2 0 5.3 3.1 4.2 6.3-1.7 5-9.2 9.7-9.2 9.7z" />
                      </svg>
                      <div>
                        <div className="login-preview__metric-label">HR</div>
                        <div className="login-preview__metric-value">
                          {row.hr} <span>bpm</span>
                        </div>
                      </div>
                    </div>

                    <div className="login-preview__metric-col">
                      <svg viewBox="0 0 24 24" width="19" height="19" fill="none" stroke="#4da872" strokeWidth="1.8" className="login-preview__spo2-icon">
                        <path d="M12 4v7" />
                        <path d="M12 10c-2-1.5-5.5-2.2-7.2.4C3.5 12.4 3 16.2 4 18.8c.7 1.7 3.5 1.8 5.2.6 1.2-.8 1.8-2.4 1.8-4.4V10z" />
                        <path d="M12 10c2-1.5 5.5-2.2 7.2.4 1.3 2 1.8 5.8.8 8.4-.7 1.7-3.5 1.8-5.2.6-1.2-.8-1.8-2.4-1.8-4.4V10z" />
                      </svg>
                      <div>
                        <div className="login-preview__metric-label">SpO2</div>
                        <div className="login-preview__metric-value">{row.spo2}</div>
                      </div>
                    </div>

                    <div className="login-preview__wave-col">
                      <svg viewBox="0 0 128 42" className="login-preview__wave-svg">
                        <polyline
                          points={row.wavePoints}
                          fill="none"
                          stroke={row.waveColor}
                          strokeOpacity="0.32"
                          strokeWidth="5.2"
                          strokeLinecap="round"
                          strokeLinejoin="round"
                        />
                        <polyline
                          points={row.wavePoints}
                          fill="none"
                          stroke={row.waveColor}
                          strokeWidth="2.2"
                          strokeLinecap="round"
                          strokeLinejoin="round"
                        />
                      </svg>
                    </div>
                  </div>
                ))}
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
