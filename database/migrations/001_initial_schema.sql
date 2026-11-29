-- SENTINEL-Ward Initial SQLite Schema
-- Migration: 001_initial_schema.sql
-- Note: Clinical thresholds (HR < 50, HR > 100, SpO2 < 92, staleness rules) are
-- centralized in backend/src/config/clinical.js so they are never duplicated across files.

-- 1. Users (nurses and administrators)
CREATE TABLE IF NOT EXISTS users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    username TEXT NOT NULL UNIQUE CHECK (length(trim(username)) > 0),
    full_name TEXT NOT NULL CHECK (length(trim(full_name)) > 0),
    email TEXT UNIQUE CHECK (email IS NULL OR length(trim(email)) > 0),
    password_hash TEXT NOT NULL CHECK (length(password_hash) > 0),
    role TEXT NOT NULL CHECK (role IN ('nurse', 'admin')),
    is_active INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
    last_login_at TEXT,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_users_role ON users(role);
CREATE INDEX IF NOT EXISTS idx_users_is_active ON users(is_active);

-- 2. Devices (ESP32 gateways and Arduino Pro Mini + nRF24L01 sensor nodes)
CREATE TABLE IF NOT EXISTS devices (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    device_uid TEXT NOT NULL UNIQUE CHECK (length(trim(device_uid)) > 0),
    device_name TEXT NOT NULL CHECK (length(trim(device_name)) > 0),
    device_type TEXT NOT NULL CHECK (device_type IN ('esp32_gateway', 'pro_mini_node')),
    parent_gateway_id INTEGER REFERENCES devices(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'offline' CHECK (status IN ('online', 'offline', 'stale', 'maintenance', 'decommissioned')),
    ingest_key_hash TEXT,
    firmware_version TEXT,
    last_seen_at TEXT,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_devices_type_status ON devices(device_type, status);
CREATE INDEX IF NOT EXISTS idx_devices_last_seen ON devices(last_seen_at);
CREATE INDEX IF NOT EXISTS idx_devices_parent_gateway ON devices(parent_gateway_id);

-- 3. Patients (identity, bed assignment, active/inactive status)
CREATE TABLE IF NOT EXISTS patients (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    patient_code TEXT NOT NULL UNIQUE CHECK (length(trim(patient_code)) > 0),
    full_name TEXT NOT NULL CHECK (length(trim(full_name)) > 0),
    ward TEXT NOT NULL DEFAULT 'General Ward' CHECK (length(trim(ward)) > 0),
    bed_number TEXT CHECK (bed_number IS NULL OR length(trim(bed_number)) > 0),
    assigned_device_id INTEGER REFERENCES devices(id) ON DELETE SET NULL,
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'inactive', 'discharged')),
    admitted_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    discharged_at TEXT,
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_patients_status ON patients(status);
CREATE INDEX IF NOT EXISTS idx_patients_bed ON patients(ward, bed_number);
CREATE UNIQUE INDEX IF NOT EXISTS idx_patients_active_bed
    ON patients(ward, bed_number)
    WHERE status = 'active' AND bed_number IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_patients_active_device
    ON patients(assigned_device_id)
    WHERE status = 'active' AND assigned_device_id IS NOT NULL;

-- 4. Patient Vitals (persistent historical readings; missing/stale telemetry is never 'normal')
CREATE TABLE IF NOT EXISTS patient_vitals (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    patient_id INTEGER NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
    device_id INTEGER REFERENCES devices(id) ON DELETE SET NULL,
    gateway_device_id INTEGER REFERENCES devices(id) ON DELETE SET NULL,
    heart_rate REAL CHECK (heart_rate IS NULL OR (heart_rate >= 0 AND heart_rate <= 300)),
    spo2 REAL CHECK (spo2 IS NULL OR (spo2 >= 0 AND spo2 <= 100)),
    signal_quality INTEGER CHECK (signal_quality IS NULL OR (signal_quality >= 0 AND signal_quality <= 100)),
    telemetry_status TEXT NOT NULL CHECK (telemetry_status IN ('valid', 'partial', 'missing', 'stale', 'sensor_error')),
    clinical_status TEXT NOT NULL CHECK (
        clinical_status IN ('normal', 'abnormal', 'unknown')
        AND NOT (clinical_status = 'normal' AND (telemetry_status != 'valid' OR heart_rate IS NULL OR spo2 IS NULL))
    ),
    recorded_at TEXT NOT NULL,
    received_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_vitals_patient_recorded ON patient_vitals(patient_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_vitals_device_recorded ON patient_vitals(device_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_vitals_clinical_status ON patient_vitals(clinical_status, recorded_at DESC);

-- 5. Alerts (persistent clinical & telemetry alerts with acknowledgement/resolution tracking)
CREATE TABLE IF NOT EXISTS alerts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    patient_id INTEGER NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
    vital_reading_id INTEGER REFERENCES patient_vitals(id) ON DELETE SET NULL,
    device_id INTEGER REFERENCES devices(id) ON DELETE SET NULL,
    alert_type TEXT NOT NULL CHECK (
        alert_type IN (
            'heart_rate_low',
            'heart_rate_high',
            'spo2_low',
            'telemetry_stale',
            'telemetry_missing',
            'device_offline'
        )
    ),
    severity TEXT NOT NULL CHECK (severity IN ('warning', 'critical')),
    message TEXT NOT NULL CHECK (length(trim(message)) > 0),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'acknowledged', 'resolved')),
    triggered_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    acknowledged_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
    acknowledged_at TEXT,
    acknowledgement_note TEXT,
    resolved_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
    resolved_at TEXT,
    resolution_note TEXT,
    created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
    updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_alerts_patient_status ON alerts(patient_id, status, triggered_at DESC);
CREATE INDEX IF NOT EXISTS idx_alerts_status_severity ON alerts(status, severity, triggered_at DESC);

-- 6. Nurse Activity (persistent audit trail of nurse/admin actions)
CREATE TABLE IF NOT EXISTS nurse_activity (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
    action TEXT NOT NULL CHECK (length(trim(action)) > 0),
    entity_type TEXT CHECK (entity_type IS NULL OR entity_type IN ('user', 'patient', 'alert', 'device', 'system')),
    patient_id INTEGER REFERENCES patients(id) ON DELETE SET NULL,
    alert_id INTEGER REFERENCES alerts(id) ON DELETE SET NULL,
    device_id INTEGER REFERENCES devices(id) ON DELETE SET NULL,
    metadata_json TEXT CHECK (metadata_json IS NULL OR json_valid(metadata_json)),
    ip_address TEXT,
    occurred_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_nurse_activity_user_time ON nurse_activity(user_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_nurse_activity_patient_time ON nurse_activity(patient_id, occurred_at DESC);
CREATE INDEX IF NOT EXISTS idx_nurse_activity_alert ON nurse_activity(alert_id);
