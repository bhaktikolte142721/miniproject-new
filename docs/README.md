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
