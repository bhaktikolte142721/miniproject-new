# SENTINEL-Ward Alarm Sounds

- `critical.mp3` — Primary critical ward alarm audio (urgent 3-pulse clinical triad, locally encoded MPEG-1 Layer III, 44.1 kHz, 128 kbps).
- `warning.mp3` — Primary warning telemetry audio (softer dual sine chime, locally encoded MPEG-1 Layer III, 44.1 kHz, 128 kbps).
- `notification.mp3` — Single confirmation / low-urgency notification chime (locally encoded MPEG-1 Layer III, 44.1 kHz, 128 kbps).
- Automatic fallback: if a browser fails to load or decode any `.mp3` asset, `web/src/services/alarmAudio.js` automatically falls back to Web Audio API tone synthesis.
