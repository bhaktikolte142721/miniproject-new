import { Router } from 'express';
import { CLINICAL_THRESHOLDS } from '../config/clinical.js';
import { env } from '../config/env.js';
import { getDatabase } from '../db/connection.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import { validateRequest } from '../middleware/validate.js';
import { getDeviceById, registerDevice } from '../services/deviceService.js';
import { createPatient, getPatientById } from '../services/patientService.js';
import { ingestTelemetry } from '../services/telemetryService.js';

const SIM_GATEWAY_UID = 'SIM-GW-01';

const SIM_PATIENT_SPECS = [
  {
    patientCode: 'SIM-P-101',
    fullName: 'Rahul Sharma [SIM]',
    ward: 'Ward 2',
    bedNumber: 'B-01',
    nodeUid: 'SIM-NODE-01',
    nodeName: 'Sim Node B-01',
  },
  {
    patientCode: 'SIM-P-102',
    fullName: 'Priya Patil [SIM]',
    ward: 'Ward 2',
    bedNumber: 'B-02',
    nodeUid: 'SIM-NODE-02',
    nodeName: 'Sim Node B-02',
  },
  {
    patientCode: 'SIM-P-103',
    fullName: 'Amit Shah [SIM]',
    ward: 'Ward 2',
    bedNumber: 'B-03',
    nodeUid: 'SIM-NODE-03',
    nodeName: 'Sim Node B-03',
  },
];

function assertDevSimulationAllowed() {
  if (env.nodeEnv === 'production' || process.env.ENABLE_DEV_SIMULATION === 'false') {
    throw new AppError('Development simulation mode is disabled in production', {
      statusCode: 403,
      code: 'DEV_SIMULATION_DISABLED',
    });
  }
}

function getOrCreateSimGateway(db, actor) {
  let gw = db
    .prepare('SELECT id, device_uid, device_name, device_type, status FROM devices WHERE device_uid = ?')
    .get(SIM_GATEWAY_UID);

  if (!gw) {
    const created = registerDevice(
      {
        deviceUid: SIM_GATEWAY_UID,
        deviceName: 'Simulation ESP32 Gateway [SIM]',
        deviceType: 'esp32_gateway',
        status: 'online',
        firmwareVersion: 'sim-dev-1.0',
      },
      actor
    );
    gw = db
      .prepare('SELECT id, device_uid, device_name, device_type, status FROM devices WHERE id = ?')
      .get(created.id);
  }
  return gw;
}

function getOrCreateSimNode(db, spec, gatewayId, actor) {
  let node = db
    .prepare('SELECT id, device_uid, parent_gateway_id, status FROM devices WHERE device_uid = ?')
    .get(spec.nodeUid);

  if (!node) {
    const created = registerDevice(
      {
        deviceUid: spec.nodeUid,
        deviceName: spec.nodeName,
        deviceType: 'pro_mini_node',
        parentGatewayId: gatewayId,
        status: 'online',
        firmwareVersion: 'sim-dev-1.0',
      },
      actor
    );
    node = db
      .prepare('SELECT id, device_uid, parent_gateway_id, status FROM devices WHERE id = ?')
      .get(created.id);
  } else if (node.parent_gateway_id !== gatewayId) {
    db.prepare('UPDATE devices SET parent_gateway_id = ? WHERE id = ?').run(gatewayId, node.id);
  }

  return node;
}

function resolveAvailableSimBed(db, preferredWard, preferredBed) {
  const occupied = db
    .prepare(
      `SELECT id FROM patients
       WHERE ward = ? AND bed_number = ? AND status = 'active' AND patient_code NOT LIKE 'SIM-P-%'`
    )
    .get(preferredWard, preferredBed);

  if (!occupied) {
    return { ward: preferredWard, bedNumber: preferredBed };
  }
  return { ward: 'Sim Ward', bedNumber: preferredBed };
}

