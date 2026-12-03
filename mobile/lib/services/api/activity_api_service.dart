import '../../models/api/api_models.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Paginated list result for `GET /api/activity`.
class ActivityPage {
  const ActivityPage({
    required this.activity,
    required this.pagination,
  });

  final List<ApiActivityLog> activity;
  final ApiPagination pagination;
}

/// REST service matching `/api/activity`.
class ActivityApiService {
  const ActivityApiService(this._client);

  final ApiClient _client;

  Future<ActivityPage> listActivity({
    int? userId,
    int? patientId,
    int? alertId,
    String? action,
    String? entityType,
    DateTime? from,
    DateTime? to,
    int? limit,
    int? offset,
  }) async {
    final json = await _client.get(
      '/activity',
      queryParameters: {
        'userId': userId,
        'patientId': patientId,
        'alertId': alertId,
        'action': action,
        'entityType': entityType,
        'from': from?.toUtc().toIso8601String(),
        'to': to?.toUtc().toIso8601String(),
        'limit': limit,
        'offset': offset,
      },
    );

    final rawList = json['activity'];
    if (rawList is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Activity response is missing "activity" array.',
      );
    }

    final activity = rawList
        .whereType<Map<String, dynamic>>()
        .map(ApiActivityLog.fromJson)
        .toList();

    final rawPagination = json['pagination'];
    final pagination = rawPagination is Map<String, dynamic>
        ? ApiPagination.fromJson(rawPagination)
        : ApiPagination(
            limit: limit ?? 50,
            offset: offset ?? 0,
            count: activity.length,
          );

    return ActivityPage(activity: activity, pagination: pagination);
  }
}
