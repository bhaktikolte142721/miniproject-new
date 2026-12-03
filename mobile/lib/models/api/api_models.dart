import '../../services/api/api_exception.dart';

int _requireInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  throw ApiException(
    kind: ApiErrorKind.malformedResponse,
    message: 'Missing or invalid integer field "$key" in server response.',
  );
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw ApiException(
    kind: ApiErrorKind.malformedResponse,
    message: 'Missing or invalid string field "$key" in server response.',
  );
}

int? _optionalInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

String? _optionalString(dynamic value) {
  if (value == null) return null;
  return value.toString();
}

DateTime? _optionalDateTime(dynamic value) {
  if (value == null) return null;
  if (value is String && value.trim().isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}

Map<String, dynamic>? _optionalMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  return null;
}

/// Standard pagination block returned by backend list endpoints.
class ApiPagination {
  const ApiPagination({
    required this.limit,
    required this.offset,
    required this.count,
  });

  factory ApiPagination.fromJson(Map<String, dynamic> json) {
    return ApiPagination(
      limit: _optionalInt(json['limit']) ?? 50,
      offset: _optionalInt(json['offset']) ?? 0,
      count: _optionalInt(json['count']) ?? 0,
    );
  }

  final int limit;
  final int offset;
  final int count;
}

/// Response from `GET /api/health`.
class HealthStatus {
  const HealthStatus({
    required this.ok,
    required this.service,
    required this.environment,
    required this.uptimeSeconds,
    required this.timestamp,
    required this.databaseConnected,
    required this.websocketPath,
    required this.connectedClients,
    this.clinicalThresholds = const {},
  });

  factory HealthStatus.fromJson(Map<String, dynamic> json) {
    final db = _optionalMap(json['database']) ?? const <String, dynamic>{};
    final rt = _optionalMap(json['realtime']) ?? const <String, dynamic>{};
    final thresholds =
        _optionalMap(json['clinicalThresholds']) ?? const <String, dynamic>{};

    return HealthStatus(
      ok: json['ok'] == true,
      service: _optionalString(json['service']) ?? 'sentinel-ward-backend',
      environment: _optionalString(json['environment']) ?? 'unknown',
      uptimeSeconds: _optionalInt(json['uptimeSeconds']) ?? 0,
      timestamp: _optionalDateTime(json['timestamp']),
      databaseConnected: db['connected'] == true,
      websocketPath: _optionalString(rt['websocketPath']) ?? '/ws',
      connectedClients: _optionalInt(rt['connectedClients']) ?? 0,
      clinicalThresholds: thresholds,
    );
  }

  final bool ok;
  final String service;
  final String environment;
  final int uptimeSeconds;
  final DateTime? timestamp;
  final bool databaseConnected;
  final String websocketPath;
  final int connectedClients;
  final Map<String, dynamic> clinicalThresholds;
}

/// Authenticated user payload returned by `/api/auth/login` and `/api/auth/me`.
class ApiUser {
  const ApiUser({
    required this.id,
    required this.username,
    required this.fullName,
    required this.role,
    required this.isActive,
    this.email,
    this.lastLoginAt,
    this.createdAt,
    this.updatedAt,
  });

  factory ApiUser.fromJson(Map<String, dynamic> json) {
    return ApiUser(
      id: _requireInt(json, 'id'),
      username: _requireString(json, 'username'),
      fullName: _requireString(json, 'fullName'),
      email: _optionalString(json['email']),
      role: _requireString(json, 'role'),
      isActive: json['isActive'] != false,
      lastLoginAt: _optionalDateTime(json['lastLoginAt']),
      createdAt: _optionalDateTime(json['createdAt']),
      updatedAt: _optionalDateTime(json['updatedAt']),
    );
  }

  final int id;
  final String username;
  final String fullName;
  final String? email;
  final String role;
  final bool isActive;
  final DateTime? lastLoginAt;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

/// Response payload from `POST /api/auth/login`.
class LoginResponse {
  const LoginResponse({
    required this.token,
    required this.tokenType,
    required this.expiresIn,
    required this.user,
  });

