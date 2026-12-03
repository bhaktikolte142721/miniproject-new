import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/services/api/activity_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/alerts_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/api_exception.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/health_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/patients_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/services/api/vitals_api_service.dart';

void main() {
  test('HealthApiService parses GET /api/health payload cleanly', () async {
    final mockClient = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/health');
      expect(request.headers['Authorization'], isNull);

      return http.Response(
        jsonEncode({
          'ok': true,
          'service': 'sentinel-ward-backend',
          'environment': 'production',
          'uptimeSeconds': 412,
          'timestamp': '2026-12-01T16:30:00.000Z',
          'database': {'connected': true, 'foreignKeysEnabled': true},
          'realtime': {'websocketPath': '/ws', 'connectedClients': 3},
          'clinicalThresholds': {'heartRateMax': 100, 'spo2Min': 92},
        }),
        200,
      );
    });

    final client = ApiClient(
      config: const ApiConfig.production(),
      tokenStorage: InMemoryTokenStorage(),
      httpClient: mockClient,
    );

    final health = await HealthApiService(client).checkHealth();
    expect(health.ok, isTrue);
    expect(health.service, 'sentinel-ward-backend');
    expect(health.databaseConnected, isTrue);
    expect(health.websocketPath, '/ws');
    expect(health.connectedClients, 3);
  });

  test('AuthApiService handles login, getCurrentUser, and logout token lifecycle',
      () async {
    final storage = InMemoryTokenStorage();
    Map<String, dynamic>? capturedLoginBody;

    final mockClient = MockClient((request) async {
      if (request.url.path == '/api/auth/login') {
        capturedLoginBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'ok': true,
            'token': 'issued-jwt-999',
            'tokenType': 'Bearer',
            'expiresIn': '8h',
            'user': {
              'id': 2,
              'username': 'nurse.priya',
              'fullName': 'Priya Sharma',
              'email': 'priya@sentinel.org',
              'role': 'nurse',
              'isActive': true,
            },
          }),
          200,
        );
      }

      if (request.url.path == '/api/auth/me') {
        expect(request.headers['Authorization'], 'Bearer issued-jwt-999');
        return http.Response(
          jsonEncode({
            'ok': true,
            'user': {
              'id': 2,
              'username': 'nurse.priya',
              'fullName': 'Priya Sharma',
              'role': 'nurse',
              'isActive': true,
            },
          }),
          200,
        );
      }

      if (request.url.path == '/api/auth/logout') {
        expect(request.headers['Authorization'], 'Bearer issued-jwt-999');
        return http.Response(
          jsonEncode({'ok': true, 'message': 'Logged out successfully'}),
          200,
        );
      }

      return http.Response('{}', 404);
    });

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    final auth = AuthApiService(client: client, tokenStorage: storage);

    final login = await auth.login(
      username: ' nurse.priya ',
      password: 'shift-password',
    );
    expect(capturedLoginBody, {'username': 'nurse.priya', 'password': 'shift-password'});
    expect(login.token, 'issued-jwt-999');
    expect(login.user.fullName, 'Priya Sharma');
    expect(await storage.getToken(), 'issued-jwt-999');

    final me = await auth.getCurrentUser();
    expect(me.username, 'nurse.priya');
    expect(me.role, 'nurse');

    await auth.logout();
    expect(await storage.getToken(), isNull);
  });

  test('AuthApiService.logout still clears local token when server rejects expired session with 401',
      () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('stale-jwt');

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'ok': false,
            'error': {'code': 'TOKEN_REVOKED', 'message': 'Token revoked'},
          }),
          401,
        ),
      ),
    );
    final auth = AuthApiService(client: client, tokenStorage: storage);

    await expectLater(auth.logout(), throwsA(isA<ApiException>()));
    expect(await storage.getToken(), isNull);
  });

  test('Patients, Vitals, Alerts, and Activity services parse backend contracts accurately',
      () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('nurse-jwt');

    final mockClient = MockClient((request) async {
      switch (request.url.path) {
        case '/api/patients':
          expect(request.url.queryParameters['status'], 'active');
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': [
                {
                  'id': 102,
                  'patientCode': 'PT-102',
                  'fullName': 'R. Patil',
                  'ward': 'Ward 2',
                  'bedNumber': 'Bed 02',
                  'status': 'active',
                  'activeAlertCount': 1,
                  'latestVital': {
                    'id': 501,
                    'heartRate': 124,
                    'spo2': 88,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'abnormal',
                    'recordedAt': '2026-12-01T10:42:00.000Z',
                  },
                },
              ],
              'pagination': {'limit': 50, 'offset': 0, 'count': 1},
            }),
            200,
          );

        case '/api/vitals':
          return http.Response(
            jsonEncode({
              'ok': true,
              'vitals': [
                {
                  'id': 501,
                  'patientId': 102,
                  'patientCode': 'PT-102',
                  'patientName': 'R. Patil',
                  'ward': 'Ward 2',
                  'bedNumber': 'Bed 02',
                  'heartRate': 124,
                  'spo2': 88,
                  'telemetryStatus': 'valid',
                  'clinicalStatus': 'abnormal',
                  'recordedAt': '2026-12-01T10:42:00.000Z',
                },
              ],
              'pagination': {'limit': 50, 'offset': 0, 'count': 1},
            }),
            200,
          );

        case '/api/alerts/12/acknowledge':
          expect(request.method, 'POST');
          expect(jsonDecode(request.body), {'note': 'Checking bedside monitor'});
          return http.Response(
            jsonEncode({
              'ok': true,
              'alert': {
                'id': 12,
                'patientId': 102,
                'patientCode': 'PT-102',
                'patientName': 'R. Patil',
                'ward': 'Ward 2',
                'bedNumber': 'Bed 02',
                'alertType': 'heart_rate_high',
                'severity': 'critical',
                'message': 'Heart rate 124 bpm exceeds 100 bpm',
                'status': 'acknowledged',
                'acknowledgementNote': 'Checking bedside monitor',
              },
            }),
            200,
          );

        case '/api/activity':
          return http.Response(
            jsonEncode({
              'ok': true,
              'activity': [
                {
                  'id': 91,
                  'userId': 2,
                  'username': 'nurse.priya',
                  'userFullName': 'Priya Sharma',
                  'userRole': 'nurse',
                  'action': 'alert_acknowledged',
                  'entityType': 'alert',
                  'patientId': 102,
                  'patientCode': 'PT-102',
                  'alertId': 12,
                  'metadata': {'severity': 'critical'},
                  'occurredAt': '2026-12-01T10:45:00.000Z',
                },
              ],
              'pagination': {'limit': 50, 'offset': 0, 'count': 1},
            }),
            200,
          );
      }

      return http.Response('{}', 404);
    });

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );

    final patientsPage =
        await PatientsApiService(client).listPatients(status: 'active');
    expect(patientsPage.patients.length, 1);
    expect(patientsPage.patients.first.patientCode, 'PT-102');
    expect(patientsPage.patients.first.latestVital?.heartRate, 124);

    final vitalsPage = await VitalsApiService(client).listVitals(patientId: 102);
    expect(vitalsPage.vitals.length, 1);
    expect(vitalsPage.vitals.first.spo2, 88);

    final ackAlert = await AlertsApiService(client)
        .acknowledgeAlert(12, note: 'Checking bedside monitor');
    expect(ackAlert.status, 'acknowledged');
    expect(ackAlert.acknowledgementNote, 'Checking bedside monitor');

    final activityPage = await ActivityApiService(client).listActivity();
    expect(activityPage.activity.length, 1);
    expect(activityPage.activity.first.action, 'alert_acknowledged');
    expect(activityPage.activity.first.metadata?['severity'], 'critical');
  });
}
