import '../../models/api/api_models.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Paginated list result for `GET /api/alerts`.
class AlertsPage {
  const AlertsPage({
    required this.alerts,
    required this.pagination,
  });

  final List<ApiAlert> alerts;
  final ApiPagination pagination;
}

/// REST service matching `/api/alerts/*` endpoints.
class AlertsApiService {
  const AlertsApiService(this._client);

  final ApiClient _client;

  Future<AlertsPage> listAlerts({
    String? status,
    String? severity,
    int? patientId,
    String? alertType,
    DateTime? from,
    DateTime? to,
    int? limit,
    int? offset,
  }) async {
    final json = await _client.get(
      '/alerts',
      queryParameters: {
        'status': status,
        'severity': severity,
        'patientId': patientId,
        'alertType': alertType,
        'from': from?.toUtc().toIso8601String(),
        'to': to?.toUtc().toIso8601String(),
        'limit': limit,
        'offset': offset,
      },
    );

    final rawList = json['alerts'];
    if (rawList is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Alerts response is missing "alerts" array.',
      );
    }

    final alerts = rawList
        .whereType<Map<String, dynamic>>()
        .map(ApiAlert.fromJson)
        .toList();

    final rawPagination = json['pagination'];
    final pagination = rawPagination is Map<String, dynamic>
        ? ApiPagination.fromJson(rawPagination)
        : ApiPagination(limit: limit ?? 50, offset: offset ?? 0, count: alerts.length);

    return AlertsPage(alerts: alerts, pagination: pagination);
  }

  Future<ApiAlert> getAlertById(int id) async {
    final json = await _client.get('/alerts/$id');
    final rawAlert = json['alert'];
    if (rawAlert is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Alert response is missing "alert" object.',
      );
    }
    return ApiAlert.fromJson(rawAlert);
  }

  Future<ApiAlert> acknowledgeAlert(int id, {String? note}) async {
    final json = await _client.post(
      '/alerts/$id/acknowledge',
      body: note != null ? {'note': note} : <String, dynamic>{},
    );
    final rawAlert = json['alert'];
    if (rawAlert is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Acknowledge response is missing "alert" object.',
      );
    }
    return ApiAlert.fromJson(rawAlert);
  }

  Future<ApiAlert> resolveAlert(int id, {String? note}) async {
    final json = await _client.post(
      '/alerts/$id/resolve',
      body: note != null ? {'note': note} : <String, dynamic>{},
    );
    final rawAlert = json['alert'];
    if (rawAlert is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Resolve response is missing "alert" object.',
      );
    }
    return ApiAlert.fromJson(rawAlert);
  }
}
