import '../../models/api/api_models.dart';
import 'api_client.dart';

/// Backend health verification service (`GET /api/health`).
class HealthApiService {
  const HealthApiService(this._client);

  final ApiClient _client;

  Future<HealthStatus> checkHealth() async {
    final json = await _client.get('/health', authenticated: false);
    return HealthStatus.fromJson(json);
  }
}
