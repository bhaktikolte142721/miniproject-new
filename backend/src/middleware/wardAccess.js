import { env } from '../config/env.js';
import { AppError } from './errorHandler.js';

export function requireWardScope(req, _res, next) {
  req.wardScope = env.enforceWardScope && req.user.role === 'nurse' ? req.user.ward : null;
  if (env.enforceWardScope && req.user.role === 'nurse' && !req.wardScope) {
    return next(new AppError('An administrator must assign you a ward', {
      statusCode: 403,
      code: 'WARD_ASSIGNMENT_REQUIRED',
    }));
  }
  return next();
}

export function assertWardAccess(wardScope, patientWard, errorCode = 'PATIENT_NOT_FOUND') {
  if (wardScope !== null && patientWard !== wardScope) {
    throw new AppError('Record not found', { statusCode: 404, code: errorCode });
  }
}
