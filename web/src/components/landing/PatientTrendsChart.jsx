import { useMemo } from 'react';

const HR_TICKS = [
  { y: 25, value: 140, label: '140' },
  { y: 65, value: 120, label: '120' },
  { y: 105, value: 100, label: '100' },
  { y: 145, value: 80, label: '80' },
  { y: 185, value: 60, label: '60' },
];

const SPO2_TICKS = [
  { y: 25, value: 100, label: '100' },
  { y: 57, value: 98, label: '98' },
  { y: 89, value: 96, label: '96' },
  { y: 121, value: 94, label: '94' },
  { y: 153, value: 92, label: '92' },
  { y: 185, value: 90, label: '90' },
];

const X_MIN = 58;
const X_MAX = 690;
const Y_TOP = 25;
const Y_BOTTOM = 185;

function clamp(num, min, max) {
  return Math.min(max, Math.max(min, num));
}

function mapHrToY(hr) {
  const clamped = clamp(hr, 60, 140);
  const ratio = (clamped - 60) / (140 - 60);
  return Y_BOTTOM - ratio * (Y_BOTTOM - Y_TOP);
}

function mapSpo2ToY(spo2) {
  const clamped = clamp(spo2, 90, 100);
  const ratio = (clamped - 90) / (100 - 90);
  return Y_BOTTOM - ratio * (Y_BOTTOM - Y_TOP);
}

function buildSmoothPath(points) {
  if (points.length === 0) return '';
  if (points.length === 1) return `M${points[0].x.toFixed(1)},${points[0].y.toFixed(1)}`;

  let d = `M${points[0].x.toFixed(1)},${points[0].y.toFixed(1)}`;
  for (let i = 0; i < points.length - 1; i += 1) {
    const p0 = points[i];
    const p1 = points[i + 1];
    const midX = (p0.x + p1.x) / 2;
    d += ` C${midX.toFixed(1)},${p0.y.toFixed(1)} ${midX.toFixed(1)},${p1.y.toFixed(1)} ${p1.x.toFixed(1)},${p1.y.toFixed(1)}`;
  }
  return d;
}

function buildAreaPath(linePath, points) {
  if (!linePath || points.length < 2) return '';
  const first = points[0];
  const last = points[points.length - 1];
  return `${linePath} L${last.x.toFixed(1)},${Y_BOTTOM} L${first.x.toFixed(1)},${Y_BOTTOM} Z`;
}