  factory LoginResponse.fromJson(Map<String, dynamic> json) {
    final rawUser = _optionalMap(json['user']);
    if (rawUser == null) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Login response is missing user profile.',
      );
    }
    return LoginResponse(
      token: _requireString(json, 'token'),
      tokenType: _optionalString(json['tokenType']) ?? 'Bearer',
      expiresIn: _optionalString(json['expiresIn']) ?? '8h',
      user: ApiUser.fromJson(rawUser),
    );
  }

  final String token;
  final String tokenType;
  final String expiresIn;
  final ApiUser user;

  @override
  String toString() =>
      'LoginResponse(tokenType: $tokenType, expiresIn: $expiresIn, user: ${user.username})';
}

class ApiAssignedDevice {
  const ApiAssignedDevice({
    required this.id,
    required this.deviceUid,
    required this.deviceName,
    required this.deviceType,
    required this.status,
    this.lastSeenAt,
  });

  factory ApiAssignedDevice.fromJson(Map<String, dynamic> json) {
    return ApiAssignedDevice(
      id: _requireInt(json, 'id'),
      deviceUid: _requireString(json, 'deviceUid'),
      deviceName: _requireString(json, 'deviceName'),
      deviceType: _requireString(json, 'deviceType'),
      status: _requireString(json, 'status'),
      lastSeenAt: _optionalDateTime(json['lastSeenAt']),
    );
  }

  final int id;
  final String deviceUid;
  final String deviceName;
  final String deviceType;
  final String status;
  final DateTime? lastSeenAt;
}

class ApiLatestVital {
  const ApiLatestVital({
    required this.id,
    required this.telemetryStatus,
    required this.clinicalStatus,
    this.heartRate,
    this.spo2,
    this.recordedAt,
  });

  factory ApiLatestVital.fromJson(Map<String, dynamic> json) {
    return ApiLatestVital(
      id: _requireInt(json, 'id'),
      heartRate: _optionalInt(json['heartRate']),
      spo2: _optionalInt(json['spo2']),
      telemetryStatus: _optionalString(json['telemetryStatus']) ?? 'unknown',
      clinicalStatus: _optionalString(json['clinicalStatus']) ?? 'unknown',
      recordedAt: _optionalDateTime(json['recordedAt']),
    );
  }

  final int id;
  final int? heartRate;
  final int? spo2;
  final String telemetryStatus;
  final String clinicalStatus;
  final DateTime? recordedAt;
}

/// Patient model matching `/api/patients` and `/api/patients/:id`.
class ApiPatient {
  const ApiPatient({
    required this.id,
    required this.patientCode,
    required this.fullName,
    required this.ward,
    required this.status,
    required this.activeAlertCount,
    this.bedNumber,
    this.assignedDeviceId,
    this.assignedDevice,
    this.admittedAt,
    this.dischargedAt,
    this.notes,
    this.latestVital,
    this.createdAt,
    this.updatedAt,
  });

  factory ApiPatient.fromJson(Map<String, dynamic> json) {
    final deviceMap = _optionalMap(json['assignedDevice']);
    final latestVitalMap = _optionalMap(json['latestVital']);

    return ApiPatient(
      id: _requireInt(json, 'id'),
      patientCode: _requireString(json, 'patientCode'),
      fullName: _requireString(json, 'fullName'),
      ward: _optionalString(json['ward']) ?? '',
      bedNumber: _optionalString(json['bedNumber']),
      assignedDeviceId: _optionalInt(json['assignedDeviceId']),
      assignedDevice:
          deviceMap != null ? ApiAssignedDevice.fromJson(deviceMap) : null,
      status: _requireString(json, 'status'),
      admittedAt: _optionalDateTime(json['admittedAt']),
      dischargedAt: _optionalDateTime(json['dischargedAt']),
      notes: _optionalString(json['notes']),
      activeAlertCount: _optionalInt(json['activeAlertCount']) ?? 0,
      latestVital: latestVitalMap != null
          ? ApiLatestVital.fromJson(latestVitalMap)
          : null,
      createdAt: _optionalDateTime(json['createdAt']),
      updatedAt: _optionalDateTime(json['updatedAt']),
    );
  }

