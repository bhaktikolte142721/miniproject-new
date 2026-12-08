import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/screens/live_ward/live_ward_screen.dart';
import 'package:sentinel_ward_mobile/services/api/alerts_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/patients_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/services/api/vitals_api_service.dart';
import 'package:sentinel_ward_mobile/services/realtime/alarm_audio_service.dart';
import 'package:sentinel_ward_mobile/services/realtime/alarm_controller.dart';
import 'package:sentinel_ward_mobile/services/realtime/realtime_client.dart';
import 'package:sentinel_ward_mobile/widgets/global_alarm_banner.dart';

class _NoopAudioTransport implements AlarmAudioTransport {
  @override
  Future<void> dispose() async {}

  @override
  Future<void> play({required String assetPath, double volume = 1.0}) async {}

  @override
  Future<void> stop() async {}
}

class _ControllableRealtimeChannel implements RealtimeChannel {
  final StreamController<dynamic> controller = StreamController<dynamic>();

  void pushJson(Map<String, dynamic> data) {
    if (!controller.isClosed) {
      controller.add(jsonEncode(data));
    }
  }

  @override
  Stream<dynamic> get stream => controller.stream;

  @override
  Future<void> close() async {
    if (!controller.isClosed) {
      unawaited(controller.close());
    }
  }
}

void main() {
  test('ApiConfig.resolve rejects non-local cleartext HTTP URLs in production', () {
    expect(
      () => ApiConfig.resolve(
        envOverride: 'production',
        urlOverride: 'http://example.com',
      ),
      throwsArgumentError,
    );
    expect(
      () => ApiConfig.resolve(
        urlOverride: 'http://miniproject-new-production.up.railway.app',
      ),
      throwsArgumentError,
    );

    final httpsProd = ApiConfig.resolve(
      urlOverride: 'https://custom-ward.example.org/',
    );
    expect(httpsProd.environment, ApiEnvironment.production);
    expect(httpsProd.baseUrl, 'https://custom-ward.example.org');
  });

  testWidgets(
      'LiveWardScreen and GlobalAlarmBanner truthfully surface WebSocket connection drops and recovery',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final tokenStorage = InMemoryTokenStorage();
    await tokenStorage.saveToken('test-jwt-token');

    final mockClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: tokenStorage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/patients') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': [
                {
                  'id': 1,
                  'patientCode': 'PT-01',
                  'fullName': 'A. Verma',
                  'ward': 'Ward 2',
                  'bedNumber': '01',
                  'status': 'active',
                  'activeAlertCount': 0,
                  'latestVital': {
                    'id': 11,
                    'heartRate': 76,
                    'spo2': 98,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'normal',
                    'recordedAt': '2026-12-02T12:00:00Z',
                  },
                },
              ],
              'pagination': {'limit': 100, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }
        if (request.url.path == '/api/vitals') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'vitals': [],
              'pagination': {'limit': 200, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'ok': true,
            'alerts': [],
            'pagination': {'limit': 200, 'offset': 0, 'count': 0},
          }),
          200,
        );
      }),
    );

    final channels = <_ControllableRealtimeChannel>[];
    var failConnect = false;
    final realtimeClient = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: tokenStorage,
      baseReconnectDelay: const Duration(milliseconds: 50),
      maxReconnectDelay: const Duration(milliseconds: 100),
      connector: (uri, headers) async {
        if (failConnect) {
          throw StateError('Simulated network loss');
        }
        final ch = _ControllableRealtimeChannel();
        channels.add(ch);
        return ch;
      },
    );

    final alarmController = AlarmController(
      alertsApiService: AlertsApiService(mockClient),
      realtimeClient: realtimeClient,
      audioService: AlarmAudioService(transport: _NoopAudioTransport()),
    );
    await alarmController.startSession();
    channels.first.pushJson({'type': 'connection_ack'});
    await tester.pump();

    await tester.pumpWidget(
      MaterialApp(
        home: AlarmScope(
          controller: alarmController,
          child: Column(
            children: [
              GlobalAlarmBanner(
                controller: alarmController,
                onViewPatient: (_) {},
                onOpenAlerts: () {},
              ),
              Expanded(
                child: LiveWardScreen(
                  patientsApiService: PatientsApiService(mockClient),
                  vitalsApiService: VitalsApiService(mockClient),
                  authApiService: AuthApiService(
                    client: mockClient,
                    tokenStorage: tokenStorage,
                  ),
                  alarmController: alarmController,
                  nowProvider: () => DateTime.utc(2026, 12, 2, 12, 0, 5),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Stream Connected'), findsOneWidget);
    expect(find.byKey(const Key('global_realtime_lost_banner')), findsNothing);

    // Drop the active socket while next reconnect fails briefly
    failConnect = true;
    await channels.first.close();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Live Stream Disconnected'), findsOneWidget);
    expect(find.byKey(const Key('global_realtime_lost_banner')), findsOneWidget);

    // Allow reconnect attempt to reach reconnecting -> connected
    failConnect = false;
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Live Stream Connected'), findsOneWidget);
    expect(find.byKey(const Key('global_realtime_lost_banner')), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    unawaited(alarmController.stopSession());
    await tester.pumpAndSettle();
    alarmController.dispose();
    realtimeClient.dispose();
    mockClient.close();
  });
}
