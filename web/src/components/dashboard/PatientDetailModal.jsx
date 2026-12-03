import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { fetchPatientDetails, fetchPatientVitals } from '../../services/wardService.js';

export function PatientDetailModal({ patientId, onClose }) {
  const navigate = useNavigate();
  const [patient, setPatient] = useState(null);
  const [vitals, setVitals] = useState([]);
  const [isLoading, setIsLoading] = useState(true);
  const [errorMessage, setErrorMessage] = useState('');

  useEffect(() => {
    if (!patientId) return;
    let active = true;
    setIsLoading(true);
    setErrorMessage('');

    Promise.all([fetchPatientDetails(patientId), fetchPatientVitals(patientId, 12)])
      .then(([pRes, vRes]) => {
        if (!active) return;
        setPatient(pRes.patient);
        setVitals(vRes.vitals || []);
      })
      .catch((err) => {
        if (!active) return;
        setErrorMessage(err.message || 'Unable to load patient details.');
      })
      .finally(() => {
        if (active) setIsLoading(false);
      });

    return () => {
      active = false;
    };
  }, [patientId]);

  if (!patientId) return null;

  return (
    <div className="dash-modal-backdrop" role="dialog" aria-modal="true" aria-label="Patient vital details">
      <div className="dash-modal">
        <div className="dash-modal__header">
          <div>
            <h2 className="dash-modal__title">
              {patient ? patient.fullName : 'Patient Details'}
            </h2>
            {patient && (
              <p className="dash-modal__subtitle">
                {patient.patientCode} &middot; {patient.ward} &middot;{' '}
                {patient.bedNumber ? `Bed ${patient.bedNumber}` : 'Unassigned bed'}
              </p>
            )}
          </div>
          <button
            type="button"
            className="dash-modal__close"
            onClick={onClose}
            aria-label="Close patient details"
          >
            &times;
          </button>
        </div>

        <div className="dash-modal__body">
          {isLoading && <p className="dash-modal__state">Loading patient telemetry...</p>}
          {errorMessage && (
            <div className="dash-inline-error" role="alert">
              {errorMessage}
            </div>
          )}

          {!isLoading && !errorMessage && patient && (
            <>
              <div className="dash-modal__meta-grid">
                <div>
                  <span>Assigned Device:</span>{' '}
                  <strong>
                    {patient.assignedDevice
                      ? `${patient.assignedDevice.deviceName} (${patient.assignedDevice.deviceUid})`
                      : 'None assigned'}
                  </strong>
                </div>
                <div>
                  <span>Active Alerts:</span> <strong>{patient.activeAlertCount}</strong>
                </div>
                <div className="dash-modal__open-wrap">
                  <button
                    type="button"
                    className="hs-view-patient-btn"
                    onClick={() => {
                      onClose?.();
                      navigate(`/patients/${patient.id}`);
                    }}
                  >
                    Open Full Patient Detail &rarr;
                  </button>
                </div>
              </div>

              <h3 className="dash-modal__section-title">Recent Vital Readings</h3>
              {vitals.length === 0 ? (
                <p className="dash-modal__state">No historical vital readings recorded for this patient yet.</p>
              ) : (
                <div className="dash-modal__table-wrap">
                  <table className="dash-modal__table">
                    <thead>
                      <tr>
                        <th>Recorded At</th>
                        <th>HR (bpm)</th>
                        <th>SpO<sub>2</sub> (%)</th>
                        <th>Telemetry</th>
                        <th>Clinical Status</th>
                      </tr>
                    </thead>
                    <tbody>
                      {vitals.map((v) => (
                        <tr key={v.id}>
                          <td>{new Date(v.recordedAt).toLocaleString()}</td>
                          <td>{v.heartRate ?? '--'}</td>
                          <td>{v.spo2 !== null && v.spo2 !== undefined ? `${v.spo2}%` : '--'}</td>
                          <td>{v.telemetryStatus}</td>
                          <td>{v.clinicalStatus}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  );
}