  final int id;
  final String patientCode;
  final String fullName;
  final String ward;
  final String? bedNumber;
  final int? assignedDeviceId;
  final ApiAssignedDevice? assignedDevice;
  final String status;
  final DateTime? admittedAt;
  final DateTime? dischargedAt;
  final String? notes;
  final int activeAlertCount;
  final ApiLatestVital? latestVital;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

/// Vital reading record matching `/api/vitals` and `/api/patients/:id/vitals`.
class ApiVitalReading {
  const ApiVitalReading({
    required this.id,
    required this.patientId,
    required this.patientCode,
    required this.patientName,
    required this.ward,
    required this.telemetryStatus,
    required this.clinicalStatus,
    this.bedNumber,
    this.deviceId,
    this.deviceUid,
    this.gatewayDeviceId,
    this.gatewayDeviceUid,
    this.heartRate,
    this.spo2,
    this.signalQuality,
    this.recordedAt,
    this.receivedAt,
  });

  factory ApiVitalReading.fromJson(Map<String, dynamic> json) {
    return ApiVitalReading(
      id: _requireInt(json, 'id'),
      patientId: _requireInt(json, 'patientId'),
      patientCode: _optionalString(json['patientCode']) ?? '',
      patientName: _optionalString(json['patientName']) ?? '',
      ward: _optionalString(json['ward']) ?? '',
      bedNumber: _optionalString(json['bedNumber']),
      deviceId: _optionalInt(json['deviceId']),
      deviceUid: _optionalString(json['deviceUid']),
      gatewayDeviceId: _optionalInt(json['gatewayDeviceId']),
      gatewayDeviceUid: _optionalString(json['gatewayDeviceUid']),
      heartRate: _optionalInt(json['heartRate']),
      spo2: _optionalInt(json['spo2']),
      signalQuality: _optionalInt(json['signalQuality']),
      telemetryStatus: _optionalString(json['telemetryStatus']) ?? 'unknown',
      clinicalStatus: _optionalString(json['clinicalStatus']) ?? 'unknown',
      recordedAt: _optionalDateTime(json['recordedAt']),
      receivedAt: _optionalDateTime(json['receivedAt']),
    );
  }

  final int id;
  final int patientId;
  final String patientCode;
  final String patientName;
  final String ward;
  final String? bedNumber;
  final int? deviceId;
  final String? deviceUid;
  final int? gatewayDeviceId;
  final String? gatewayDeviceUid;
  final int? heartRate;
  final int? spo2;
  final int? signalQuality;
  final String telemetryStatus;
  final String clinicalStatus;
  final DateTime? recordedAt;
  final DateTime? receivedAt;
}

/// Alert model matching `/api/alerts`, `/api/alerts/:id`, `/acknowledge`, and `/resolve`.
class ApiAlert {
  const ApiAlert({
    required this.id,
    required this.patientId,
    required this.patientCode,
    required this.patientName,
    required this.ward,
    required this.alertType,
    required this.severity,
    required this.message,
    required this.status,
    this.bedNumber,
    this.vitalReadingId,
    this.deviceId,
    this.deviceUid,
    this.triggeredAt,
    this.acknowledgedBy,
    this.acknowledgedByUsername,
    this.acknowledgedByName,
    this.acknowledgedAt,
    this.acknowledgementNote,
    this.resolvedBy,
    this.resolvedByUsername,
    this.resolvedByName,
    this.resolvedAt,
    this.resolutionNote,
    this.createdAt,
    this.updatedAt,
  });

