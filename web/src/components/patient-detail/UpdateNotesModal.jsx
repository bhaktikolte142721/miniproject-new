import { useEffect, useState } from 'react';

export function UpdateNotesModal({
  isOpen,
  initialNotes = '',
  isSaving = false,
  errorMessage = '',
  onSave,
  onClose,
}) {
  const [notes, setNotes] = useState(initialNotes || '');

  useEffect(() => {
    if (isOpen) {
      setNotes(initialNotes || '');
    }
  }, [isOpen, initialNotes]);

  if (!isOpen) return null;

  function handleSubmit(event) {
    event.preventDefault();
    onSave(notes.trim() === '' ? null : notes.trim());
  }

  return (
    <div className="dash-modal-backdrop" role="dialog" aria-modal="true" aria-label="Update patient notes">
      <div className="dash-modal pd-notes-modal">
        <div className="dash-modal__header">
          <div>
            <h2 className="dash-modal__title">Update Patient Notes</h2>
            <p className="dash-modal__subtitle">
              Saved directly to SQLite and logged in the nurse audit trail.
            </p>
          </div>
          <button
            type="button"
            className="dash-modal__close"
            onClick={onClose}
            aria-label="Close update notes dialog"
            disabled={isSaving}
          >
            &times;
          </button>
        </div>

        <form className="dash-modal__body" onSubmit={handleSubmit}>
          {errorMessage && (
            <div className="dash-inline-error" role="alert">
              {errorMessage}
            </div>
          )}

          <label className="pd-notes-label" htmlFor="pd-notes-textarea">
            Clinical / Ward Notes (max 1000 characters)
          </label>
          <textarea
            id="pd-notes-textarea"
            className="pd-notes-textarea"
            rows={5}
            maxLength={1000}
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            placeholder="Enter ward observation or care notes..."
            disabled={isSaving}
          />

          <div className="pd-notes-actions">
            <button
              type="button"
              className="dash-btn-view"
              onClick={onClose}
              disabled={isSaving}
            >
              Cancel
            </button>
            <button
              type="submit"
              className="dash-btn-ack"
              disabled={isSaving}
            >
              {isSaving ? 'Saving...' : 'Save Notes'}
            </button>
          </div>
        </form>
      </div>
    </div>
  );
}
