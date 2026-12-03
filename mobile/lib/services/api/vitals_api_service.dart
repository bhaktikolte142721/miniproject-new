import '../../models/api/api_models.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Paginated list result for `GET /api/vitals`.
class VitalsPage {
  const VitalsPage({
    required this.vitals,
    required this.pagination,
  });

  final List<ApiVitalReading> vitals;
  final ApiPagination pagination;
}

/// REST service matching `/api/vitals`.
class VitalsApiService {
  const VitalsApiService(this._client);

  final ApiClient _client;

  Future<VitalsPage> listVitals({
    int? patientId,
    int? deviceId,
    String? clinicalStatus,
    String? telemetryStatus,
    DateTime? from,
    DateTime? to,
    int? limit,
    int? offset,
  }) async {
    final json = await _client.get(
      '/vitals',
      queryParameters: {
        'patientId': patientId,
        'deviceId': deviceId,
        'clinicalStatus': clinicalStatus,
        'telemetryStatus': telemetryStatus,
        'from': from?.toUtc().toIso8601String(),
        'to': to?.toUtc().toIso8601String(),
        'limit': limit,
        'offset': offset,
      },
    );

    final rawList = json['vitals'];
    if (rawList is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Vitals response is missing "vitals" array.',
      );
    }

    final vitals = rawList
        .whereType<Map<String, dynamic>>()
        .map(ApiVitalReading.fromJson)
        .toList();

    final rawPagination = json['pagination'];
    final pagination = rawPagination is Map<String, dynamic>
        ? ApiPagination.fromJson(rawPagination)
        : ApiPagination(limit: limit ?? 50, offset: offset ?? 0, count: vitals.length);

    return VitalsPage(vitals: vitals, pagination: pagination);
  }
}
