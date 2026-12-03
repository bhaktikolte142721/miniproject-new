import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/core/routing/app_routes.dart';
import 'package:sentinel_ward_mobile/core/theme/app_theme.dart';
import 'package:sentinel_ward_mobile/main.dart';
import 'package:sentinel_ward_mobile/models/api/api_models.dart';
import 'package:sentinel_ward_mobile/screens/live_ward/live_ward_screen.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/patients_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/services/api/vitals_api_service.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_bottom_nav.dart';

void main() {
  final fixedNow = DateTime.utc(2026, 12, 1, 12, 0, 0);

  void setPhoneViewport(
    WidgetTester tester, [
    Size size = const Size(390, 844),
  ]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget buildLiveWardWithMock({
    required MockClient mockClient,
    InMemoryTokenStorage? tokenStorage,
  }) {
    final storage = tokenStorage ?? InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    return MaterialApp(
      theme: AppTheme.light,
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.liveWard || settings.name == '/') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => LiveWardScreen(
              patientsApiService: PatientsApiService(client),
              vitalsApiService: VitalsApiService(client),
              nowProvider: () => fixedNow,
            ),
          );
        }
        return AppRouterFallback.routeFor(settings);
      },
      initialRoute: AppRoutes.liveWard,
    );
  }

  testWidgets('Live Ward shows loading state while REST request is pending without fake patients',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final completer = Completer<http.Response>();

    await tester.pumpWidget(
      buildLiveWardWithMock(
        mockClient: MockClient((_) => completer.future),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('live_ward_loading_card')), findsOneWidget);
    expect(find.text('Loading ward patients...'), findsOneWidget);
    expect(find.text('Syncing REST...'), findsOneWidget);
    // Must not display hardcoded mock counts or patients while loading
    expect(find.text('24 Patients'), findsNothing);
    expect(find.text('R. Patil'), findsNothing);

    completer.complete(
      http.Response(
        jsonEncode({
          'ok': true,
          'patients': [],
          'pagination': {'limit': 100, 'offset': 0, 'count': 0},
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets(
      'Live Ward fetches active patients & vitals, maps LIVE/STALE/NO RECENT SIGNAL/Critical, computes summary counts, and handles 390x844',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));
    final storage = InMemoryTokenStorage();
    await storage.saveToken('nurse-jwt-123');

    String? observedAuthHeader;

    final mockClient = MockClient((request) async {
      observedAuthHeader = request.headers['Authorization'];

      if (request.url.path == '/api/patients') {
        expect(request.url.queryParameters['status'], 'active');
        return http.Response(
          jsonEncode({
            'ok': true,
            'patients': [
              {
                'id': 1,
                'patientCode': 'PT-201',
                'fullName': 'N. Rao',
                'ward': 'ICU North',
                'bedNumber': 'Bed 01',
                'status': 'active',
                'activeAlertCount': 0,
                'latestVital': {
                  'id': 11,
                  'heartRate': 76,
                  'spo2': 98,
                  'telemetryStatus': 'valid',
                  'clinicalStatus': 'normal',
                  'recordedAt': fixedNow
                      .subtract(const Duration(seconds: 6))
                      .toIso8601String(),
                },
              },
              {
                'id': 2,
                'patientCode': 'PT-202',
                'fullName': 'V. Kulkarni',
                'ward': 'ICU North',
                'bedNumber': 'Bed 02',
                'status': 'active',
                'activeAlertCount': 1,
                'latestVital': {
                  'id': 12,
                  'heartRate': 128,
                  'spo2': 89,
                  'telemetryStatus': 'valid',
                  'clinicalStatus': 'abnormal',
                  'recordedAt': fixedNow
                      .subtract(const Duration(seconds: 4))
                      .toIso8601String(),
                },
              },
              {
                'id': 3,
                'patientCode': 'PT-203',
                'fullName': 'K. Deshmukh',
                'ward': 'ICU North',
                'bedNumber': 'Bed 03',
                'status': 'active',
                'activeAlertCount': 0,
                'latestVital': {
                  'id': 13,
                  'heartRate': 82,
                  'spo2': 96,
                  'telemetryStatus': 'valid',
                  'clinicalStatus': 'normal',
                  // 2 minutes old (> 30s -> STALE, never LIVE/Normal)
                  'recordedAt': fixedNow
                      .subtract(const Duration(minutes: 2))
                      .toIso8601String(),
                },
              },
              {
                'id': 4,
                'patientCode': 'PT-204',
                'fullName': 'P. Mehta',
                'ward': 'ICU North',
                'bedNumber': 'Bed 04',
                'status': 'active',
                'activeAlertCount': 0,
                'latestVital': null,
              },
            ],
            'pagination': {'limit': 100, 'offset': 0, 'count': 4},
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
    });

    await tester.pumpWidget(
      buildLiveWardWithMock(mockClient: mockClient, tokenStorage: storage),
    );
    await tester.pumpAndSettle();

    expect(observedAuthHeader, 'Bearer nurse-jwt-123');
    expect(find.text('Live Ward'), findsOneWidget);
    expect(find.text('REST Connected'), findsOneWidget);

    // Derived summary counts (4 total, 1 critical, 2 attention = 1 stale + 1 no-signal)
    expect(find.text('4 Patients'), findsOneWidget);
    expect(find.text('1 Critical'), findsOneWidget);
    expect(find.text('2 Attention'), findsOneWidget);

    // Normal + LIVE
    final normalCard = find.byKey(const ValueKey<String>('patient_card_PT-201'));
    expect(normalCard, findsOneWidget);
    expect(find.descendant(of: normalCard, matching: find.text('N. Rao')), findsOneWidget);
    expect(find.descendant(of: normalCard, matching: find.text('76 bpm')), findsOneWidget);
    expect(find.descendant(of: normalCard, matching: find.text('98%')), findsOneWidget);
    expect(find.descendant(of: normalCard, matching: find.text('LIVE')), findsOneWidget);
    expect(find.descendant(of: normalCard, matching: find.text('Normal')), findsOneWidget);

    // Critical + LIVE
    final criticalCard = find.byKey(const ValueKey<String>('patient_card_PT-202'));
    expect(criticalCard, findsOneWidget);
    expect(find.descendant(of: criticalCard, matching: find.text('V. Kulkarni')), findsOneWidget);
    expect(find.descendant(of: criticalCard, matching: find.text('128 bpm')), findsOneWidget);
    expect(find.descendant(of: criticalCard, matching: find.text('89%')), findsOneWidget);
    expect(find.descendant(of: criticalCard, matching: find.text('Critical')), findsOneWidget);

    // STALE (> 30s) — never LIVE or Normal
    final staleCard = find.byKey(const ValueKey<String>('patient_card_PT-203'));
    await tester.scrollUntilVisible(staleCard, 200);
    expect(staleCard, findsOneWidget);
    expect(find.descendant(of: staleCard, matching: find.text('K. Deshmukh')), findsOneWidget);
    expect(find.descendant(of: staleCard, matching: find.text('STALE')), findsOneWidget);
    expect(find.descendant(of: staleCard, matching: find.text('LIVE')), findsNothing);
    expect(find.descendant(of: staleCard, matching: find.text('Normal')), findsNothing);
    expect(find.descendant(of: staleCard, matching: find.text('82 bpm')), findsOneWidget);

    // NO RECENT SIGNAL — never Normal or LIVE
    final noSignalCard = find.byKey(const ValueKey<String>('patient_card_PT-204'));
    await tester.scrollUntilVisible(noSignalCard, 200);
    expect(noSignalCard, findsOneWidget);
    expect(find.descendant(of: noSignalCard, matching: find.text('NO RECENT SIGNAL')), findsOneWidget);
    expect(find.descendant(of: noSignalCard, matching: find.text('No Signal')), findsOneWidget);
    expect(find.descendant(of: noSignalCard, matching: find.text('Normal')), findsNothing);

    final bottomNav = tester.widget<SentinelBottomNav>(
      find.byType(SentinelBottomNav),
    );
    expect(bottomNav.currentTab, SentinelNavTab.liveWard);
    expect(bottomNav.activeAlertCount, 1);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Empty REST patient list shows explicit empty state with zero counts and no mock patients',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildLiveWardWithMock(
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('live_ward_empty_card')), findsOneWidget);
    expect(find.text('No active patients in the ward'), findsOneWidget);
    expect(find.text('0 Patients'), findsOneWidget);
    expect(find.text('0 Critical'), findsOneWidget);
    expect(find.text('0 Attention'), findsOneWidget);
    expect(find.text('R. Patil'), findsNothing);
  });

  testWidgets('Network error state renders clinical recovery card and retries cleanly',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    var shouldFailNetwork = true;
    final mockClient = MockClient((request) async {
      if (shouldFailNetwork) {
        throw const SocketException('Connection refused');
      }
      if (request.url.path == '/api/patients') {
        return http.Response(
          jsonEncode({
            'ok': true,
            'patients': [],
            'pagination': {'limit': 100, 'offset': 0, 'count': 0},
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    await tester.pumpWidget(buildLiveWardWithMock(mockClient: mockClient));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('live_ward_error_card')), findsOneWidget);
    expect(
      find.text(
        'Unable to reach the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );

    shouldFailNetwork = false;
    await tester.tap(find.byKey(const Key('live_ward_retry_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('live_ward_empty_card')), findsOneWidget);
  });

  testWidgets('401 unauthorized error clears stored token and offers Sign In Again',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');
    await tester.pumpWidget(
      buildLiveWardWithMock(
        tokenStorage: storage,
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': false,
              'error': {'code': 'INVALID_TOKEN', 'message': 'Expired token'},
            }),
            401,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(await storage.getToken(), isNull);
    expect(find.byKey(const Key('live_ward_signin_button')), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);
  });

  testWidgets('Tapping a real REST patient passes their actual identity to Patient Detail',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        final patientObj = {
          'id': 302,
          'patientCode': 'PT-302',
          'fullName': 'S. Verma',
          'ward': 'Ward 4',
          'bedNumber': 'Bed 12',
          'status': 'active',
          'activeAlertCount': 1,
          'latestVital': {
            'id': 91,
            'heartRate': 44,
            'spo2': 95,
            'telemetryStatus': 'valid',
            'clinicalStatus': 'abnormal',
            'recordedAt': fixedNow
                .subtract(const Duration(seconds: 5))
                .toIso8601String(),
          },
        };
        if (request.url.path == '/api/patients') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': [patientObj],
              'pagination': {'limit': 100, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }
        if (request.url.path == '/api/patients/302') {
          return http.Response(
            jsonEncode({'ok': true, 'patient': patientObj}),
            200,
          );
        }
        if (request.url.path == '/api/patients/302/vitals') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': 302,
              'vitals': [
                {
                  'id': 91,
                  'patientId': 302,
                  'patientCode': 'PT-302',
                  'patientName': 'S. Verma',
                  'ward': 'Ward 4',
                  'bedNumber': 'Bed 12',
                  'heartRate': 44,
                  'spo2': 95,
                  'telemetryStatus': 'valid',
                  'clinicalStatus': 'abnormal',
                  'recordedAt': fixedNow
                      .subtract(const Duration(seconds: 5))
                      .toIso8601String(),
                },
              ],
              'pagination': {'limit': 100, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({
            'ok': true,
            'vitals': [],
            'pagination': {'limit': 200, 'offset': 0, 'count': 0},
          }),
          200,
        );
      }),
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
        apiClient: client,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('patient_card_PT-302')));
    await tester.pumpAndSettle();

    expect(find.text('Patient Detail'), findsOneWidget);
    expect(find.text('S. Verma'), findsOneWidget);
    expect(find.text('Bed 12 • PT-302'), findsOneWidget);
    expect(find.text('44 bpm'), findsAtLeastNWidgets(1));
  });

  testWidgets('Compact 320x640 phone viewport renders REST Live Ward and scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      buildLiveWardWithMock(
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patients': [
                  {
                    'id': 1,
                    'patientCode': 'PT-201',
                    'fullName': 'N. Rao',
                    'ward': 'Ward 2',
                    'bedNumber': 'Bed 01',
                    'status': 'active',
                    'activeAlertCount': 0,
                  },
                  {
                    'id': 2,
                    'patientCode': 'PT-202',
                    'fullName': 'V. Kulkarni',
                    'ward': 'Ward 2',
                    'bedNumber': 'Bed 02',
                    'status': 'active',
                    'activeAlertCount': 1,
                  },
                ],
                'pagination': {'limit': 100, 'offset': 0, 'count': 2},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'vitals': [],
              'pagination': {'limit': 200, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('2 Patients'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('patient_card_PT-202')),
      200,
    );
    expect(find.text('V. Kulkarni'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'LiveWardScreen visibly renders bottom navigation bar on 390x844 and navigates Ward/Beds/Alerts/Activity via real taps',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: InMemoryTokenStorage(),
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/patients') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        if (request.url.path == '/api/alerts') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [],
              'pagination': {'limit': 50, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        if (request.url.path == '/api/activity') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'activity': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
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
        apiClient: client,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Ward'), findsOneWidget);
    expect(find.text('Ward'), findsOneWidget);
    expect(find.text('Beds'), findsOneWidget);
    expect(find.text('Alerts'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);

    final bottomNavRect = tester.getRect(find.byType(SentinelBottomNav));
    expect(bottomNavRect.height, greaterThanOrEqualTo(68.0));
    expect(bottomNavRect.top, greaterThanOrEqualTo(0));
    expect(bottomNavRect.bottom, lessThanOrEqualTo(844.0));

    await tester.tap(find.text('Beds'));
    await tester.pumpAndSettle();
    expect(find.text('Patients & Beds'), findsOneWidget);
    expect(
      tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).currentTab,
      SentinelNavTab.patientsBeds,
    );

    await tester.tap(find.text('Alerts'));
    await tester.pumpAndSettle();
    expect(
      find.text('Review and manage patient monitoring alerts.'),
      findsOneWidget,
    );
    expect(
      tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).currentTab,
      SentinelNavTab.alerts,
    );

    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('Nurse Activity'), findsOneWidget);
    expect(
      tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).currentTab,
      SentinelNavTab.nurseActivity,
    );

    await tester.tap(find.text('Ward'));
    await tester.pumpAndSettle();
    expect(find.text('Live Ward'), findsOneWidget);
    expect(tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).currentTab, SentinelNavTab.liveWard);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Live Ward lazily builds large patient lists without extra REST calls while scrolling',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));
    var patientsRequests = 0;
    var vitalsRequests = 0;

    final manyPatients = List<Map<String, dynamic>>.generate(60, (index) {
      final number = index + 1;
      final isCritical = number % 10 == 0;
      return {
        'id': number,
        'patientCode': 'PT-${500 + number}',
        'fullName': 'Patient $number',
        'ward': 'Ward 2',
        'bedNumber': 'Bed ${number.toString().padLeft(2, '0')}',
        'status': 'active',
        'activeAlertCount': isCritical ? 1 : 0,
        'latestVital': {
          'id': 1000 + number,
          'heartRate': isCritical ? 124 : 76,
          'spo2': isCritical ? 88 : 98,
          'telemetryStatus': 'valid',
          'clinicalStatus': isCritical ? 'abnormal' : 'normal',
          'recordedAt':
              fixedNow.subtract(const Duration(seconds: 5)).toIso8601String(),
        },
      };
    });

    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: InMemoryTokenStorage(),
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/patients') {
          patientsRequests++;
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': manyPatients,
              'pagination': {'limit': 100, 'offset': 0, 'count': 60},
            }),
            200,
          );
        }
        if (request.url.path == '/api/vitals') {
          vitalsRequests++;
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

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: LiveWardScreen(
          patientsApiService: PatientsApiService(client),
          vitalsApiService: VitalsApiService(client),
          nowProvider: () => fixedNow,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(patientsRequests, 1);
    expect(vitalsRequests, 1);
    expect(find.text('60 Patients'), findsOneWidget);
    expect(find.text('60 shown'), findsOneWidget);

    // First card is built and visible; far offscreen tail card is NOT built eagerly.
    expect(find.byKey(const ValueKey<String>('patient_card_PT-501')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('patient_card_PT-560')), findsNothing);

    // Scrolling to the bottom builds the tail card on demand with zero extra API calls.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('patient_card_PT-560')),
      500,
    );
    expect(find.byKey(const ValueKey<String>('patient_card_PT-560')), findsOneWidget);
    expect(patientsRequests, 1);
    expect(vitalsRequests, 1);
    expect(tester.takeException(), isNull);
  });
}

abstract final class AppRouterFallback {
  static Route<dynamic> routeFor(RouteSettings settings) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => Scaffold(
        body: Text('Fallback ${settings.name}'),
      ),
    );
  }
}
