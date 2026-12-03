export function PatientVitalTrendsCard({
  vitals = [],
  timeRange = '1h',
  onChangeTimeRange,
  isLoading = false,
  title = 'Vital Trends',
  emptyMessage = 'No historical vital readings recorded within the selected time window.',
}) {
  // Reverse API order (newest-first) to chronological left-to-right
  const points = [...vitals]
    .filter((v) => v.recordedAt && (v.heartRate != null || v.spo2 != null))
    .reverse();

  const hrPoints = points.filter((v) => typeof v.heartRate === 'number' && Number.isFinite(v.heartRate));
  const spo2Points = points.filter((v) => typeof v.spo2 === 'number' && Number.isFinite(v.spo2));

  const plotLeft = 52;
  const plotRight = 500;
  const plotTop = 18;
  const plotBottom = 166;
  const plotWidth = plotRight - plotLeft;
  const plotHeight = plotBottom - plotTop;

  const hrValues = hrPoints.map((v) => v.heartRate);
  const hrMin = hrValues.length ? Math.min(60, Math.floor(Math.min(...hrValues) / 10) * 10) : 60;
  const hrMax = hrValues.length ? Math.max(140, Math.ceil(Math.max(...hrValues) / 10) * 10) : 140;

  const spo2Values = spo2Points.map((v) => v.spo2);
  const spo2Min = spo2Values.length ? Math.min(90, Math.floor(Math.min(...spo2Values) / 2) * 2) : 90;
  const spo2Max = 100;

  const minTime = points.length ? Date.parse(points[0].recordedAt) : 0;
  const maxTime = points.length ? Date.parse(points[points.length - 1].recordedAt) : 1;
  const timeSpan = Math.max(1, maxTime - minTime);

  function mapX(iso, idx, total) {
    if (total <= 1 || maxTime === minTime) {
      return plotLeft + plotWidth / 2;
    }
    const t = Date.parse(iso);
    if (!Number.isNaN(t)) {
      return plotLeft + ((t - minTime) / timeSpan) * plotWidth;
    }
    return plotLeft + (idx / (total - 1)) * plotWidth;
  }

  function mapHrY(val) {
    const span = Math.max(1, hrMax - hrMin);
    return plotBottom - ((val - hrMin) / span) * plotHeight;
  }

  function mapSpo2Y(val) {
    const span = Math.max(1, spo2Max - spo2Min);
    return plotBottom - ((val - spo2Min) / span) * plotHeight;
  }

  const hrCoords = hrPoints.map((v, idx) => ({
    x: mapX(v.recordedAt, idx, hrPoints.length),
    y: mapHrY(v.heartRate),
  }));

  const spo2Coords = spo2Points.map((v, idx) => ({
    x: mapX(v.recordedAt, idx, spo2Points.length),
    y: mapSpo2Y(v.spo2),
  }));

  const hrLinePoints = hrCoords.map((c) => `${c.x.toFixed(1)},${c.y.toFixed(1)}`).join(' ');
  const spo2LinePoints = spo2Coords.map((c) => `${c.x.toFixed(1)},${c.y.toFixed(1)}`).join(' ');

  const xLabelIndices =
    points.length <= 1
      ? [0]
      : points.length <= 5
        ? points.map((_, i) => i)
        : [0, Math.floor(points.length / 4), Math.floor(points.length / 2), Math.floor((3 * points.length) / 4), points.length - 1];

  const hrTickVals = [hrMax, Math.round((hrMax + hrMin) / 2), hrMin];
  const spo2TickVals = [spo2Max, Math.round((spo2Max + spo2Min) / 2), spo2Min];

  return (
    <section className="pd-card" aria-label="Vital trends">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="2">
              <polyline points="3 17 9 11 13 15 21 7" strokeLinecap="round" strokeLinejoin="round" />
              <polyline points="16 7 21 7 21 12" strokeLinecap="round" strokeLinejoin="round" />
            </svg>
          </span>
          <h2 className="pd-card__title">{title}</h2>
        </div>

        <div className="landing-range-tabs pd-range-tabs" role="tablist" aria-label="Trend range">
          {[
            { id: '1h', label: '1 Hour' },
            { id: '6h', label: '6 Hours' },
            { id: '24h', label: '24 Hours' },
          ].map((tab) => (
            <button
              key={tab.id}
              type="button"
              role="tab"
              aria-selected={timeRange === tab.id}
              className={
                timeRange === tab.id
                  ? 'landing-range-tabs__btn landing-range-tabs__btn--active'
                  : 'landing-range-tabs__btn'
              }
              onClick={() => onChangeTimeRange(tab.id)}
            >
              {tab.label}
            </button>
          ))}
        </div>
      </div>

      {isLoading ? (
        <div className="pd-empty-state" role="status">
          Loading vital trends...
        </div>
      ) : points.length === 0 ? (
        <div className="pd-empty-state">
          {emptyMessage}
        </div>
      ) : (
        <>
          <svg viewBox="0 0 554 198" className="pd-trends-svg" role="img" aria-label="Historical HR and SpO2 chart">
            {/* Grid lines */}
            {hrTickVals.map((val, idx) => {
              const y = plotTop + (idx * plotHeight) / 2;
              return (
                <line
                  key={`g-${idx}`}
                  x1={plotLeft}
                  y1={y}
                  x2={plotRight}
                  y2={y}
                  stroke="#e9e3d9"
                  strokeWidth="1"
                />
              );
            })}

            {/* Left Y-axis (HR) */}
            <text x="14" y="92" transform="rotate(-90 14 92)" textAnchor="middle" className="landing-chart__axis-title">
              HR (bpm)
            </text>
            {hrTickVals.map((val, idx) => {
              const y = plotTop + (idx * plotHeight) / 2;
              return (
                <text key={`ht-${idx}`} x={plotLeft - 8} y={y + 4} textAnchor="end" className="landing-chart__tick">
                  {val}
                </text>
              );
            })}

            {/* Right Y-axis (SpO2) */}
            <text x="540" y="92" transform="rotate(90 540 92)" textAnchor="middle" className="landing-chart__axis-title">
              SpO₂ (%)
            </text>
            {spo2TickVals.map((val, idx) => {
              const y = plotTop + (idx * plotHeight) / 2;
              return (
                <text key={`st-${idx}`} x={plotRight + 8} y={y + 4} textAnchor="start" className="landing-chart__tick">
                  {val}
                </text>
              );
            })}

            {/* X-axis timestamps */}
            {xLabelIndices.map((idx) => {
              const p = points[idx];
              const x = mapX(p.recordedAt, idx, points.length);
              const label = new Date(p.recordedAt).toLocaleTimeString([], {
                hour: '2-digit',
                minute: '2-digit',
              });
              return (
                <text key={`xt-${idx}`} x={x} y="186" textAnchor="middle" className="landing-chart__tick">
                  {label}
                </text>
              );
            })}

            {/* SpO2 polyline */}
            {spo2Coords.length >= 2 && (
              <polyline
                points={spo2LinePoints}
                fill="none"
                stroke="#1a8cd8"
                strokeWidth="2.4"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            )}
            {spo2Coords.map((c, idx) => (
              <circle
                key={`sc-${idx}`}
                cx={c.x}
                cy={c.y}
                r="3.4"
                fill="#ffffff"
                stroke="#1a8cd8"
                strokeWidth="2.2"
              />
            ))}

            {/* HR polyline */}
            {hrCoords.length >= 2 && (
              <polyline
                points={hrLinePoints}
                fill="none"
                stroke="#f2b334"
                strokeWidth="2.4"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            )}
            {hrCoords.map((c, idx) => (
              <circle
                key={`hc-${idx}`}
                cx={c.x}
                cy={c.y}
                r="3.4"
                fill="#ffffff"
                stroke="#f2b334"
                strokeWidth="2.2"
              />
            ))}
          </svg>

          <div className="landing-trends-card__legend">
            <span className="landing-trends-card__legend-item">
              <span className="landing-trends-card__dot landing-trends-card__dot--hr" />
              HR (bpm)
            </span>
            <span className="landing-trends-card__legend-item">
              <span className="landing-trends-card__dot landing-trends-card__dot--spo2" />
              SpO<sub>2</sub> (%)
            </span>
          </div>
        </>
      )}
    </section>
  );
}
