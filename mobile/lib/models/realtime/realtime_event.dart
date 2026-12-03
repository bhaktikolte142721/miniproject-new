import '../api/api_models.dart';

/// Connection states for the shared SENTINEL-Ward WebSocket channel.
enum RealtimeConnectionStatus {
  disconnected,
  connecting,
  reconnecting,
  connected,
}

/// Supported backend WebSocket event types emitted on `/ws`.
enum RealtimeEventType {
  connectionAck,
  vitalsUpdate,
  criticalAlarm,
  alarmAcknowledged,
  alarmResolved,
  deviceStatus,
  unknown,
}

/// Parsed envelope emitted by the backend WebSocket hub (`backend/src/services/realtime.js`).
class RealtimeEvent {
  const RealtimeEvent({
    required this.type,
    required this.rawType,
    this.timestamp,
    this.payload = const <String, dynamic>{},
    this.vital,
    this.alert,
    this.device,
    this.evaluation,
  });

  final RealtimeEventType type;
  final String rawType;
  final DateTime? timestamp;
  final Map<String, dynamic> payload;
  final ApiVitalReading? vital;
  final ApiAlert? alert;
  final ApiAssignedDevice? device;
  final Map<String, dynamic>? evaluation;

  static RealtimeEventType parseType(String rawType) {
    switch (rawType.trim()) {
      case 'connection_ack':
        return RealtimeEventType.connectionAck;
      case 'vitals_update':
        return RealtimeEventType.vitalsUpdate;
      case 'critical_alarm':
        return RealtimeEventType.criticalAlarm;
      case 'alarm_acknowledged':
        return RealtimeEventType.alarmAcknowledged;
      case 'alarm_resolved':
        return RealtimeEventType.alarmResolved;
      case 'device_status':
        return RealtimeEventType.deviceStatus;
      default:
        return RealtimeEventType.unknown;
    }
  }

  /// Safely parses a WebSocket JSON frame matching the backend `/ws` schema.
  factory RealtimeEvent.fromJson(Map<String, dynamic> json) {
    final rawType = json['type'] is String ? (json['type'] as String) : '';
    final type = parseType(rawType);
    final dynamic rawTimestamp = json['timestamp'];
    final DateTime? timestamp =
        rawTimestamp is String ? DateTime.tryParse(rawTimestamp) : null;

    final dynamic rawPayload = json['payload'];
    final Map<String, dynamic> payload = rawPayload is Map<String, dynamic>
        ? rawPayload
        : const <String, dynamic>{};

    ApiVitalReading? vital;
    ApiAlert? alert;
    ApiAssignedDevice? device;
    Map<String, dynamic>? evaluation;

    try {
      if (type == RealtimeEventType.vitalsUpdate) {
        final rawVital = payload['vital'];
        if (rawVital is Map<String, dynamic>) {
          vital = ApiVitalReading.fromJson(rawVital);
        }
        final rawEval = payload['evaluation'];
        if (rawEval is Map<String, dynamic>) {
          evaluation = rawEval;
        }
      } else if (type == RealtimeEventType.criticalAlarm ||
          type == RealtimeEventType.alarmAcknowledged ||
          type == RealtimeEventType.alarmResolved) {
        final rawAlert = payload['alert'];
        if (rawAlert is Map<String, dynamic>) {
          alert = ApiAlert.fromJson(rawAlert);
        }
      } else if (type == RealtimeEventType.deviceStatus) {
        final rawDevice = payload['device'];
        if (rawDevice is Map<String, dynamic>) {
          device = ApiAssignedDevice.fromJson(rawDevice);
        }
      }
    } catch (_) {
      // Leave malformed payload fields null rather than crashing event stream.
    }

    return RealtimeEvent(
      type: type,
      rawType: rawType,
      timestamp: timestamp,
      payload: payload,
      vital: vital,
      alert: alert,
      device: device,
      evaluation: evaluation,
    );
  }
}
