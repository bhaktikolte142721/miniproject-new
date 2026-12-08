import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/core/routing/app_routes.dart';
import 'package:sentinel_ward_mobile/main.dart';
import 'package:sentinel_ward_mobile/models/api/api_models.dart';
import 'package:sentinel_ward_mobile/models/realtime/realtime_event.dart';
import 'package:sentinel_ward_mobile/services/api/alerts_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/services/realtime/alarm_audio_service.dart';
import 'package:sentinel_ward_mobile/services/realtime/alarm_controller.dart';
import 'package:sentinel_ward_mobile/services/realtime/realtime_client.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_bottom_nav.dart';

class _RecordingAlarmAudioTransport implements AlarmAudioTransport {
  final List<String> playedAssets = <String>[];
  int stopCalls = 0;
  int disposeCalls = 0;
  bool shouldThrowOnPlay = false;

  @override
  Future<void> play({
    required String assetPath,
    double volume = 1.0,
  }) async {
    if (shouldThrowOnPlay) {
      throw StateError('Simulated audio failure');
    }
    playedAssets.add(assetPath);
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class _FakeRealtimeChannel implements RealtimeChannel {
  final StreamController<dynamic> controller = StreamController<dynamic>();
  bool closed = false;

  void pushJson(Map<String, dynamic> data) {
    if (!controller.isClosed) {
      controller.add(jsonEncode(data));
    }
  }

  void pushRaw(String text) {
    if (!controller.isClosed) {
      controller.add(text);
    }
  }

  @override
  Stream<dynamic> get stream => controller.stream;

  @override
  Future<void> close() async {
    closed = true;
    if (!controller.isClosed) {
      if (controller.hasListener) {
        await controller.close();
      } else {
        unawaited(controller.close());
      }
    }
  }
}

void main() {
  final fixedNow = DateTime.utc(2026, 12, 2, 12, 0, 0);

  void setPhoneViewport(
    WidgetTester tester, [
    Size size = const Size(390, 844),
  ]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Map<String, dynamic> alertPayload({
    required int id,
    required int patientId,
    String patientCode = 'PT-102',
    String patientName = 'R. Patil',
    String ward = 'Ward 2',
    String bedNumber = 'Bed 02',
    String alertType = 'heart_rate_high',
    String severity = 'critical',
    String message = 'Heart rate above 100 bpm (128 bpm)',
    String status = 'active',
    DateTime? triggeredAt,
    String? acknowledgedByName,
    DateTime? acknowledgedAt,
    String? resolvedByName,
    DateTime? resolvedAt,
    String? resolutionNote,
  }) {
    return {
      'id': id,
      'patientId': patientId,
      'patientCode': patientCode,
      'patientName': patientName,
      'ward': ward,
      'bedNumber': bedNumber,
      'alertType': alertType,
      'severity': severity,
      'message': message,
      'status': status,
      'triggeredAt': (triggeredAt ?? fixedNow).toIso8601String(),
      'acknowledgedByName': acknowledgedByName,
      'acknowledgedAt': acknowledgedAt?.toIso8601String(),
      'resolvedByName': resolvedByName,
      'resolvedAt': resolvedAt?.toIso8601String(),
      'resolutionNote': resolutionNote,
    };
  }

  test('ApiConfig.buildWebSocketUri converts http/https bases to ws/wss /ws', () {
    expect(
      const ApiConfig.local().buildWebSocketUri().toString(),
      'ws://127.0.0.1:3000/ws',
    );
    expect(
      const ApiConfig.production().buildWebSocketUri().toString(),
      'wss://miniproject-new-production.up.railway.app/ws',
    );
  });

  testWidgets('initial login route does not notify alarms during widget build',
      (WidgetTester tester) async {
    final storage = InMemoryTokenStorage();
    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'ok': true,
            'alerts': [],
            'pagination': {'limit': 200, 'offset': 0, 'count': 0},
          }),
          200,
        ),
      ),
    );
    final realtimeClient = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      connector: (_, _) async => _FakeRealtimeChannel(),
    );
    final alarmController = AlarmController(
      alertsApiService: AlertsApiService(apiClient),
      realtimeClient: realtimeClient,
      audioService: AlarmAudioService(
        transport: _RecordingAlarmAudioTransport(),
        hapticTrigger: (_) async {},
      ),
    );

    await tester.pumpWidget(
      SentinelWardApp(
        initialRoute: AppRoutes.login,
        apiClient: apiClient,
        realtimeClient: realtimeClient,
        alarmController: alarmController,
        enableRealtime: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);

    alarmController.dispose();
    realtimeClient.dispose();
    apiClient.close();
  });

  test('RealtimeClient authenticates /ws with JWT, maintains one socket, decodes events, reconnects, and cleans up on disconnect',
      () async {
    final storage = InMemoryTokenStorage();
    final createdChannels = <_FakeRealtimeChannel>[];
    final capturedHeaders = <Map<String, String>>[];

    final client = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      baseReconnectDelay: const Duration(milliseconds: 20),
      maxReconnectDelay: const Duration(milliseconds: 40),
      connector: (uri, headers) async {
        expect(uri.toString(), 'ws://127.0.0.1:3000/ws');
        capturedHeaders.add(headers);
        final ch = _FakeRealtimeChannel();
        createdChannels.add(ch);
        return ch;
      },
    );

    // Unauthenticated connect attempt stays disconnected.
    await client.connect();
    expect(client.status.value, RealtimeConnectionStatus.disconnected);
    expect(createdChannels, isEmpty);

    // Authenticated connect passes Bearer JWT and maintains a single shared channel.
    await storage.saveToken('jwt-ws-token');
    await client.connect();
    await client.connect();
    expect(createdChannels.length, 1);
    expect(capturedHeaders.single['Authorization'], 'Bearer jwt-ws-token');
    expect(client.status.value, RealtimeConnectionStatus.connected);

    final received = <RealtimeEvent>[];
    final sub = client.events.listen(received.add);

    createdChannels.first.pushRaw('not-valid-json');
    createdChannels.first.pushJson({
      'type': 'connection_ack',
      'timestamp': fixedNow.toIso8601String(),
    });
    createdChannels.first.pushJson({
      'type': 'critical_alarm',
      'payload': {'alert': alertPayload(id: 91, patientId: 102)},
      'timestamp': fixedNow.toIso8601String(),
    });

    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(received.length, 2);
    expect(received.first.type, RealtimeEventType.connectionAck);
    expect(received.last.type, RealtimeEventType.criticalAlarm);
    expect(received.last.alert?.id, 91);

    // Unexpected drop schedules reconnect cleanly.
    await createdChannels.first.close();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(createdChannels.length, greaterThanOrEqualTo(2));
    expect(client.status.value, RealtimeConnectionStatus.connected);

    // Explicit disconnect stops reconnects and closes active socket.
    await client.disconnect();
    expect(client.status.value, RealtimeConnectionStatus.disconnected);
    expect(createdChannels.last.closed, isTrue);

    await sub.cancel();
    client.dispose();
  });

  test(
      'AlarmAudioService & AlarmController play bundled critical_alarm.mp3 + haptics, avoid duplicate overlap, stop on ack/resolve/mute/logout, and handle errors safely',
      () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('nurse-jwt');
    final channel = _FakeRealtimeChannel();
    final transport = _RecordingAlarmAudioTransport();
    final hapticModes = <AlarmAudioMode>[];

    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/alerts') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [],
              'pagination': {'limit': 200, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        if (request.url.path == '/api/alerts/801/acknowledge') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alert': alertPayload(
                id: 801,
                patientId: 102,
                status: 'acknowledged',
              ),
            }),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    final realtimeClient = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      connector: (_, _) async => channel,
    );
    final audioService = AlarmAudioService(
      transport: transport,
      hapticTrigger: (mode) async => hapticModes.add(mode),
      criticalPulseInterval: const Duration(milliseconds: 35),
      warningPulseInterval: const Duration(milliseconds: 80),
    );
    final alarmController = AlarmController(
      alertsApiService: AlertsApiService(apiClient),
      realtimeClient: realtimeClient,
      audioService: audioService,
    );

    await alarmController.startSession();
    expect(transport.playedAssets, isEmpty);

    // 1. Critical alarm plays critical_alarm.mp3 + haptic and pulses periodically
    channel.pushJson({
      'type': 'critical_alarm',
      'payload': {'alert': alertPayload(id: 801, patientId: 102)},
    });
    await Future<void>.delayed(const Duration(milliseconds: 55));
    expect(alarmController.currentAudioMode, AlarmAudioMode.critical);
    expect(transport.playedAssets.length, greaterThanOrEqualTo(2));
    expect(
      transport.playedAssets.every((p) => p == AlarmAudioService.criticalAssetPath),
      isTrue,
    );
    expect(hapticModes.where((m) => m == AlarmAudioMode.critical).length,
        greaterThanOrEqualTo(2));

    // 2. Repeated vitals_update frames do not restart or reset active alarm mode
    final playsBeforeVitals = transport.playedAssets.length;
    channel.pushJson({
      'type': 'vitals_update',
      'payload': {
        'vital': {
          'id': 8801,
          'patientId': 102,
          'heartRate': 132,
          'spo2': 87,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'abnormal',
          'recordedAt': fixedNow.toIso8601String(),
        },
      },
    });
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(alarmController.currentAudioMode, AlarmAudioMode.critical);
    expect(transport.playedAssets.length - playsBeforeVitals, lessThanOrEqualTo(1));

    // 3. Acknowledge stops alarm sound immediately
    await alarmController.acknowledgeAlert(801);
    expect(alarmController.currentAudioMode, AlarmAudioMode.none);
    expect(transport.stopCalls, greaterThanOrEqualTo(1));

    // 4. Another critical alarm plays sound again, then alarm_resolved stops it
    final playsBeforeSecond = transport.playedAssets.length;
    channel.pushJson({
      'type': 'critical_alarm',
      'payload': {'alert': alertPayload(id: 802, patientId: 103)},
    });
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(alarmController.currentAudioMode, AlarmAudioMode.critical);
    expect(transport.playedAssets.length, greaterThan(playsBeforeSecond));

    channel.pushJson({
      'type': 'alarm_resolved',
      'payload': {
        'alert': alertPayload(id: 802, patientId: 103, status: 'resolved'),
      },
    });
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(alarmController.currentAudioMode, AlarmAudioMode.none);

    // 5. Mute suppresses next critical alarm; unmute allows playback cleanly
    alarmController.toggleSound();
    expect(alarmController.soundEnabled, isFalse);
    final playsWhileMuted = transport.playedAssets.length;
    channel.pushJson({
      'type': 'critical_alarm',
      'payload': {'alert': alertPayload(id: 803, patientId: 104)},
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(alarmController.currentAudioMode, AlarmAudioMode.none);
    expect(transport.playedAssets.length, playsWhileMuted);

    alarmController.toggleSound();
    await Future<void>.delayed(const Duration(milliseconds: 15));
    expect(alarmController.currentAudioMode, AlarmAudioMode.critical);
    expect(transport.playedAssets.length, greaterThan(playsWhileMuted));

    // 6. Transport failure does not crash, and logout stops/disposes cleanly
    transport.shouldThrowOnPlay = true;
    await Future<void>.delayed(const Duration(milliseconds: 45));
    await alarmController.stopSession();
    expect(alarmController.currentAudioMode, AlarmAudioMode.none);

    await audioService.dispose();
    expect(transport.disposeCalls, 1);
    await channel.close();
    alarmController.dispose();
    realtimeClient.dispose();
  });

  test('haptic failures do not suppress critical alarm audio', () async {
    final transport = _RecordingAlarmAudioTransport();
    final audioService = AlarmAudioService(
      transport: transport,
      hapticTrigger: (_) async => throw StateError('Simulated haptic failure'),
    );

    await audioService.syncAlarmState(
      sessionActive: true,
      soundEnabled: true,
      hasCritical: true,
      hasWarning: false,
    );

    expect(transport.playedAssets, [AlarmAudioService.criticalAssetPath]);

    await audioService.stopAll();
    await audioService.dispose();
  });

  testWidgets(
      'GlobalAlarmBanner displays active critical alarm across routes, triggers feedback once, prevents minimizing critical, acknowledges via REST, and resolves via WebSocket',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));
    final storage = InMemoryTokenStorage();
    await storage.saveToken('nurse-jwt');
    final channel = _FakeRealtimeChannel();
    var feedbackCalls = 0;
    var acknowledgeCalls = 0;

    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/alerts') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [],
              'pagination': {'limit': 200, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        if (request.url.path == '/api/alerts/501/acknowledge' &&
            request.method == 'POST') {
          acknowledgeCalls++;
          return http.Response(
            jsonEncode({
              'ok': true,
              'alert': alertPayload(
                id: 501,
                patientId: 102,
                status: 'acknowledged',
                acknowledgedByName: 'Priya Sharma',
                acknowledgedAt: fixedNow,
              ),
            }),
            200,
          );
        }
        if (request.url.path == '/api/patients') {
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
                  'activeAlertCount': 0,
                  'latestVital': {
                    'id': 1,
                    'heartRate': 78,
                    'spo2': 97,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'normal',
                    'recordedAt': DateTime.now().toUtc().toIso8601String(),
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
        return http.Response('{}', 404);
      }),
    );

    final realtimeClient = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      connector: (_, _) async => channel,
    );
    final alarmController = AlarmController(
      alertsApiService: AlertsApiService(apiClient),
      realtimeClient: realtimeClient,
      onNewAlarmFeedback: (_) async {
        feedbackCalls++;
      },
    );

    await tester.pumpWidget(
      SentinelWardApp(
        initialRoute: AppRoutes.liveWard,
        initialUser: const ApiUser(
          id: 1,
          username: 'nurse.priya',
          fullName: 'Priya Sharma',
          role: 'nurse',
          isActive: true,
        ),
        apiClient: apiClient,
        realtimeClient: realtimeClient,
        alarmController: alarmController,
        enableRealtime: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('global_alarm_banner')), findsNothing);
    expect(find.text('78 bpm'), findsOneWidget);

    // 1. Live vitals_update pushes patient HR/SpO2 to critical immediately
    channel.pushJson({
      'type': 'vitals_update',
      'payload': {
        'vital': {
          'id': 99,
          'patientId': 102,
          'patientCode': 'PT-102',
          'patientName': 'R. Patil',
          'ward': 'Ward 2',
          'bedNumber': 'Bed 02',
          'heartRate': 128,
          'spo2': 88,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'abnormal',
          'recordedAt': DateTime.now().toUtc().toIso8601String(),
        },
      },
    });
    await tester.pumpAndSettle();
    expect(find.text('128 bpm'), findsOneWidget);
    expect(find.text('88%'), findsOneWidget);
    expect(find.text('1 Critical'), findsOneWidget);

    // 2. Live warning alarm first -> minimizable; then critical alarm -> cannot minimize + plays feedback once
    channel.pushJson({
      'type': 'critical_alarm',
      'payload': {
        'alert': alertPayload(
          id: 500,
          patientId: 102,
          alertType: 'telemetry_stale',
          severity: 'warning',
          message: 'Telemetry reading is stale (older than 30s)',
          status: 'active',
        ),
      },
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('global_alarm_minimize_button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('global_alarm_minimize_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('global_alarm_minimized_pill')), findsOneWidget);

    channel.pushJson({
      'type': 'critical_alarm',
      'payload': {
        'alert': alertPayload(id: 501, patientId: 102, severity: 'critical'),
      },
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('global_alarm_banner')), findsOneWidget);
    expect(find.text('CRITICAL ALERT'), findsOneWidget);
    expect(find.byKey(const Key('global_alarm_minimize_button')), findsNothing);
    expect(feedbackCalls, 2);

    // Duplicate critical_alarm update for same open alert does NOT re-trigger feedback
    channel.pushJson({
      'type': 'critical_alarm',
      'payload': {
        'alert': alertPayload(id: 501, patientId: 102, severity: 'critical'),
      },
    });
    await tester.pump();
    expect(feedbackCalls, 2);

    // Bottom nav badge shows 2 active alarms
    expect(
      tester
          .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
          .activeAlertCount,
      2,
    );

    // Acknowledge critical alarm via real REST POST /api/alerts/501/acknowledge
    await tester.tap(find.byKey(const Key('global_alarm_ack_button')));
    await tester.pumpAndSettle();
    expect(acknowledgeCalls, 1);

    // Resolve remaining warning alert over WebSocket (backend auto-resolve)
    channel.pushJson({
      'type': 'alarm_resolved',
      'payload': {
        'alert': alertPayload(
          id: 500,
          patientId: 102,
          alertType: 'telemetry_stale',
          severity: 'warning',
          status: 'resolved',
          resolutionNote: 'Auto-resolved: fresh valid telemetry received',
        ),
      },
    });
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('global_alarm_banner')), findsNothing);
    expect(
      tester
          .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
          .activeAlertCount,
      0,
    );

    await channel.close();
    alarmController.dispose();
    realtimeClient.dispose();
  });

  testWidgets(
      'AlertsScreen & PatientDetailScreen stay synchronized with WebSocket events, handle REST errors cleanly, and disconnect on logout',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));
    final storage = InMemoryTokenStorage();
    await storage.saveToken('nurse-jwt');
    final channel = _FakeRealtimeChannel();
    var resolveAttempts = 0;

    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/logout') {
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        if (request.url.path == '/api/alerts' && request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [
                alertPayload(
                  id: 701,
                  patientId: 302,
                  patientCode: 'PT-302',
                  patientName: 'S. Verma',
                  bedNumber: 'Bed 12',
                  alertType: 'spo2_low',
                  severity: 'critical',
                  message: 'SpO2 below 92% (88%)',
                  status: 'acknowledged',
                  acknowledgedByName: 'Nurse Priya',
                  acknowledgedAt: fixedNow,
                ),
              ],
              'pagination': {'limit': 200, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }
        if (request.url.path == '/api/alerts/701/resolve' &&
            request.method == 'POST') {
          resolveAttempts++;
          return http.Response(
            jsonEncode({
              'ok': false,
              'error': {
                'code': 'CONDITION_STILL_ACTIVE',
                'message':
                    'Cannot resolve alert while spo2 low condition persists.',
              },
            }),
            409,
          );
        }
        if (request.url.path == '/api/patients/302') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patient': {
                'id': 302,
                'patientCode': 'PT-302',
                'fullName': 'S. Verma',
                'ward': 'Ward 4',
                'bedNumber': 'Bed 12',
                'status': 'active',
                'activeAlertCount': 1,
                'latestVital': {
                  'id': 10,
                  'heartRate': 82,
                  'spo2': 88,
                  'telemetryStatus': 'valid',
                  'clinicalStatus': 'abnormal',
                  'recordedAt': DateTime.now().toUtc().toIso8601String(),
                },
              },
            }),
            200,
          );
        }
        if (request.url.path == '/api/patients/302/vitals') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': 302,
              'vitals': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    final realtimeClient = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      connector: (_, _) async => channel,
    );
    final alarmController = AlarmController(
      alertsApiService: AlertsApiService(apiClient),
      realtimeClient: realtimeClient,
      onNewAlarmFeedback: (_) async {},
    );

    await tester.pumpWidget(
      SentinelWardApp(
        initialRoute: AppRoutes.alerts,
        initialUser: const ApiUser(
          id: 1,
          username: 'nurse.priya',
          fullName: 'Priya Sharma',
          role: 'nurse',
          isActive: true,
        ),
        apiClient: apiClient,
        realtimeClient: realtimeClient,
        alarmController: alarmController,
        enableRealtime: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('alert_card_701')), findsOneWidget);

    // Tapping Resolve when backend rejects with 409 surfaces error banner cleanly
    await tester.tap(find.byKey(const ValueKey<String>('alert_resolve_701')));
    await tester.pumpAndSettle();
    expect(resolveAttempts, 1);
    expect(find.byKey(const Key('alerts_action_error_banner')), findsOneWidget);
    expect(
      find.textContaining('Cannot resolve alert while spo2 low condition persists.'),
      findsOneWidget,
    );

    // Navigate to Patient Detail and verify WebSocket vitals_update + alarm_resolved updates UI live
    await tester.tap(find.byKey(const ValueKey<String>('alert_view_patient_701')));
    await tester.pumpAndSettle();
    expect(find.text('Patient Detail'), findsOneWidget);
    expect(find.text('88 %'), findsOneWidget);

    channel.pushJson({
      'type': 'vitals_update',
      'payload': {
        'vital': {
          'id': 11,
          'patientId': 302,
          'patientCode': 'PT-302',
          'patientName': 'S. Verma',
          'ward': 'Ward 4',
          'bedNumber': 'Bed 12',
          'heartRate': 76,
          'spo2': 98,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'normal',
          'recordedAt': DateTime.now().toUtc().toIso8601String(),
        },
      },
    });
    channel.pushJson({
      'type': 'alarm_resolved',
      'payload': {
        'alert': alertPayload(
          id: 701,
          patientId: 302,
          status: 'resolved',
          resolutionNote: 'Auto-resolved: vital returned within configured normal range',
        ),
      },
    });
    await tester.pumpAndSettle();
    expect(find.text('98 %'), findsOneWidget);

    // Back to Alerts and confirm Logout disconnects WebSocket & clears alarm session
    await tester.tap(find.byKey(const Key('patient_detail_back_button')));
    await tester.pumpAndSettle();
    expect(find.text('Resolved (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('app_bar_logout_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout_confirm_button')));
    await tester.pumpAndSettle();

    expect(realtimeClient.status.value, RealtimeConnectionStatus.disconnected);
    expect(alarmController.isSessionActive, isFalse);
    expect(alarmController.allAlerts, isEmpty);

    await channel.close();
    alarmController.dispose();
    realtimeClient.dispose();
  });

  test('RealtimeClient recovers from disconnect-during-connect race and AlarmController ensureRealtimeConnected',
      () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('race-jwt');

    final firstAttemptGate = Completer<void>();
    final createdChannels = <_FakeRealtimeChannel>[];
    var attempts = 0;

    final client = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      connector: (uri, headers) async {
        attempts += 1;
        if (attempts == 1) {
          await firstAttemptGate.future;
        }
        final ch = _FakeRealtimeChannel();
        createdChannels.add(ch);
        return ch;
      },
    );

    final firstConnect = client.connect();
    await Future<void>.delayed(Duration.zero);
    await client.disconnect();
    final secondConnect = client.connect();
    firstAttemptGate.complete();

    await firstConnect;
    await secondConnect;
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(attempts, 2);
    expect(createdChannels.length, 2);
    expect(createdChannels.first.closed, isTrue);
    expect(createdChannels.last.closed, isFalse);
    expect(client.status.value, RealtimeConnectionStatus.connected);

    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'ok': true,
            'alerts': [],
            'pagination': {'limit': 200, 'offset': 0, 'count': 0},
          }),
          200,
        ),
      ),
    );
    final controller = AlarmController(
      alertsApiService: AlertsApiService(apiClient),
      realtimeClient: client,
      audioService: AlarmAudioService(transport: _RecordingAlarmAudioTransport()),
    );

    await controller.startSession();
    await createdChannels.last.close();
    await Future<void>.delayed(Duration.zero);
    expect(client.status.value, RealtimeConnectionStatus.disconnected);

    await controller.ensureRealtimeConnected();
    expect(client.status.value, RealtimeConnectionStatus.connected);

    await controller.stopSession();
    controller.dispose();
    client.dispose();
  });

  test('AlarmController resyncs alarms missed during reconnect when an earlier snapshot is in flight',
      () async {
    final storage = InMemoryTokenStorage();
    await storage.saveToken('recovery-jwt');

    final firstSnapshotRequestsStarted = Completer<void>();
    final releaseFirstSnapshot = Completer<void>();
    final recoverySnapshotRequestsFinished = Completer<void>();
    var alertRequestCount = 0;
    final missedAlarm = alertPayload(id: 991, patientId: 102);

    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path != '/api/alerts') {
          return http.Response('{}', 404);
        }

        alertRequestCount += 1;
        if (alertRequestCount <= 2) {
          if (alertRequestCount == 2) {
            firstSnapshotRequestsStarted.complete();
          }
          await releaseFirstSnapshot.future;
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [],
              'pagination': {'limit': 200, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }

        if (alertRequestCount == 4) {
          recoverySnapshotRequestsFinished.complete();
        }
        return http.Response(
          jsonEncode({
            'ok': true,
            'alerts': [missedAlarm],
            'pagination': {'limit': 200, 'offset': 0, 'count': 1},
          }),
          200,
        );
      }),
    );

    final channels = <_FakeRealtimeChannel>[];
    final realtimeClient = RealtimeClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      connector: (_, _) async {
        final channel = _FakeRealtimeChannel();
        channels.add(channel);
        return channel;
      },
    );
    final audioService = AlarmAudioService(
      transport: _RecordingAlarmAudioTransport(),
      hapticTrigger: (_) async {},
    );
    final controller = AlarmController(
      alertsApiService: AlertsApiService(apiClient),
      realtimeClient: realtimeClient,
      audioService: audioService,
    );

    final startSession = controller.startSession();
    await firstSnapshotRequestsStarted.future;

    await channels.first.close();
    await controller.ensureRealtimeConnected();
    expect(channels, hasLength(2));

    releaseFirstSnapshot.complete();
    await startSession;
    await recoverySnapshotRequestsFinished.future;
    await Future<void>.delayed(Duration.zero);

    expect(controller.activeAlarms.map((alarm) => alarm.id), contains(991));

    await controller.stopSession();
    controller.dispose();
    realtimeClient.dispose();
    await audioService.dispose();
    apiClient.close();
  });
}