function ensureSimulationFixture(db, actor) {
  const gateway = getOrCreateSimGateway(db, actor);
  const patients = [];

  for (const spec of SIM_PATIENT_SPECS) {
    const node = getOrCreateSimNode(db, spec, gateway.id, actor);
    let existing = db
      .prepare('SELECT id, status, assigned_device_id FROM patients WHERE patient_code = ?')
      .get(spec.patientCode);

    if (!existing) {
      const { ward, bedNumber } = resolveAvailableSimBed(db, spec.ward, spec.bedNumber);
      const created = createPatient(
        {
          patientCode: spec.patientCode,
          fullName: spec.fullName,
          ward,
          bedNumber,
          assignedDeviceId: node.id,
          notes: '[SIMULATION] Development telemetry verification patient',
        },
        actor
      );
      patients.push(created);
    } else {
      if (existing.status !== 'active' || existing.assigned_device_id !== node.id) {
        db.prepare(
          `UPDATE patients
           SET status = 'active',
               discharged_at = NULL,
               assigned_device_id = ?,
               updated_at = strftime('%Y-%m-%dT%H:%M:%fZ', 'now')
           WHERE id = ?`
        ).run(node.id, existing.id);
      }
      patients.push(getPatientById(existing.id));
    }
  }

  return {
    gateway: getDeviceById(gateway.id),
    patients,
  };
}

function listSimPatients(db) {
  const rows = db
    .prepare(
      `SELECT id FROM patients WHERE patient_code LIKE 'SIM-P-%' AND status = 'active' ORDER BY patient_code ASC`
    )
    .all();
  return rows.map((r) => getPatientById(r.id));
}

function cleanupSimulationData(db) {
  return db.transaction(() => {
    const simPatients = db
      .prepare("SELECT id FROM patients WHERE patient_code LIKE 'SIM-P-%'")
      .all();
    const simDevices = db
      .prepare("SELECT id FROM devices WHERE device_uid LIKE 'SIM-%'")
      .all();

    const patientIds = simPatients.map((p) => p.id);
    const deviceIds = simDevices.map((d) => d.id);

    let removedActivities = 0;
    let removedAlerts = 0;
    let removedVitals = 0;

    if (patientIds.length > 0) {
      const pPlaceholders = patientIds.map(() => '?').join(',');
      const simAlerts = db
        .prepare(`SELECT id FROM alerts WHERE patient_id IN (${pPlaceholders})`)
        .all(...patientIds);
      const alertIds = simAlerts.map((a) => a.id);

      if (alertIds.length > 0) {
        const aPlaceholders = alertIds.map(() => '?').join(',');
        removedActivities += db
          .prepare(`DELETE FROM nurse_activity WHERE alert_id IN (${aPlaceholders})`)
          .run(...alertIds).changes;
      }

      removedActivities += db
        .prepare(`DELETE FROM nurse_activity WHERE patient_id IN (${pPlaceholders})`)
        .run(...patientIds).changes;
      removedAlerts += db
        .prepare(`DELETE FROM alerts WHERE patient_id IN (${pPlaceholders})`)
        .run(...patientIds).changes;
      removedVitals += db
        .prepare(`DELETE FROM patient_vitals WHERE patient_id IN (${pPlaceholders})`)
        .run(...patientIds).changes;
    }

    if (deviceIds.length > 0) {
      const dPlaceholders = deviceIds.map(() => '?').join(',');
      removedActivities += db
        .prepare(`DELETE FROM nurse_activity WHERE device_id IN (${dPlaceholders})`)
        .run(...deviceIds).changes;
      removedAlerts += db
        .prepare(`DELETE FROM alerts WHERE device_id IN (${dPlaceholders})`)
        .run(...deviceIds).changes;
      removedVitals += db
        .prepare(`DELETE FROM patient_vitals WHERE device_id IN (${dPlaceholders}) OR gateway_device_id IN (${dPlaceholders})`)
        .run(...deviceIds, ...deviceIds).changes;
    }

    const removedPatients = db
      .prepare("DELETE FROM patients WHERE patient_code LIKE 'SIM-P-%'")
      .run().changes;
    const removedDevices = db
      .prepare("DELETE FROM devices WHERE device_uid LIKE 'SIM-%'")
      .run().changes;

    return {
      removedPatients,
      removedDevices,
      removedAlerts,
      removedVitals,
      removedActivities,
    };
  })();
}

