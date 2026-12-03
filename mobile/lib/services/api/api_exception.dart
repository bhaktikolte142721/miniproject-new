/// Normalized category for REST API communication and backend errors.
enum ApiErrorKind {
  network,
  timeout,
  badRequest,
  unauthorized,
  forbidden,
  notFound,
  conflict,
  validation,
  serverError,
  malformedResponse,
  unexpected,
}

/// Field-level validation error entry from backend `error.details`.
class ApiFieldError {
  const ApiFieldError({
    required this.field,
    required this.message,
  });

  factory ApiFieldError.fromJson(Map<String, dynamic> json) {
    return ApiFieldError(
      field: (json['field'] ?? '').toString(),
      message: (json['message'] ?? 'Invalid value').toString(),
    );
  }

  final String field;
  final String message;
}

/// Structured exception thrown by [ApiClient] and API services.
class ApiException implements Exception {
  const ApiException({
    required this.kind,
    required this.message,
    this.statusCode,
    this.code,
    this.details = const [],
  });

  final ApiErrorKind kind;
  final String message;
  final int? statusCode;
  final String? code;
  final List<ApiFieldError> details;

  bool get isUnauthorized => kind == ApiErrorKind.unauthorized;
  bool get isForbidden => kind == ApiErrorKind.forbidden;
  bool get isNetworkOrTimeout =>
      kind == ApiErrorKind.network || kind == ApiErrorKind.timeout;

  /// Classifies an HTTP error response using the backend `{ ok: false, error: { ... } }` envelope.
  factory ApiException.fromHttpStatus({
    required int statusCode,
    String? backendCode,
    String? backendMessage,
    List<ApiFieldError> details = const [],
  }) {
    final ApiErrorKind kind;
    if (statusCode == 400) {
      kind = ApiErrorKind.badRequest;
    } else if (statusCode == 401) {
      kind = ApiErrorKind.unauthorized;
    } else if (statusCode == 403) {
      kind = ApiErrorKind.forbidden;
    } else if (statusCode == 404) {
      kind = ApiErrorKind.notFound;
    } else if (statusCode == 409) {
      kind = ApiErrorKind.conflict;
    } else if (statusCode == 422) {
      kind = ApiErrorKind.validation;
    } else if (statusCode >= 500) {
      kind = ApiErrorKind.serverError;
    } else {
      kind = ApiErrorKind.unexpected;
    }

    final String fallbackMessage = switch (kind) {
      ApiErrorKind.badRequest => 'Invalid request parameters.',
      ApiErrorKind.unauthorized => 'Authentication required or session expired.',
      ApiErrorKind.forbidden => 'You do not have permission for this action.',
      ApiErrorKind.notFound => 'Requested resource was not found.',
      ApiErrorKind.conflict => 'Action conflicts with current resource state.',
      ApiErrorKind.validation => 'Request validation failed.',
      ApiErrorKind.serverError => 'Server error occurred. Please try again.',
      _ => 'Request failed with status $statusCode.',
    };

    final cleanMessage = (backendMessage ?? '').trim().isNotEmpty
        ? backendMessage!.trim()
        : fallbackMessage;

    return ApiException(
      kind: kind,
      message: cleanMessage,
      statusCode: statusCode,
      code: backendCode,
      details: details,
    );
  }

  @override
  String toString() {
    final codeSegment = code != null ? ' [$code]' : '';
    final statusSegment = statusCode != null ? ' (HTTP $statusCode)' : '';
    return 'ApiException(${kind.name}$statusSegment$codeSegment): $message';
  }
}
