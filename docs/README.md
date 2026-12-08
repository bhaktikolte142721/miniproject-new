# SENTINEL-Ward Documentation

## Architectural Principles

- **Single Source of Truth**: Both `web/` and `mobile/` connect to the same `backend/` service and `database/` SQLite store.
- **No Hardcoded Secrets**: All environment-specific ports, secrets, origins, and hardware credentials must live in `.env` or untracked local config headers excluded by `.gitignore`.
- **No Simulated Data**: Telemetry must originate from real device ingestion endpoints or explicit test fixtures during controlled test execution—never silent demo/fake generators in production paths.

## Planned Subsystems

1. **Backend (`backend/`)**: Node.js + Express HTTP API, WebSocket real-time stream, role-based authentication, persistent alerts, and nurse audit trail.
2. **Database (`database/`)**: SQLite persistence for patients, vitals history, alerts, users/roles, and audit logs.
3. **Desktop Web (`web/`)**: Nurse station web interface for live monitoring, alert handling, and patient records.
4. **Hardware Firmware (`firmware/`)**:
   - `pro_mini_node/`: Arduino Pro Mini + nRF24L01 patient sensor node.
   - `esp32_gateway/`: ESP32 + nRF24L01 Wi-Fi gateway forwarding telemetry to the backend.
5. **Mobile App (`mobile/`)**: Flutter client consuming the same backend APIs and real-time feed.

## Sessions and ward permissions

The browser uses an HttpOnly, SameSite session cookie. In production it is also Secure, and the Railway container serves the website, API and WebSocket on one origin. For local development, start the backend and Vite separately. Vite proxies `/api` and `/ws` to `http://127.0.0.1:3000` by default. Set `SENTINEL_DEV_API_TARGET` in `web/.env` to use a different development backend. The Flutter app continues to use bearer tokens.

The default single-ward configuration preserves shared nurse access. For multi-ward deployments, first assign each nurse a ward using `PATCH /api/users/:id/ward` with `{ "ward": "Ward A" }` as an administrator, then set `ENFORCE_WARD_SCOPE=true`. Ward names must match patient records. Unassigned nurses cannot access clinical data in this mode. Admins retain access across wards and manage device assignments and patient transfers.

Each telemetry gateway needs its own ingest key. Register the sensor under that gateway and assign the sensor to the patient before accepting readings.
