export function formatAuthErrorMessage(err) {
  if (!err) {
    return 'An unexpected error occurred. Please try again.';
  }

  if (err.isNetworkError || err.code === 'NETWORK_ERROR') {
    return 'Unable to connect to the monitoring server. Please verify the backend service is running.';
  }

  switch (err.code) {
    case 'INVALID_CREDENTIALS':
      return 'Invalid Nurse ID or password. Please check your credentials and try again.';
    case 'USER_INACTIVE':
      return 'Your account is currently inactive. Please contact a ward administrator.';
    case 'TOKEN_REVOKED':
    case 'INVALID_TOKEN':
    case 'AUTH_REQUIRED':
      return 'Your session has expired or is no longer valid. Please sign in again.';
    case 'VALIDATION_ERROR':
      return 'Please enter both your Nurse ID and password.';
    default:
      if (err.status >= 500) {
        return 'The monitoring server is currently unavailable. Please try again shortly.';
      }
      return 'Unable to complete sign in. Please try again.';
  }
}
