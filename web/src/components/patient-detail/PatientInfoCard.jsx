export function PatientInfoCard({ patient }) {
  const ageSexText =
    patient.age || patient.sex
      ? `${patient.age ?? '—'} / ${patient.sex ?? '—'}`
      : '—';

  const rows = [
    { label: 'Patient ID', value: patient.patientCode || '—' },
    { label: 'Bed Number', value: patient.bedNumber ? `Bed ${patient.bedNumber}` : 'Unassigned' },
    { label: 'Ward', value: patient.ward || '—' },
    { label: 'Age / Sex', value: ageSexText },
    { label: 'Condition', value: patient.condition || '—' },
    { label: 'Attending Doctor', value: patient.attendingDoctor || '—' },
    { label: 'Notes', value: patient.notes || '—' },
  ];

  return (
    <section className="pd-card" aria-label="Patient information">
      <div className="pd-card__header">
        <div className="pd-section-title-group">
          <span className="pd-section-icon" aria-hidden="true">
            <svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" strokeWidth="1.9">
              <circle cx="12" cy="8" r="3.8" />
              <path d="M5 19.5c1.5-3.4 4-4.8 7-4.8s5.5 1.4 7 4.8" strokeLinecap="round" />
            </svg>
          </span>
          <h2 className="pd-card__title">Patient Information</h2>
        </div>
      </div>

      <dl className="pd-kv-list">
        {rows.map((row) => (
          <div key={row.label} className="pd-kv-list__row">
            <dt className="pd-kv-list__key">{row.label}</dt>
            <dd className="pd-kv-list__val">{row.value}</dd>
          </div>
        ))}
      </dl>
    </section>
  );
}
