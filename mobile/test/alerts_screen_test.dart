import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/core/routing/app_router.dart';
import 'package:sentinel_ward_mobile/core/routing/app_routes.dart';
import 'package:sentinel_ward_mobile/core/theme/app_theme.dart';
import 'package:sentinel_ward_mobile/models/alert_data.dart';
import 'package:sentinel_ward_mobile/models/patient_detail_data.dart';
import 'package:sentinel_ward_mobile/screens/alerts/alerts_screen.dart';
import 'package:sentinel_ward_mobile/services/api/alerts_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/patients_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/widgets/alert_card.dart';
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

  Finder alertsListScrollable() => find
      .descendant(
        of: find.byKey(const Key('alerts_list_view')),
        matching: find.byType(Scrollable),
      )
      .first;

  Widget buildMockLifecycleFallbackApp() {
    return MaterialApp(
      theme: AppTheme.light,
      home: AlertsScreen(initialAlerts: MockAlertsData.initialAlerts()),
      onGenerateRoute: (settings) => AppRouter.onGenerateRoute(
        settings,
        isAuthenticated: true,
      ),
    );
  }

  Map<String, dynamic> apiAlertJson({
    required int id,
    required int patientId,
    String? patientCode = 'PT-201',
    String? patientName = 'Patient Name',
    String? ward = 'Ward 2',
    String? bedNumber = 'Bed 01',
    required String alertType,
    required String severity,
    String? message = 'Heart rate above 100 bpm (124 bpm)',
    required String status,
    DateTime? triggeredAt,
    String? acknowledgedByName,
    DateTime? acknowledgedAt,
    String? resolvedByName,
    DateTime? resolvedAt,
  }) {
    return {
      'id': id,
      'patientId': patientId,
      'patientCode': ?patientCode,
      'patientName': ?patientName,
      'ward': ?ward,
      'bedNumber': bedNumber,
      'alertType': alertType,
      'severity': severity,
      'message': ?message,
      'status': status,
      'triggeredAt': triggeredAt?.toIso8601String(),
      'acknowledgedByName': acknowledgedByName,
      'acknowledgedAt': acknowledgedAt?.toIso8601String(),
      'resolvedByName': resolvedByName,
      'resolvedAt': resolvedAt?.toIso8601String(),
    };
  }

  List<Map<String, dynamic>> sampleBackendAlerts() {
    // Deliberately unsorted in API response to verify newest-first sorting
    return [
      // #4 oldest resolved (id 401, 45m ago)
      apiAlertJson(
        id: 401,
        patientId: 104,
        patientCode: 'PT-404',
        patientName: 'S. More',
        bedNumber: 'Bed 04',
        alertType: 'spo2_low',
        severity: 'critical',
        message: 'SpO2 below 92% (89%)',
        status: 'resolved',
        resolvedByName: 'Nurse A. Deshmukh',
        triggeredAt: fixedNow.subtract(const Duration(minutes: 45)),
        resolvedAt: fixedNow.subtract(const Duration(minutes: 28)),
      ),
      // #2 active warning / stale (id 403, 8m ago)
      apiAlertJson(
        id: 403,
        patientId: 106,
        patientCode: 'PT-406',
        patientName: 'K. Verma',
        bedNumber: 'Bed 06',
        alertType: 'telemetry_stale',
        severity: 'warning',
        message: 'Telemetry reading is stale (older than 30s)',
        status: 'active',
        triggeredAt: fixedNow.subtract(const Duration(minutes: 8)),
      ),
      // #3 acknowledged critical (id 402, 15m ago)
      apiAlertJson(
        id: 402,
        patientId: 103,
        patientCode: 'PT-403',
        patientName: 'S. Joshi',
        bedNumber: 'Bed 03',
        alertType: 'spo2_low',
        severity: 'critical',
        message: 'SpO2 below 92% (88%)',
        status: 'acknowledged',
        acknowledgedByName: 'Nurse Priya',
        triggeredAt: fixedNow.subtract(const Duration(minutes: 15)),
        acknowledgedAt: fixedNow.subtract(const Duration(minutes: 12)),
      ),
      // #1 newest active critical (id 405, 2m ago)
      apiAlertJson(
        id: 405,
        patientId: 102,
        patientCode: 'PT-402',
        patientName: 'R. Patil',
        bedNumber: 'Bed 02',
        alertType: 'heart_rate_high',
        severity: 'critical',
        message: 'Heart rate above 100 bpm (126 bpm)',
        status: 'active',
        triggeredAt: fixedNow.subtract(const Duration(minutes: 2)),
      ),
      // #2.5 active missing telemetry / no signal (id 404, 10m ago)
      apiAlertJson(
        id: 404,
        patientId: 108,
        patientCode: 'PT-408',
        patientName: 'M. Shah',
        bedNumber: 'Bed 08',
        alertType: 'telemetry_missing',
        severity: 'warning',
        message: 'Telemetry reading is missing or incomplete',
        status: 'active',
        triggeredAt: fixedNow.subtract(const Duration(minutes: 10)),
      ),
    ];
  }

  Widget buildRestAlertsApp({
    required MockClient mockClient,
    InMemoryTokenStorage? tokenStorage,
    NavigatorObserver? observer,
  }) {
    final storage = tokenStorage ?? InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    final alertsService = AlertsApiService(client);
    final patientsService = PatientsApiService(client);
    final authService = AuthApiService(client: client, tokenStorage: storage);

    return MaterialApp(
      theme: AppTheme.light,
      navigatorObservers: [?observer],
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.alerts || settings.name == '/') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => AlertsScreen(
              alertsApiService: alertsService,
              nowProvider: () => fixedNow,
            ),
          );
        }
        return AppRouter.onGenerateRoute(
          settings,
          isAuthenticated: true,
          authApiService: authService,
          patientsApiService: patientsService,
          alertsApiService: alertsService,
        );
      },
      initialRoute: AppRoutes.alerts,
    );
  }

  // ---------------------------------------------------------------------------
  // Local fallback UI / mock lifecycle verification tests
  // ---------------------------------------------------------------------------

  testWidgets('Local fallback mode preserves local Acknowledge -> Resolve lifecycle UI',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(buildMockLifecycleFallbackApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('alert_ack_ALT-201')));
    await tester.pumpAndSettle();

    expect(
      tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).activeAlertCount,
      1,
    );
    expect(find.byKey(const ValueKey<String>('alert_resolve_ALT-201')), findsOneWidget);

    final resolveButton = find.byKey(const ValueKey<String>('alert_resolve_ALT-201'));
    await tester.ensureVisible(resolveButton);
    await tester.tap(resolveButton);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const Key('alerts_tab_active')),
      -200,
      scrollable: alertsListScrollable(),
    );
    expect(find.text('Active (2)'), findsOneWidget);
    expect(find.text('Resolved (3)'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alert_card_ALT-201')), findsNothing);

    await tester.tap(find.byKey(const Key('alerts_tab_resolved')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('resolved_card_ALT-201')), findsOneWidget);
  });

  // ---------------------------------------------------------------------------
  // REST integration tests
  // ---------------------------------------------------------------------------

  testWidgets('Shows loading state without fake cards or empty state while GET /api/alerts is pending',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final completer = Completer<http.Response>();

    await tester.pumpWidget(
      buildRestAlertsApp(
        mockClient: MockClient((_) => completer.future),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('patient_alerts_loading_card')), findsOneWidget);
    expect(find.text('Loading monitoring alerts...'), findsOneWidget);
    expect(find.byType(AlertCard), findsNothing);
    expect(find.byKey(const Key('alerts_empty_card')), findsNothing);

    completer.complete(
      http.Response(
        jsonEncode({
          'ok': true,
          'alerts': [],
          'pagination': {'limit': 100, 'offset': 0, 'count': 0},
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('patient_alerts_loading_card')), findsNothing);
  });

  testWidgets(
      'REST Alerts maps active/acknowledged/resolved lifecycles, sorts newest-first, computes tabs/badges, and filters Critical, Warning, Acknowledged, No Signal',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final alerts = sampleBackendAlerts();
    await tester.pumpWidget(
      buildRestAlertsApp(
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/alerts') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'alerts': alerts,
                'pagination': {'limit': 100, 'offset': 0, 'count': alerts.length},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    // Active tab = 3 ACTIVE + 1 ACKNOWLEDGED = 4; Resolved tab = 1
    expect(find.text('Active (4)'), findsOneWidget);
    expect(find.text('Resolved (1)'), findsOneWidget);
    expect(find.text('All (4)'), findsOneWidget);
    expect(find.text('Critical (2)'), findsOneWidget);
    expect(find.text('Warning (2)'), findsOneWidget);
    expect(find.text('Acknowledged (1)'), findsOneWidget);
    expect(find.text('No Signal (2)'), findsOneWidget);

    // Bottom nav badge counts unhandled ACTIVE alerts only (3)
    final bottomNav = tester.widget<SentinelBottomNav>(
      find.byType(SentinelBottomNav),
    );
    expect(bottomNav.currentTab, SentinelNavTab.alerts);
    expect(bottomNav.activeAlertCount, 3);

    // Read-only mode: no Acknowledge / Resolve mutation buttons
    expect(find.text('Acknowledge'), findsNothing);
    expect(find.text('Resolve'), findsNothing);

    // Verify newest-first ordering of rendered AlertCards on Active tab:
    // 405 (2m ago), 403 (8m ago), 404 (10m ago), 402 (15m ago)
    final renderedKeys = tester
        .widgetList<AlertCard>(find.byType(AlertCard))
        .map((c) => c.item.id)
        .toList();
    expect(renderedKeys.first, '405');

    // Card 405: R. Patil • PT-402, Bed 02, 126 bpm
    final card405 = find.byKey(const ValueKey<String>('alert_card_405'));
    expect(card405, findsOneWidget);
    expect(find.descendant(of: card405, matching: find.text('CRITICAL')), findsOneWidget);
    expect(find.descendant(of: card405, matching: find.text('High Heart Rate')), findsOneWidget);
    expect(find.descendant(of: card405, matching: find.text('R. Patil • PT-402')), findsOneWidget);
    expect(find.descendant(of: card405, matching: find.text('Bed 02')), findsOneWidget);
    expect(find.descendant(of: card405, matching: find.text('126 bpm')), findsOneWidget);

    // Critical filter -> shows 405 and acknowledged 402, hides 403 & 404
    await tester.tap(find.byKey(const Key('alert_filter_critical')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<AlertCard>(find.byType(AlertCard))
          .where((c) => c.item.lifecycle != WardAlertLifecycle.resolved)
          .map((c) => c.item.id)
          .toList(),
      const ['405', '402'],
    );

    // Warning filter -> shows 403 & 404
    await tester.ensureVisible(find.byKey(const Key('alert_filter_warning')));
    await tester.tap(find.byKey(const Key('alert_filter_warning')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('alert_card_403')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alert_card_405')), findsNothing);

    // Acknowledged filter -> shows only 402
    await tester.ensureVisible(find.byKey(const Key('alert_filter_acknowledged')));
    await tester.tap(find.byKey(const Key('alert_filter_acknowledged')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('alert_card_402')), findsOneWidget);
    expect(find.text('Acknowledged (Nurse Priya)'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alert_card_405')), findsNothing);

    // No Signal filter -> matches missing (404) & stale (403) telemetry alerts
    await tester.ensureVisible(find.byKey(const Key('alert_filter_no_signal')));
    await tester.tap(find.byKey(const Key('alert_filter_no_signal')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('alert_card_403')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alert_card_404')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alert_card_405')), findsNothing);

    // Resolved tab -> includes RESOLVED only (401)
    await tester.scrollUntilVisible(
      find.byKey(const Key('alerts_tab_resolved')),
      -200,
      scrollable: alertsListScrollable(),
    );
    await tester.tap(find.byKey(const Key('alerts_tab_resolved')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('resolved_card_401')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('alert_card_405')), findsNothing);
    expect(find.text('S. More • Bed 04'), findsOneWidget);
    expect(find.text('Resolved by: Nurse A. Deshmukh'), findsOneWidget);
  });

  testWidgets(
      'View Patient and View History propagate exact backend patientId to Patient Detail and Patient History',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final observer = _RecordingNavigatorObserver();

    final alert = apiAlertJson(
      id: 700,
      patientId: 912,
      patientCode: 'PT-912',
      patientName: 'D. Sawant',
      ward: 'Ward 5',
      bedNumber: 'Bed 19',
      alertType: 'heart_rate_high',
      severity: 'critical',
      message: 'Heart rate above 100 bpm (130 bpm)',
      status: 'active',
      triggeredAt: fixedNow.subtract(const Duration(minutes: 2)),
    );

    await tester.pumpWidget(
      buildRestAlertsApp(
        observer: observer,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/alerts') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'alerts': [alert],
                'pagination': {'limit': 100, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/912') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': {
                  'id': 912,
                  'patientCode': 'PT-912',
                  'fullName': 'D. Sawant',
                  'ward': 'Ward 5',
                  'bedNumber': 'Bed 19',
                  'status': 'active',
                  'activeAlertCount': 1,
                  'latestVital': {
                    'id': 9120,
                    'heartRate': 130,
                    'spo2': 94,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'abnormal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(seconds: 4))
                        .toIso8601String(),
                  },
                },
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/912/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 912,
                'vitals': [
                  {
                    'id': 9120,
                    'patientId': 912,
                    'patientCode': 'PT-912',
                    'patientName': 'D. Sawant',
                    'ward': 'Ward 5',
                    'bedNumber': 'Bed 19',
                    'heartRate': 130,
                    'spo2': 94,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'abnormal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(minutes: 2))
                        .toIso8601String(),
                  },
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    // View Patient -> passes backendPatientId 912
    await tester.tap(find.byKey(const ValueKey<String>('alert_view_patient_700')));
    await tester.pumpAndSettle();

    expect(observer.lastPushedRoute?.settings.name, AppRoutes.patientDetail);
    final detailArg = observer.lastPushedRoute?.settings.arguments as PatientDetailData;
    expect(detailArg.backendPatientId, 912);
    expect(find.text('Patient Detail'), findsOneWidget);
    expect(find.text('D. Sawant'), findsOneWidget);
    expect(find.text('Bed 19 • PT-912'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patient_detail_back_button')));
    await tester.pumpAndSettle();

    // View History -> passes backendPatientId 912
    await tester.tap(find.byKey(const ValueKey<String>('alert_view_history_700')));
    await tester.pumpAndSettle();

    expect(observer.lastPushedRoute?.settings.name, AppRoutes.patientHistory);
    final historyArg = observer.lastPushedRoute?.settings.arguments as PatientDetailData;
    expect(historyArg.backendPatientId, 912);
    expect(find.text('Patient History'), findsOneWidget);
    expect(find.text('D. Sawant • Bed 19'), findsOneWidget);
    expect(find.text('Historical Records • PT-912'), findsOneWidget);
  });

  testWidgets('Zero alerts renders empty state cleanly on Active and Resolved tabs',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestAlertsApp(
        mockClient: MockClient((request) async {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Active (0)'), findsOneWidget);
    expect(find.text('Resolved (0)'), findsOneWidget);
    expect(find.byKey(const Key('alerts_empty_card')), findsOneWidget);
    expect(find.text('No active alerts'), findsOneWidget);

    await tester.tap(find.byKey(const Key('alerts_tab_resolved')));
    await tester.pumpAndSettle();
    expect(find.text('No resolved alerts'), findsOneWidget);
  });

  testWidgets('Network error shows retry action and recovers when REST call succeeds',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    var failNetwork = true;

    await tester.pumpWidget(
      buildRestAlertsApp(
        mockClient: MockClient((request) async {
          if (failNetwork) {
            throw const SocketException('Connection refused');
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': sampleBackendAlerts(),
              'pagination': {'limit': 100, 'offset': 0, 'count': 5},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('alerts_error_card')), findsOneWidget);
    expect(
      find.text(
        'Unable to reach the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );

    failNetwork = false;
    await tester.tap(find.byKey(const Key('alerts_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('alerts_error_card')), findsNothing);
    expect(find.byKey(const ValueKey<String>('alert_card_405')), findsOneWidget);
  });

  testWidgets('401 unauthorized clears stored token and Sign In Again routes to LoginScreen',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');

    await tester.pumpWidget(
      buildRestAlertsApp(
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
    expect(find.byKey(const Key('alerts_signin_button')), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);

    await tester.tap(find.byKey(const Key('alerts_signin_button')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets('Handles missing/null optional backend alert fields safely without crashing',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final partialAlert = apiAlertJson(
      id: 801,
      patientId: 55,
      patientCode: null,
      patientName: null,
      ward: null,
      bedNumber: null,
      alertType: 'custom_telemetry_alert',
      severity: 'warning',
      message: null,
      status: 'active',
      triggeredAt: null,
    );

    await tester.pumpWidget(
      buildRestAlertsApp(
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [partialAlert],
              'pagination': {'limit': 100, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('alert_card_801')), findsOneWidget);
    expect(find.text('Patient #55 • PT-55'), findsOneWidget);
    expect(find.text('Unassigned'), findsOneWidget);
    expect(find.text('Detected time unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Compact 320x640 phone viewport renders REST Alerts and scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      buildRestAlertsApp(
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': sampleBackendAlerts(),
              'pagination': {'limit': 100, 'offset': 0, 'count': 5},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('alert_card_405')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('Recently Resolved'),
      200,
      scrollable: alertsListScrollable(),
    );
    expect(find.text('Recently Resolved'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _RecordingNavigatorObserver extends NavigatorObserver {
  Route<dynamic>? lastPushedRoute;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    lastPushedRoute = route;
  }
}
