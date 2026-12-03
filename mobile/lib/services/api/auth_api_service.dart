import '../../models/api/api_models.dart';
import 'api_client.dart';
import 'api_exception.dart';
import 'token_storage.dart';

/// REST authentication service matching `/api/auth/*`.
class AuthApiService {
  const AuthApiService({
    required this.client,
    required this.tokenStorage,
  });

  final ApiClient client;
  final TokenStorage tokenStorage;

  /// Authenticates with `POST /api/auth/login` using `{ username, password }`
  /// and persists only the issued JWT token in [TokenStorage].
  Future<LoginResponse> login({
    required String username,
    required String password,
  }) async {
    final json = await client.post(
      '/auth/login',
      authenticated: false,
      body: {
        'username': username.trim(),
        'password': password,
      },
    );

    final response = LoginResponse.fromJson(json);
    if (response.token.trim().isEmpty) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Authentication token was empty in login response.',
      );
    }

    await tokenStorage.saveToken(response.token);
    return response;
  }

  /// Fetches the currently authenticated nurse/admin profile via `GET /api/auth/me`.
  Future<ApiUser> getCurrentUser() async {
    final json = await client.get('/auth/me');
    final rawUser = json['user'];
    if (rawUser is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Response is missing "user" profile object.',
      );
    }
    return ApiUser.fromJson(rawUser);
  }

  /// Revokes the active session token via `POST /api/auth/logout` and clears
  /// stored credentials locally even if the token already expired on the server.
  Future<void> logout() async {
    try {
      await client.post('/auth/logout');
    } finally {
      await tokenStorage.clearToken();
    }
  }
}
