import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/api_exception.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';

void main() {
  test(
    'TokenStorage saves, retrieves, trims, and clears tokens cleanly',
    () async {
      final storage = InMemoryTokenStorage();
      expect(await storage.getToken(), isNull);

      await storage.saveToken('  jwt-token-123  ');
      expect(await storage.getToken(), 'jwt-token-123');

      await storage.clearToken();
      expect(await storage.getToken(), isNull);
    },
  );

  test('ApiClient attaches Bearer token on authenticated calls and omits it when unauthenticated', () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('secret-jwt');

    String? observedAuthHeader;
    String? unauthenticatedHeader;

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/patients') {
        observedAuthHeader = request.headers['Authorization'];
        return http.Response(jsonEncode({'ok': true, 'patients': []}), 200);
      }
      unauthenticatedHeader = request.headers['Authorization'];
      return http.Response(jsonEncode({'ok': true}), 200);
    });

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );

    await client.get('/patients');
    await client.get('/health', authenticated: false);

    expect(observedAuthHeader, 'Bearer secret-jwt');
    expect(unauthenticatedHeader, isNull);
  });

  test('ApiClient clears token, triggers callback, and throws unauthorized ApiException on 401', () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');
    var unauthorizedCallbackFired = false;

    final mockClient = MockClient((_) async {
      return http.Response(
        jsonEncode({
          'ok': false,
          'error': {
            'code': 'INVALID_TOKEN',
            'message': 'Authentication token expired',
          },
        }),
        401,
      );
    });

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
      onUnauthorized: () => unauthorizedCallbackFired = true,
    );

    await expectLater(
      () => client.get('/auth/me'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.code, 'code', 'INVALID_TOKEN')
            .having(
              (e) => e.message,
              'message',
              'Authentication token expired',
            ),
      ),
    );

    expect(await storage.getToken(), isNull);
    expect(unauthorizedCallbackFired, isTrue);
  });

  test(
    'A malformed 401 and a disabled-account 403 invalidate the active session',
    () async {
      final storage = InMemoryTokenStorage();
      final responses = [
        http.Response('<html>unauthorized</html>', 401),
        http.Response(
          jsonEncode({
            'error': {'code': 'USER_INACTIVE', 'message': 'User inactive'},
          }),
          403,
        ),
      ];
      var invalidations = 0;
      final client = ApiClient(
        config: const ApiConfig.production(),
        tokenStorage: storage,
        httpClient: MockClient((request) async {
          expect(request.followRedirects, isFalse);
          return responses.removeAt(0);
        }),
        onUnauthorized: () => invalidations++,
      );
      addTearDown(client.close);

      for (final status in [401, 403]) {
        await storage.saveToken('session-$status');
        await expectLater(
          client.get('/patients'),
          throwsA(
            isA<ApiException>().having(
              (error) => error.statusCode,
              'statusCode',
              status,
            ),
          ),
        );
        expect(await storage.getToken(), isNull);
      }
      expect(invalidations, 2);
    },
  );

  test(
    'An unauthorized response for an older token preserves a newer sign-in',
    () async {
      final storage = InMemoryTokenStorage();
      await storage.saveToken('old-session');
      var invalidated = false;
      final client = ApiClient(
        config: const ApiConfig.production(),
        tokenStorage: storage,
        httpClient: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer old-session');
          await storage.saveToken('new-session');
          return http.Response('{"error":{"code":"INVALID_TOKEN"}}', 401);
        }),
        onUnauthorized: () => invalidated = true,
      );
      addTearDown(client.close);

      await expectLater(client.get('/patients'), throwsA(isA<ApiException>()));
      expect(await storage.getToken(), 'new-session');
      expect(invalidated, isFalse);
    },
  );

  test('ApiClient maps 403, 400 validation details, 404, 409, 422, and 500 without clearing token', () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('nurse-jwt');

    ApiClient buildWithStatus(int status, Map<String, dynamic> body) {
      return ApiClient(
        config: const ApiConfig.local(),
        tokenStorage: storage,
        httpClient: MockClient(
          (_) async => http.Response(jsonEncode(body), status),
        ),
      );
    }

    // 403 Forbidden preserves stored token
    await expectLater(
      () => buildWithStatus(403, {
        'ok': false,
        'error': {
          'code': 'FORBIDDEN_ROLE',
          'message': 'Insufficient role permissions',
        },
      }).get('/users'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.forbidden)
            .having((e) => e.statusCode, 'statusCode', 403),
      ),
    );
    expect(await storage.getToken(), 'nurse-jwt');

    // 400 Bad Request with details
    await expectLater(
      () => buildWithStatus(400, {
        'ok': false,
        'error': {
          'code': 'VALIDATION_ERROR',
          'message': 'Request validation failed',
          'details': [
            {'field': 'patientCode', 'message': 'patientCode is required'},
          ],
        },
      }).post('/patients', body: {}),
      throwsA(
        isA<ApiException>()
            .having((e) => e.kind, 'kind', ApiErrorKind.badRequest)
            .having((e) => e.details.length, 'details length', 1)
            .having((e) => e.details.first.field, 'field', 'patientCode'),
      ),
    );

    // 404 Not Found
    await expectLater(
      () => buildWithStatus(404, {
        'ok': false,
        'error': {'code': 'ALERT_NOT_FOUND', 'message': 'Alert not found'},
      }).get('/alerts/999'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.notFound,
        ),
      ),
    );

    // 409 Conflict
    await expectLater(
      () => buildWithStatus(409, {
        'ok': false,
        'error': {'code': 'BED_OCCUPIED', 'message': 'Bed already occupied'},
      }).post('/patients', body: {}),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.conflict,
        ),
      ),
    );

    // 422 Validation
    await expectLater(
      () => buildWithStatus(422, {
        'ok': false,
        'error': {'code': 'UNPROCESSABLE', 'message': 'Validation error'},
      }).post('/patients', body: {}),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.validation,
        ),
      ),
    );

    // 500 Server Error
    await expectLater(
      () => buildWithStatus(500, {
        'ok': false,
        'error': {'code': 'INTERNAL_ERROR', 'message': 'Server failure'},
      }).get('/health', authenticated: false),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.serverError,
        ),
      ),
    );
  });

  test('ApiClient handles malformed JSON, timeouts, and network SocketExceptions cleanly', () async {
    final storage = InMemoryTokenStorage();

    final malformedClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient(
        (_) async => http.Response('<html>not-json</html>', 200),
      ),
    );

    await expectLater(
      () => malformedClient.get('/health', authenticated: false),
      throwsA(
        isA<ApiException>().having(
          (e) => e.kind,
          'kind',
          ApiErrorKind.malformedResponse,
        ),
      ),
    );

    final timeoutClient = ApiClient(
      config: const ApiConfig.local(requestTimeout: Duration(milliseconds: 20)),
      tokenStorage: storage,
      httpClient: MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      () => timeoutClient.get('/health', authenticated: false),
      throwsA(
        isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.timeout),
      ),
    );

    final networkClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient(
        (_) => throw const SocketException('Connection refused'),
      ),
    );

    await expectLater(
      () => networkClient.get('/health', authenticated: false),
      throwsA(
        isA<ApiException>().having((e) => e.kind, 'kind', ApiErrorKind.network),
      ),
    );
  });
}