  factory ApiAlert.fromJson(Map<String, dynamic> json) {
    return ApiAlert(
      id: _requireInt(json, 'id'),
      patientId: _requireInt(json, 'patientId'),
      patientCode: _optionalString(json['patientCode']) ?? '',
      patientName: _optionalString(json['patientName']) ?? '',
      ward: _optionalString(json['ward']) ?? '',
      bedNumber: _optionalString(json['bedNumber']),
      vitalReadingId: _optionalInt(json['vitalReadingId']),
      deviceId: _optionalInt(json['deviceId']),
      deviceUid: _optionalString(json['deviceUid']),
      alertType: _requireString(json, 'alertType'),
      severity: _requireString(json, 'severity'),
      message: _optionalString(json['message']) ?? '',
      status: _requireString(json, 'status'),
      triggeredAt: _optionalDateTime(json['triggeredAt']),
      acknowledgedBy: _optionalInt(json['acknowledgedBy']),
      acknowledgedByUsername: _optionalString(json['acknowledgedByUsername']),
      acknowledgedByName: _optionalString(json['acknowledgedByName']),
      acknowledgedAt: _optionalDateTime(json['acknowledgedAt']),
      acknowledgementNote: _optionalString(json['acknowledgementNote']),
      resolvedBy: _optionalInt(json['resolvedBy']),
      resolvedByUsername: _optionalString(json['resolvedByUsername']),
      resolvedByName: _optionalString(json['resolvedByName']),
      resolvedAt: _optionalDateTime(json['resolvedAt']),
      resolutionNote: _optionalString(json['resolutionNote']),
      createdAt: _optionalDateTime(json['createdAt']),
      updatedAt: _optionalDateTime(json['updatedAt']),
    );
  }

  final int id;
  final int patientId;
  final String patientCode;
  final String patientName;
  final String ward;
  final String? bedNumber;
  final int? vitalReadingId;
  final int? deviceId;
  final String? deviceUid;
  final String alertType;
  final String severity;
  final String message;
  final String status;
  final DateTime? triggeredAt;
  final int? acknowledgedBy;
  final String? acknowledgedByUsername;
  final String? acknowledgedByName;
  final DateTime? acknowledgedAt;
  final String? acknowledgementNote;
  final int? resolvedBy;
  final String? resolvedByUsername;
  final String? resolvedByName;
  final DateTime? resolvedAt;
  final String? resolutionNote;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

/// Persistent nurse activity log matching `/api/activity`.
class ApiActivityLog {
  const ApiActivityLog({
    required this.id,
    required this.action,
    this.userId,
    this.username,
    this.userFullName,
    this.userRole,
    this.entityType,
    this.patientId,
    this.patientCode,
    this.alertId,
    this.deviceId,
    this.deviceUid,
    this.metadata,
    this.ipAddress,
    this.occurredAt,
  });

  factory ApiActivityLog.fromJson(Map<String, dynamic> json) {
    return ApiActivityLog(
      id: _requireInt(json, 'id'),
      userId: _optionalInt(json['userId']),
      username: _optionalString(json['username']),
      userFullName: _optionalString(json['userFullName']),
      userRole: _optionalString(json['userRole']),
      action: _requireString(json, 'action'),
      entityType: _optionalString(json['entityType']),
      patientId: _optionalInt(json['patientId']),
      patientCode: _optionalString(json['patientCode']),
      alertId: _optionalInt(json['alertId']),
      deviceId: _optionalInt(json['deviceId']),
      deviceUid: _optionalString(json['deviceUid']),
      metadata: _optionalMap(json['metadata']),
      ipAddress: _optionalString(json['ipAddress']),
      occurredAt: _optionalDateTime(json['occurredAt']),
    );
  }

  final int id;
  final int? userId;
  final String? username;
  final String? userFullName;
  final String? userRole;
  final String action;
  final String? entityType;
  final int? patientId;
  final String? patientCode;
  final int? alertId;
  final int? deviceId;
  final String? deviceUid;
  final Map<String, dynamic>? metadata;
  final String? ipAddress;
  final DateTime? occurredAt;
}
