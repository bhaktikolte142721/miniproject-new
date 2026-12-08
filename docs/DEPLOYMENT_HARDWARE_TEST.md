# SENTINEL-Ward Railway Deployment & Hardware Test Guide

## Architecture Overview

```text
ESP32 Hardware
   ↓ (Wi-Fi / Internet / HTTPS)
Public HTTPS Railway Service (React site + Express API + WebSocket)
   ↓
Persistent SQLite Volume (/data/sentinel_ward.db)
   ↓
Vitals / Clinical Thresholds / Alerts / Audit Trail
```

Railway container filesystems are ephemeral on restarts and redeploys. Therefore, SQLite **must** be mounted on a **Railway Volume** at `/data` with `DATABASE_PATH=/data/sentinel_ward.db`.

---

## Railway Configuration Files

- [Dockerfile](../Dockerfile) — Builds the React site in a Node.js 24 build stage and serves it from the same HTTPS origin as the Express API and WebSocket. The runtime includes the backend dependencies, migrations and compiled web assets.
- [railway.toml](../railway.toml) — Configures Railway `DOCKERFILE` builder, `/api/health` health check, `ON_FAILURE` restart policy, and `numReplicas = 1` (required for single-writer SQLite volume safety).
- [.dockerignore](../.dockerignore) — Excludes local environment files, databases, dependencies, mobile sources, and firmware from the container build context.

---

## Required Railway Service Variables

Configure these in **Railway Service → Variables** (never commit real secrets to GitHub):

```dotenv
NODE_ENV=production
HOST=0.0.0.0
DATABASE_PATH=/data/sentinel_ward.db
JWT_SECRET=<strong-random-secret>
JWT_EXPIRES_IN=8h
TELEMETRY_STALE_SECONDS=30
```

> Note: Railway automatically injects `PORT` at runtime (`backend/src/config/env.js` reads `process.env.PORT`). Do not hardcode `PORT=3000` in Railway variables unless matching your Railway Networking target port.

---

## Manual GitHub + Railway Dashboard Steps

1. **Initialize Git & Push to a Private/Personal GitHub Repository** (do not commit `.env`, `backend/.env`, `web/.env`, or `database/data/*.db`, all already ignored by `.gitignore`):
   ```powershell
   git init
   git add .
   git status   # verify NO .env or .db files are staged
   git commit -m "SENTINEL-Ward backend ready for Railway deployment"
   git branch -M main
   git remote add origin <your-github-repo-url>
   git push -u origin main
   ```
2. **Create a Railway Project**:
   - Sign in at Railway and select **New Project → Deploy from GitHub repo**.
   - Select your SENTINEL-Ward repository (keep Root Directory at repo root `/` so both `Dockerfile` and `database/migrations/` are accessible).
3. **Attach Persistent Volume for SQLite**:
   - Open your service in Railway → **+ New / Add Volume** (or **Settings → Volumes**).
   - Set **Mount Path** to: `/data`
   - Ensure `numReplicas` stays `1` (already configured in `railway.toml`).
4. **Add Environment Variables**:
   - In **Service → Variables**, add `NODE_ENV`, `HOST`, `DATABASE_PATH=/data/sentinel_ward.db`, `JWT_SECRET`, `JWT_EXPIRES_IN=8h`, and `TELEMETRY_STALE_SECONDS=30`.
5. **Generate Public HTTPS Domain**:
   - Open **Service → Settings → Networking → Public Networking → Generate Domain**.
   - Railway provisions a public HTTPS URL. Open that URL in the browser for the nurse dashboard. Browser cookies require the site, `/api`, and `/ws` on a common origin. A separate frontend host needs same-origin forwarding for both backend paths.
6. **Verify Health Endpoint**:
   - Visit `https://<your-railway-domain>/api/health` and confirm HTTP `200` and `"ok": true`. Admins can check the migration count at `/api/health/details`.

---

## Provision Admin, Hardware Devices, and Patient Before ESP32 Testing

1. Run a one-time admin bootstrap inside the deployed Railway service (via Railway CLI shell or Railway one-off command once connected):
   ```sh
   ADMIN_USERNAME=<admin_user> ADMIN_PASSWORD=<strong_password> ADMIN_FULL_NAME="Ward Admin" node /app/backend/src/db/createAdmin.js
   ```
2. Log in via `POST https://<your-railway-domain>/api/auth/login` to obtain an admin `Bearer` JWT.
3. Register the ESP32 gateway (`POST /api/devices` with `deviceType: "esp32_gateway"`, e.g. `deviceUid: "ESP32-GW-01"`). Set a unique random `ingestKey` for each gateway through this API, or rotate an existing key with `PATCH /api/devices/:id`.
4. Register the Arduino Pro Mini node (`POST /api/devices` with `deviceType: "pro_mini_node"`, e.g. `deviceUid: "NODE-PM-01"`, linked via `parentGatewayId`).
5. Register the test patient (`POST /api/patients` with `assignedDeviceId` referencing the sensor node’s numeric ID). The gateway must send that sensor node’s UID with each reading.

---

## ESP32 Firmware Hardware Test Configuration

For the ESP32 with two directly wired MAX30102 sensors, see the [two-bed sketch and setup](../firmware/esp32_gateway/Mini_Project_Working_Firmware/README.md).

Keep Wi-Fi and ingest credentials in an untracked local header (e.g., `firmware/esp32_gateway/secrets.h`, ignored by `.gitignore`):
- **Wi-Fi SSID & Password**: Local Wi-Fi on the tester's laptop/hotspot
- **Telemetry URL**: `https://<your-railway-domain>/api/telemetry/ingest`
- **Auth Header**: `X-Device-Token: <registered gateway ingestKey>`
- **Gateway UID**: `ESP32-GW-01`
- **Payload**: `{ "gatewayUid": "ESP32-GW-01", "nodeUid": "NODE-PM-01", "heartRate": <bpm>, "spo2": <percent> }`
