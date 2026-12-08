import { useEffect, useRef, useState } from 'react';
import { addHardwareBed } from '../../services/wardService.js';

const fields = [
  { name: 'nodeUid', label: 'Sensor UID', maxLength: 80, minLength: 2 },
  { name: 'bedNumber', label: 'Bed number', maxLength: 32 },
  { name: 'ward', label: 'Ward', maxLength: 80 },
  { name: 'patientCode', label: 'Patient code', maxLength: 64 },
  { name: 'fullName', label: 'Patient name', maxLength: 120, minLength: 2 },
];

export function AddHardwareBedDialog({ gateways, initialValues, onAdded, onClose }) {
  const dialog = useRef(null);
  const [saving, setSaving] = useState(false);
  const [errorMessage, setErrorMessage] = useState('');

  useEffect(() => {
    const element = dialog.current;
    element.showModal();
    return () => element.close();
  }, []);

  async function handleSubmit(event) {
    event.preventDefault();
    if (saving) return;
    const values = Object.fromEntries(new FormData(event.currentTarget));
    setErrorMessage('');
    setSaving(true);
    try {
      const result = await addHardwareBed({
        ...values,
        gatewayId: Number(values.gatewayId),
      });
      onAdded(result.patient);
    } catch (error) {
      setErrorMessage(error.message || 'Unable to register the hardware bed.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <dialog
      ref={dialog}
      className="dash-modal hardware-bed-dialog"
      aria-labelledby="hardware-bed-title"
      onCancel={(event) => {
        event.preventDefault();
        if (!saving) onClose();
      }}
    >
      <header className="dash-modal__header">
        <h2 className="dash-modal__title" id="hardware-bed-title">Add Hardware Bed</h2>
        <button type="button" className="dash-modal__close" aria-label="Close" onClick={onClose} disabled={saving}>
          &times;
        </button>
      </header>

      <form className="dash-modal__body hardware-bed-form" onSubmit={handleSubmit}>
        {errorMessage && <p className="dash-inline-error" role="alert">{errorMessage}</p>}
        <fieldset disabled={saving}>
          <label>
            ESP32 gateway
            <select name="gatewayId" defaultValue={initialValues.gatewayId || ''} required>
              <option value="">Select a gateway</option>
              {gateways.map(({ id, deviceUid }) => <option key={id} value={id}>{deviceUid}</option>)}
            </select>
          </label>
          {fields.map(({ name, label, maxLength, minLength }) => (
            <label key={name}>
              {label}
              <input name={name} defaultValue={initialValues[name] || ''} required maxLength={maxLength} minLength={minLength} />
            </label>
          ))}
        </fieldset>
        <div className="pd-notes-actions">
          <button type="button" className="dash-btn-view" onClick={onClose} disabled={saving}>Cancel</button>
          <button type="submit" className="dash-btn-ack" disabled={saving || gateways.length === 0}>
            {saving ? 'Registering…' : 'Register Bed'}
          </button>
        </div>
      </form>
    </dialog>
  );
}