function formatAxisTime(ms) {
  return new Date(ms).toLocaleTimeString('en-GB', {
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

export function PatientTrendsChart({
  bedNumber = null,
  vitals = [],
  range = '1h',
  onRangeChange,
  isAuthenticated = false,
  isLoading = false,
}) {
  const { hrPoints, spo2Points, xLabels } = useMemo(() => {
    const valid = vitals
      .filter((v) => v && v.recordedAt && (v.heartRate != null || v.spo2 != null))
      .map((v) => ({ ...v, ts: Date.parse(v.recordedAt) }))
      .filter((v) => !Number.isNaN(v.ts))
      .sort((a, b) => a.ts - b.ts);

    const hoursByRange = { '1h': 1, '6h': 6, '24h': 24 };
    const spanMs = (hoursByRange[range] || 1) * 3600_000;
    const endMs = valid.length > 0 ? valid[valid.length - 1].ts : Date.now();
    const startMs =
      valid.length > 1 && valid[valid.length - 1].ts - valid[0].ts > spanMs * 0.25
        ? Math.min(valid[0].ts, endMs - spanMs)
        : endMs - spanMs;
    const totalSpan = Math.max(60_000, endMs - startMs);

    const labels = [];
    for (let i = 0; i <= 6; i += 1) {
      const t = startMs + (i * totalSpan) / 6;
      labels.push({
        x: X_MIN + (i * (X_MAX - X_MIN)) / 6,
        label: formatAxisTime(t),
      });
    }

    const toX = (ts) => {
      if (valid.length === 1) return (X_MIN + X_MAX) / 2;
      const clampedTs = clamp(ts, startMs, endMs);
      return X_MIN + ((clampedTs - startMs) / totalSpan) * (X_MAX - X_MIN);
    };

    const hrs = valid
      .filter((v) => typeof v.heartRate === 'number')
      .map((v) => ({ x: toX(v.ts), y: mapHrToY(v.heartRate) }));
    const spo2s = valid
      .filter((v) => typeof v.spo2 === 'number')
      .map((v) => ({ x: toX(v.ts), y: mapSpo2ToY(v.spo2) }));

    return { hrPoints: hrs, spo2Points: spo2s, xLabels: labels };
  }, [vitals, range]);

  const hrPath = useMemo(() => buildSmoothPath(hrPoints), [hrPoints]);
  const hrArea = useMemo(() => buildAreaPath(hrPath, hrPoints), [hrPath, hrPoints]);
  const spo2Path = useMemo(() => buildSmoothPath(spo2Points), [spo2Points]);
  const spo2Area = useMemo(() => buildAreaPath(spo2Path, spo2Points), [spo2Path, spo2Points]);

  const hasChartData = hrPoints.length > 0 || spo2Points.length > 0;

  let emptyMessage = '';
  if (!isAuthenticated) {
    emptyMessage = 'Sign in to view live patient vital trends.';
  } else if (isLoading) {
    emptyMessage = 'Loading vital trend history...';
  } else if (!hasChartData) {
    emptyMessage = 'No historical vital readings available for this window.';
  }

  return (
    <div className="landing-trends-wrap">
      <div className="landing-section__header-row">
        <div className="landing-section__heading-group">
          <span className="landing-section__icon-badge" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor" strokeWidth="2.1">
              <polyline points="3 17 9 11 13 15 21 7" strokeLinecap="round" strokeLinejoin="round" />
              <polyline points="16 7 21 7 21 12" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </span>
          <div>
            <h2 className="landing-section__title">Patient Trends</h2>
            <p className="landing-section__subtitle">
              {bedNumber ? (
                <>
                  HR and SpO<sub>2</sub> over time for Bed {bedNumber}.
                </>
              ) : (
                <>
                  HR and SpO<sub>2</sub> over time across monitored telemetry.
                </>
              )}
            </p>
          </div>
        </div>

        <div className="landing-range-tabs" role="tablist" aria-label="Trend time window">
          {[
            { id: '1h', label: '1 Hour' },
            { id: '6h', label: '6 Hours' },
            { id: '24h', label: '24 Hours' },
          ].map((tab) => (
            <button
              key={tab.id}
              type="button"
              role="tab"
              aria-selected={range === tab.id}
              className={
                range === tab.id
                  ? 'landing-range-tabs__btn landing-range-tabs__btn--active'
                  : 'landing-range-tabs__btn'
              }
              onClick={() => onRangeChange?.(tab.id)}
            >
              {tab.label}
            </button>
          ))}
        </div>
      </div>

      <div className="landing-card landing-trends-card">
        <div className="landing-trends-card__canvas">
          <svg
            viewBox="0 0 760 226"
            className="landing-trends-card__svg"
            role="img"
            aria-label="HR and SpO2 dual-axis trend chart"
          >
            <defs>
              <linearGradient id="landingHrFill" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stopColor="rgba(242, 179, 52, 0.24)" />
                <stop offset="100%" stopColor="rgba(242, 179, 52, 0.0)" />
              </linearGradient>
              <linearGradient id="landingSpo2Fill" x1="0" y1="0" x2="0" y2="1">
                <stop offset="0%" stopColor="rgba(26, 140, 216, 0.2)" />
                <stop offset="100%" stopColor="rgba(26, 140, 216, 0.0)" />
              </linearGradient>
            </defs>

            {HR_TICKS.map((tick) => (
              <line
                key={tick.label}
                x1={X_MIN}
                y1={tick.y}
                x2={X_MAX}
                y2={tick.y}
                stroke="#e9e4dc"
                strokeWidth="1"
              />
            ))}

            <text
              x="16"
              y="108"
              transform="rotate(-90 16 108)"
              textAnchor="middle"
              className="landing-chart__axis-title"
            >
              HR (BPM)
            </text>
            {HR_TICKS.map((tick) => (
              <text
                key={`hr-${tick.label}`}
                x="48"
                y={tick.y + 4}
                textAnchor="end"
                className="landing-chart__tick"
              >
                {tick.label}
              </text>
            ))}

            <text
              x="744"
              y="108"
              transform="rotate(90 744 108)"
              textAnchor="middle"
              className="landing-chart__axis-title"
            >
              SpO₂ (%)
            </text>
            {SPO2_TICKS.map((tick) => (
              <text
                key={`spo2-${tick.label}`}
                x="700"
                y={tick.y + 4}
                textAnchor="start"
                className="landing-chart__tick"
              >
                {tick.label}
              </text>
            ))}

            {xLabels.map((item, idx) => (
              <text
                key={`${item.label}-${idx}`}
                x={item.x}
                y="208"
                textAnchor="middle"
                className="landing-chart__tick"
              >
                {item.label}
              </text>
            ))}

            {spo2Area && <path d={spo2Area} fill="url(#landingSpo2Fill)" />}
            {hrArea && <path d={hrArea} fill="url(#landingHrFill)" />}

            {spo2Path && (
              <path
                d={spo2Path}
                fill="none"
                stroke="#1a8cd8"
                strokeWidth="2.6"
                strokeLinecap="round"
              />
            )}

            {hrPath && (
              <path
                d={hrPath}
                fill="none"
                stroke="#f2b334"
                strokeWidth="2.6"
                strokeLinecap="round"
              />
            )}

            {spo2Points.map((pt, idx) => {
              const isPeak = idx === spo2Points.length - 1 || idx === Math.floor(spo2Points.length / 2);
              return (
                <g key={`sd-${idx}`}>
                  {isPeak && <circle cx={pt.x} cy={pt.y} r="7" fill="#1a8cd8" opacity="0.22" />}
                  <circle
                    cx={pt.x}
                    cy={pt.y}
                    r={isPeak ? 4.2 : 3.4}
                    fill="#ffffff"
                    stroke="#1a8cd8"
                    strokeWidth="2.4"
                  />
                </g>
              );
            })}

            {hrPoints.map((pt, idx) => {
              const isPeak = idx === hrPoints.length - 1 || idx === Math.floor(hrPoints.length / 2);
              return (
                <g key={`hd-${idx}`}>
                  {isPeak && <circle cx={pt.x} cy={pt.y} r="7" fill="#f2b334" opacity="0.24" />}
                  <circle
                    cx={pt.x}
                    cy={pt.y}
                    r={isPeak ? 4.2 : 3.4}
                    fill="#ffffff"
                    stroke="#f2b334"
                    strokeWidth="2.4"
                  />
                </g>
              );
            })}
          </svg>

          {emptyMessage && (
            <div className="landing-trends-card__empty" role="status">
              <span>{emptyMessage}</span>
            </div>
          )}
        </div>

        <div className="landing-trends-card__legend">
          <span className="landing-trends-card__legend-item">
            <span className="landing-trends-card__dot landing-trends-card__dot--hr" />
            HR (BPM)
          </span>
          <span className="landing-trends-card__legend-item">
            <span className="landing-trends-card__dot landing-trends-card__dot--spo2" />
            SpO<sub>2</sub> (%)
          </span>
        </div>
      </div>
    </div>
  );
}
