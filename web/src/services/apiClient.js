import { env } from '../config/env.js';
import { getStoredToken } from './tokenStorage.js';

export class ApiError extends Error {
  constructor(message, { status = 0, code = 'UNKNOWN_ERROR', isNetworkError = false } = {}) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
    this.isNetworkError = isNetworkError;
  }
}

let unauthorizedHandler = null;

export function registerUnauthorizedHandler(handler) {
  unauthorizedHandler = handler;
}

export async function apiRequest(
  path,
  { method = 'GET', body = undefined, token = undefined, skipUnauthorizedHandler = false } = {}
) {
  const headers = {
    Accept: 'application/json',
  };

  const authToken = token !== undefined ? token : getStoredToken();
  if (authToken) {
    headers.Authorization = `Bearer ${authToken}`;
  }

  let serializedBody;
  if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
    serializedBody = JSON.stringify(body);
  }

  let response;
  try {
    response = await fetch(`${env.apiBaseUrl}${path}`, {
      method,
      headers,
      body: serializedBody,
    });
  } catch {
    throw new ApiError('Unable to reach the SENTINEL-Ward server. Please check your connection.', {
      status: 0,
      code: 'NETWORK_ERROR',
      isNetworkError: true,
    });
  }

  let payload = null;
  const contentType = response.headers.get('content-type') || '';
  if (contentType.includes('application/json')) {
    try {
      payload = await response.json();
    } catch {
      payload = null;
    }
  }

  if (!response.ok) {
    const errorCode = payload?.error?.code || `HTTP_${response.status}`;
    const errorMessage = payload?.error?.message || `Request failed (${response.status})`;
    const err = new ApiError(errorMessage, {
      status: response.status,
      code: errorCode,
      isNetworkError: false,
    });

    if (
      !skipUnauthorizedHandler &&
      (response.status === 401 || errorCode === 'USER_INACTIVE') &&
      typeof unauthorizedHandler === 'function'
    ) {
      unauthorizedHandler(err);
    }

    throw err;
  }

  return payload;
}
