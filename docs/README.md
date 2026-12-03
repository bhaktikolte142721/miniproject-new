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

## Authorization & RBAC Scope (Single-Ward Model)

- **Role Separation:** User management (`/api/users`), admin diagnostics (`/api/health/details`), and hardware device registration/updates (`/api/devices` `POST`/`PATCH`) require the `admin` role. Clinical ward endpoints (`/api/patients`, `/api/vitals`, `/api/alerts`, `/api/activity`, `/ws`) require an active authenticated `nurse` or `admin` user.
- **Accepted Single-Ward Assumption:** SENTINEL-Ward is designed for a single monitored clinical ward where on-duty nurses and charge admins require shared visibility and cross-coverage across all ward patients and alarms.
- **Architectural Limitation:** Authenticated `nurse` accounts are not currently isolated by per-ward or per-nurse patient assignment (`ward_id` / assignment table scoping). Multi-ward or multi-tenant hospital deployments should add explicit ward-membership / patient-assignment authorization checks on REST endpoints and WebSocket room subscriptions.