export function createDevSimulationRouter({ getRealtime }) {
  const router = Router();

  router.use((_req, _res, next) => {
    assertDevSimulationAllowed();
    next();
  });

  router.use(requireAuth, requireRole('admin', 'nurse'));

  router.get('/status', (_req, res) => {
    const db = getDatabase();
    res.json({
      ok: true,
      enabled: true,
      environment: env.nodeEnv,
      staleAfterSeconds: CLINICAL_THRESHOLDS.telemetry.staleAfterSeconds,
      simPatients: listSimPatients(db),
    });
  });

  router.post('/setup', (req, res) => {
    const db = getDatabase();
    const fixture = ensureSimulationFixture(db, req.user);
    res.status(200).json({
      ok: true,
      ...fixture,
    });
  });

  router.post(
    '/telemetry',
    validateRequest('body', {
      patientId: { required: false, nullable: true, type: 'integer', min: 1 },
      patientCode: { required: false, nullable: true, type: 'string', min: 1, max: 64 },
      heartRate: { required: false, nullable: true, type: 'number', min: 0, max: 300 },
      spo2: { required: false, nullable: true, type: 'number', min: 0, max: 100 },
      signalQuality: { required: false, nullable: true, type: 'integer', min: 0, max: 100 },
      telemetryStatus: {
        required: false,
        type: 'string',
        enum: ['valid', 'partial', 'missing', 'stale', 'sensor_error'],
      },
      recordedAt: { required: false, type: 'isoDate' },
    }),
    (req, res) => {
      const db = getDatabase();
      const { patientId, patientCode, heartRate, spo2, signalQuality, telemetryStatus, recordedAt } =
        req.body;

      if (!patientId && !patientCode) {
        throw new AppError('patientId or patientCode is required', {
          statusCode: 400,
          code: 'VALIDATION_ERROR',
        });
      }

      if (patientCode && patientCode.startsWith('SIM-P-')) {
        ensureSimulationFixture(db, req.user);
      }

      const targetPatient = patientId
        ? db
            .prepare('SELECT id, patient_code, assigned_device_id FROM patients WHERE id = ?')
            .get(patientId)
        : db
            .prepare('SELECT id, patient_code, assigned_device_id FROM patients WHERE patient_code = ?')
            .get(patientCode.trim());

      if (!targetPatient) {
        throw new AppError('Simulation target patient not found', {
          statusCode: 404,
          code: 'PATIENT_NOT_FOUND',
        });
      }

      let nodeUid = null;
      let gatewayDevice = null;

      if (targetPatient.assigned_device_id) {
        const assignedNode = db
          .prepare('SELECT id, device_uid, parent_gateway_id FROM devices WHERE id = ?')
          .get(targetPatient.assigned_device_id);
        if (assignedNode) {
          nodeUid = assignedNode.device_uid;
          if (assignedNode.parent_gateway_id) {
            gatewayDevice = db
              .prepare('SELECT id, device_uid, device_name, device_type, status FROM devices WHERE id = ?')
              .get(assignedNode.parent_gateway_id);
          }
        }
      }

      if (!gatewayDevice) {
        gatewayDevice = getOrCreateSimGateway(db, req.user);
      }

      // Route strictly through the real backend telemetry ingestion & threshold pipeline
      const result = ingestTelemetry(
        {
          gatewayUid: gatewayDevice.device_uid,
          nodeUid,
          patientId: targetPatient.id,
          heartRate: heartRate ?? null,
          spo2: spo2 ?? null,
          signalQuality: signalQuality ?? 95,
          telemetryStatus,
          recordedAt,
        },
        gatewayDevice,
        { ipAddress: req.ip },
        getRealtime()
      );

      res.status(201).json({
        ok: true,
        ...result,
      });
    }
  );

  router.post('/cleanup', (_req, res) => {
    const db = getDatabase();
    const summary = cleanupSimulationData(db);
    res.json({
      ok: true,
      ...summary,
    });
  });

  return router;
}
