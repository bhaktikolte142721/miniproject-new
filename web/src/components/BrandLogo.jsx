export function BrandLogo({ compact = false }) {
  return (
    <div className={compact ? 'brand-logo brand-logo--compact' : 'brand-logo'}>
      <div className="brand-logo__mark" aria-hidden="true">
        <svg viewBox="0 0 64 58" className="brand-logo__svg">
          {/* Wireless arcs above heart */}
          <path
            d="M36 12 C42 9, 49 12, 52 18"
            fill="none"
            stroke="#efb034"
            strokeWidth="3.2"
            strokeLinecap="round"
          />
          <path
            d="M39 5 C48 1, 57 5, 61 14"
            fill="none"
            stroke="#efb034"
            strokeWidth="3.2"
            strokeLinecap="round"
          />
          {/* Heart outline */}
          <path
            d="M27 51 C27 51, 6 38.5, 6 22.5 C6 14.8, 12 9, 19.2 9 C23.3 9, 26.2 11.1, 27.5 13.5 C28.8 11.1, 31.7 9, 35.8 9 C43 9, 49 14.8, 49 22.5 C49 38.5, 28 51, 27 51 Z"
            fill="none"
            stroke="currentColor"
            strokeWidth="3.2"
            strokeLinejoin="round"
          />
          {/* ECG pulse waveform inside heart */}
          <polyline
            points="10,27 19,27 22.5,19 26.5,35.5 31,15.5 35,31.5 38,27 45.5,27"
            fill="none"
            stroke="#efb034"
            strokeWidth="2.8"
            strokeLinecap="round"
            strokeLinejoin="round"
          />
        </svg>
      </div>

      <span className="brand-logo__divider" aria-hidden="true" />

      <div className="brand-logo__text">
        <div className="brand-logo__title">
          <span className="brand-logo__title-primary">SENTINEL-</span>
          <span className="brand-logo__title-accent">Ward</span>
        </div>
        {!compact && (
          <div className="brand-logo__subtitle">REAL-TIME PATIENT MONITORING</div>
        )}
      </div>
    </div>
  );
}
