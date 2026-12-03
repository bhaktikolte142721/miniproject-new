export function VitalSparkline({ values = [], tone = 'normal', isNoSignal = false }) {
  const numericValues = values.filter((v) => typeof v === 'number' && Number.isFinite(v));

  if (isNoSignal || numericValues.length === 0) {
    return (
      <div className="dash-spark dash-spark--no-signal" aria-hidden="true">
        <span className="dash-spark__dash" />
        <span className="dash-spark__placeholder">No recent data</span>
        <span className="dash-spark__dash" />
      </div>
    );
  }

  if (numericValues.length === 1) {
    return (
      <div className={`dash-spark dash-spark--${tone} dash-spark--single`} aria-hidden="true">
        <span className="dash-spark__single-line" />
        <span className="dash-spark__placeholder">Awaiting trend</span>
      </div>
    );
  }

  const width = 132;
  const height = 24;
  const padY = 4;
  const series = numericValues;
  const minVal = Math.min(...series);
  const maxVal = Math.max(...series);
  const span = maxVal - minVal;

  const coords = series.map((val, idx) => {
    const x = (idx * width) / (series.length - 1);
    const normalized = span === 0 ? 0.5 : (val - minVal) / span;
    const y = height - padY - normalized * (height - padY * 2);
    return { x, y };
  });

  const points = coords.map((p) => `${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' ');
  const last = coords[coords.length - 1];

  const strokeColor =
    tone === 'critical' ? '#cf3f36' : tone === 'warning' ? '#c98816' : '#248f52';

  return (
    <div className={`dash-spark dash-spark--${tone}`} aria-hidden="true">
      <svg viewBox={`0 0 ${width} ${height}`} className="dash-spark__svg" preserveAspectRatio="none">
        <polyline
          points={points}
          fill="none"
          stroke={strokeColor}
          strokeWidth="1.75"
          strokeLinecap="round"
          strokeLinejoin="round"
        />
        <circle cx={last.x.toFixed(1)} cy={last.y.toFixed(1)} r="2.2" fill={strokeColor} />
      </svg>
    </div>
  );
}
