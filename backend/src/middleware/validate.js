import { AppError } from './errorHandler.js';

/**
 * Validate request body, query, or params against declarative field rules.
 *
 * Rule shape per field:
 * { required?: boolean, nullable?: boolean, type?: 'string'|'number'|'integer'|'boolean'|'isoDate', min?: number, max?: number, enum?: any[] }
 */
export function validateRequest(source, schema) {
  return (req, _res, next) => {
    const target = req[source] || {};
    const errors = [];

    for (const [field, rules] of Object.entries(schema)) {
      const value = target[field];
      const isUndefined = value === undefined;
      const isNull = value === null;
      const isEmptyString = value === '';

      if (rules.required && (isUndefined || isNull || isEmptyString)) {
        errors.push({ field, message: `${field} is required` });
        continue;
      }

      if (isUndefined || (isNull && rules.nullable)) {
        continue;
      }

      if (isNull && !rules.nullable) {
        errors.push({ field, message: `${field} cannot be null` });
        continue;
      }

      if (isEmptyString) {
        if (rules.type === 'string' && rules.min && rules.min > 0) {
          errors.push({ field, message: `${field} must be at least ${rules.min} characters` });
        }
        continue;
      }

      if (rules.type === 'string' && typeof value !== 'string') {
        errors.push({ field, message: `${field} must be a string` });
        continue;
      }

      if (rules.type === 'number' && (typeof value !== 'number' || !Number.isFinite(value))) {
        errors.push({ field, message: `${field} must be a valid number` });
        continue;
      }

      if (rules.type === 'integer' && !Number.isInteger(value)) {
        errors.push({ field, message: `${field} must be an integer` });
        continue;
      }

      if (rules.type === 'boolean' && typeof value !== 'boolean') {
        errors.push({ field, message: `${field} must be a boolean` });
        continue;
      }

      if (rules.type === 'isoDate') {
        if (typeof value !== 'string' || Number.isNaN(Date.parse(value))) {
          errors.push({ field, message: `${field} must be a valid ISO-8601 date/time string` });
          continue;
        }
      }

      if (rules.min !== undefined) {
        const metric = typeof value === 'string' ? value.trim().length : value;
        if (metric < rules.min) {
          errors.push({ field, message: `${field} must be at least ${rules.min}` });
        }
      }

      if (rules.max !== undefined) {
        const metric = typeof value === 'string' ? value.trim().length : value;
        if (metric > rules.max) {
          errors.push({ field, message: `${field} must be at most ${rules.max}` });
        }
      }

      if (Array.isArray(rules.enum) && !rules.enum.includes(value)) {
        errors.push({
          field,
          message: `${field} must be one of: ${rules.enum.join(', ')}`,
        });
      }
    }

    if (errors.length > 0) {
      return next(
        new AppError('Request validation failed', {
          statusCode: 400,
          code: 'VALIDATION_ERROR',
          details: errors,
        })
      );
    }

    return next();
  };
}

/**
 * Parse and validate a positive integer route param (e.g., :id).
 */
export function parsePositiveInt(rawValue, fieldName = 'id') {
  if (typeof rawValue !== 'string' || !/^\d+$/.test(rawValue)) {
    throw new AppError(`${fieldName} must be a positive integer`, {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
      details: [{ field: fieldName, message: `${fieldName} must be a positive integer` }],
    });
  }
  const parsed = Number.parseInt(rawValue, 10);
  if (!Number.isSafeInteger(parsed) || parsed <= 0) {
    throw new AppError(`${fieldName} must be a positive integer`, {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
      details: [{ field: fieldName, message: `${fieldName} must be a positive integer` }],
    });
  }
  return parsed;
}

/**
 * Parse optional positive integer query parameter.
 */
export function parseOptionalPositiveInt(rawValue, fieldName) {
  if (rawValue === undefined || rawValue === '') return null;
  return parsePositiveInt(String(rawValue), fieldName);
}

/**
 * Parse pagination limit & offset from req.query.
 */
export function parsePagination(query, { defaultLimit = 50, maxLimit = 500 } = {}) {
  let limit = defaultLimit;
  let offset = 0;

  if (query.limit !== undefined && query.limit !== '') {
    if (!/^\d+$/.test(String(query.limit))) {
      throw new AppError('limit must be a positive integer', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        details: [{ field: 'limit', message: 'limit must be a positive integer' }],
      });
    }
    limit = Number.parseInt(String(query.limit), 10);
    if (limit < 1 || limit > maxLimit) {
      throw new AppError(`limit must be between 1 and ${maxLimit}`, {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        details: [{ field: 'limit', message: `limit must be between 1 and ${maxLimit}` }],
      });
    }
  }

  if (query.offset !== undefined && query.offset !== '') {
    if (!/^\d+$/.test(String(query.offset))) {
      throw new AppError('offset must be a non-negative integer', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        details: [{ field: 'offset', message: 'offset must be a non-negative integer' }],
      });
    }
    offset = Number.parseInt(String(query.offset), 10);
  }

  return { limit, offset };
}

/**
 * Parse optional ISO-8601 from/to query range.
 */
export function parseDateRange(query) {
  let from = null;
  let to = null;

  if (query.from !== undefined && query.from !== '') {
    const parsedFrom = Date.parse(String(query.from));
    if (Number.isNaN(parsedFrom)) {
      throw new AppError('from must be a valid ISO-8601 date/time string', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        details: [{ field: 'from', message: 'from must be a valid ISO-8601 date/time string' }],
      });
    }
    from = new Date(parsedFrom).toISOString();
  }

  if (query.to !== undefined && query.to !== '') {
    const parsedTo = Date.parse(String(query.to));
    if (Number.isNaN(parsedTo)) {
      throw new AppError('to must be a valid ISO-8601 date/time string', {
        statusCode: 400,
        code: 'VALIDATION_ERROR',
        details: [{ field: 'to', message: 'to must be a valid ISO-8601 date/time string' }],
      });
    }
    to = new Date(parsedTo).toISOString();
  }

  if (from && to && from > to) {
    throw new AppError('from timestamp cannot be later than to timestamp', {
      statusCode: 400,
      code: 'VALIDATION_ERROR',
      details: [{ field: 'from', message: 'from must be earlier than or equal to to' }],
    });
  }

  return { from, to };
}
