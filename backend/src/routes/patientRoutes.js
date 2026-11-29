import { Router } from 'express';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { AppError } from '../middleware/errorHandler.js';
import {
  parseDateRange,
  parsePagination,
  parsePositiveInt,
  validateRequest,
} from '../middleware/validate.js';
import {
  createPatient,
  getPatientById,
  listPatients,
  updatePatient,
  updatePatientStatus,
} from '../services/patientService.js';
import { listVitals } from '../services/vitalsService.js';

export function createPatientRouter() {
  const router = Router();

  router.use(requireAuth, requireRole('nurse', 'admin'));

  router.get('/', (req, res) => {
    const { limit, offset } = parsePagination(req.query);
    const status = req.query.status ? String(req.query.status).trim() : null;
    if (status && !['active', 'inactive', 'discharged'].includes(status)) {
      throw new AppError('status must be one of: active, inactive, discharged', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const ward = req.query.ward ? String(req.query.ward).trim() : null;
    const search = req.query.search ? String(req.query.search).trim() : null;

    const patients = listPatients({ status, ward, search, limit, offset });
    res.status(200).json({ ok: true, patients, pagination: { limit, offset, count: patients.length } });
  });

  router.get('/:id', (req, res) => {
    const patientId = parsePositiveInt(req.params.id, 'id');
    const patient = getPatientById(patientId);
    res.status(200).json({ ok: true, patient });
  });

  router.post(
    '/',
    validateRequest('body', {
      patientCode: { required: true, type: 'string', min: 1, max: 64 },
      fullName: { required: true, type: 'string', min: 2, max: 120 },
      ward: { required: false, type: 'string', min: 1, max: 80 },
      bedNumber: { required: false, nullable: true, type: 'string', min: 1, max: 32 },
      assignedDeviceId: { required: false, nullable: true, type: 'integer', min: 1 },
      notes: { required: false, nullable: true, type: 'string', max: 1000 },
    }),
    (req, res) => {
      const patient = createPatient(req.body, {
        userId: req.user.id,
        ipAddress: req.ip,
      });
      res.status(201).json({ ok: true, patient });
    }
  );

  router.patch(
    '/:id',
    validateRequest('body', {
      fullName: { required: false, type: 'string', min: 2, max: 120 },
      ward: { required: false, type: 'string', min: 1, max: 80 },
      bedNumber: { required: false, nullable: true, type: 'string', min: 1, max: 32 },
      assignedDeviceId: { required: false, nullable: true, type: 'integer', min: 1 },
      notes: { required: false, nullable: true, type: 'string', max: 1000 },
    }),
    (req, res) => {
      const patientId = parsePositiveInt(req.params.id, 'id');
      const patient = updatePatient(patientId, req.body, {
        userId: req.user.id,
        ipAddress: req.ip,
      });
      res.status(200).json({ ok: true, patient });
    }
  );

  router.patch(
    '/:id/status',
    validateRequest('body', {
      status: { required: true, type: 'string', enum: ['active', 'inactive', 'discharged'] },
    }),
    (req, res) => {
      const patientId = parsePositiveInt(req.params.id, 'id');
      const patient = updatePatientStatus(patientId, req.body.status, {
        userId: req.user.id,
        ipAddress: req.ip,
      });
      res.status(200).json({ ok: true, patient });
    }
  );

  router.get('/:id/vitals', (req, res) => {
    const patientId = parsePositiveInt(req.params.id, 'id');
    const { limit, offset } = parsePagination(req.query);
    const { from, to } = parseDateRange(req.query);

    const clinicalStatus = req.query.clinicalStatus ? String(req.query.clinicalStatus).trim() : null;
    if (clinicalStatus && !['normal', 'abnormal', 'unknown'].includes(clinicalStatus)) {
      throw new AppError('clinicalStatus must be one of: normal, abnormal, unknown', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
      });
    }

    const vitals = listVitals({
      patientId,
      clinicalStatus,
      from,
      to,
      limit,
      offset,
    });

    res.status(200).json({
      ok: true,
      patientId,
      vitals,
      pagination: { limit, offset, count: vitals.length },
    });
  });

  return router;
}
