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
import 'package:sentinel_ward_mobile/main.dart';
import 'package:sentinel_ward_mobile/models/api/api_models.dart';
import 'package:sentinel_ward_mobile/models/bed_patient.dart';
import 'package:sentinel_ward_mobile/screens/patients_beds/patients_beds_screen.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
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

  Finder bedListScrollable() => find.descendant(
        of: find.byKey(const Key('patients_bed_list')),
        matching: find.byType(Scrollable),
      );

  Map<String, dynamic> patientJson({
    required int id,
    required String code,
    required String fullName,
    String ward = 'Ward 2',
    String? bedNumber,
    int activeAlertCount = 0,
    Map<String, dynamic>? latestVital,
  }) {
    return {
      'id': id,
      'patientCode': code,
      'fullName': fullName,
      'ward': ward,
      'bedNumber': bedNumber,
      'status': 'active',
      'activeAlertCount': activeAlertCount,
      'latestVital': latestVital,
    };
  }

  List<Map<String, dynamic>> sampleRestPatients() {
    return [
      // Bed 01: Normal + LIVE (8s ago)
      patientJson(
        id: 11,
        code: 'PT-201',
        fullName: 'A. Sharma',
        bedNumber: 'Bed 01',
        latestVital: {
          'id': 501,
          'heartRate': 78,
          'spo2': 97,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'normal',
          'recordedAt': fixedNow
              .subtract(const Duration(seconds: 8))
              .toIso8601String(),
        },
      ),
      // Bed 02: Critical + LIVE (3s ago)
      patientJson(
        id: 42,
        code: 'PT-302',
        fullName: 'R. Patil',
        bedNumber: 'Bed 02',
        activeAlertCount: 1,
        latestVital: {
          'id': 502,
          'heartRate': 124,
          'spo2': 88,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'abnormal',
          'recordedAt': fixedNow
              .subtract(const Duration(seconds: 3))
              .toIso8601String(),
        },
      ),
      // Bed 04: Missing telemetry -> No Recent Signal (never Normal or LIVE)
      patientJson(
        id: 44,
        code: 'PT-204',
        fullName: 'M. Shah',
        bedNumber: 'Bed 04',
        latestVital: {
          'id': 503,
          'heartRate': null,
          'spo2': null,
          'telemetryStatus': 'missing',
          'clinicalStatus': 'unknown',
          'recordedAt': fixedNow
              .subtract(const Duration(minutes: 4))
              .toIso8601String(),
        },
      ),
      // Bed 06: Stale telemetry with within-threshold vitals -> Attention + STALE
      patientJson(
        id: 46,
        code: 'PT-206',
        fullName: 'K. Verma',
        bedNumber: 'Bed 06',
        latestVital: {
          'id': 504,
          'heartRate': 84,
          'spo2': 95,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'normal',
          'recordedAt': fixedNow
              .subtract(const Duration(minutes: 16))
              .toIso8601String(),
        },
      ),
      // Bed 07: Bradycardia Critical + LIVE
      patientJson(
        id: 47,
        code: 'PT-207',
        fullName: 'P. Nair',
        bedNumber: 'Bed 07',
        activeAlertCount: 1,
        latestVital: {
          'id': 505,
          'heartRate': 43,
          'spo2': 89,
          'telemetryStatus': 'valid',
          'clinicalStatus': 'abnormal',
          'recordedAt': fixedNow
              .subtract(const Duration(seconds: 6))
              .toIso8601String(),
        },
      ),
    ];
  }

  MockClient buildSampleRestMockClient({
    List<Map<String, dynamic>>? patients,
    List<Map<String, dynamic>> vitals = const [],
  }) {
    final rows = patients ?? sampleRestPatients();
    return MockClient((request) async {
      if (request.url.path == '/api/patients') {
        return http.Response(
          jsonEncode({
            'ok': true,
            'patients': rows,
            'pagination': {'limit': 100, 'offset': 0, 'count': rows.length},
          }),
          200,
        );
      }
      if (request.url.path.startsWith('/api/patients/')) {
        final segments = request.url.pathSegments;
        if (segments.length == 3) {
          final id = int.tryParse(segments[2]);
          final match = rows.where((r) => r['id'] == id).toList();
          if (match.isNotEmpty) {
            return http.Response(
              jsonEncode({'ok': true, 'patient': match.first}),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'ok': false,
              'error': {'code': 'PATIENT_NOT_FOUND', 'message': 'Not found'},
            }),
            404,
          );
        }
        if (segments.length == 4 && segments[3] == 'vitals') {
          final id = int.tryParse(segments[2]);
          final filteredVitals =
              vitals.where((v) => v['patientId'] == id).toList();
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': id,
              'vitals': filteredVitals,
              'pagination': {
                'limit': 100,
                'offset': 0,
                'count': filteredVitals.length,
              },
            }),
            200,
          );
        }
      }
      if (request.url.path == '/api/vitals') {
        return http.Response(
          jsonEncode({'ok': true, 'vitals': vitals, 'count': vitals.length}),
          200,
        );
      }
      return http.Response('{}', 404);
    });
  }

  Widget buildPatientsBedsWithMock({
    required MockClient mockClient,
    InMemoryTokenStorage? tokenStorage,
    List<String> knownBedNumbers = const <String>[],
    NavigatorObserver? observer,
  }) {
    final storage = tokenStorage ?? InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    final patientsService = PatientsApiService(client);
    final vitalsService = VitalsApiService(client);
    final authService = AuthApiService(client: client, tokenStorage: storage);

    return MaterialApp(
      theme: AppTheme.light,
      navigatorObservers: [?observer],
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.patientsBeds || settings.name == '/') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => PatientsBedsScreen(
              patientsApiService: patientsService,
              vitalsApiService: vitalsService,
              knownBedNumbers: knownBedNumbers,
              nowProvider: () => fixedNow,
            ),
          );
        }
        return AppRouter.onGenerateRoute(
          settings,
          isAuthenticated: true,
          authApiService: authService,
          patientsApiService: patientsService,
          vitalsApiService: vitalsService,
        );
      },
      initialRoute: AppRoutes.patientsBeds,
    );
  }

  testWidgets('Shows loading state without fake patients while REST request is pending',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final completer = Completer<http.Response>();

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: MockClient((_) => completer.future),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('patients_beds_loading_card')), findsOneWidget);
    expect(find.text('Loading patients & beds...'), findsOneWidget);
    expect(find.text('A. Sharma'), findsNothing);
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
    expect(find.byKey(const Key('patients_beds_loading_card')), findsNothing);
  });

  testWidgets(
      'Renders REST-mapped occupied beds (Normal, Critical, Attention/Stale, No Recent Signal), available beds, and dynamic alert badge',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final newerVitals = [
      {
        'id': 901,
        'patientId': 11,
        'patientCode': 'PT-201',
        'patientName': 'A. Sharma',
        'ward': 'Ward 2',
        'bedNumber': 'Bed 01',
        'heartRate': 76,
        'spo2': 98,
        'telemetryStatus': 'valid',
        'clinicalStatus': 'normal',
        'recordedAt': fixedNow
            .subtract(const Duration(seconds: 2))
            .toIso8601String(),
      },
    ];

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: buildSampleRestMockClient(vitals: newerVitals),
        knownBedNumbers: const ['Bed 01', 'Bed 05'],
      ),
    );
    await tester.pumpAndSettle();

    // Dynamic critical count = 2 (Bed 02 HR 124/SpO2 88 + Bed 07 HR 43/SpO2 89)
    final bottomNav = tester.widget<SentinelBottomNav>(
      find.byType(SentinelBottomNav),
    );
    expect(bottomNav.currentTab, SentinelNavTab.patientsBeds);
    expect(bottomNav.activeAlertCount, 2);

    // Bed 01: Occupied + Normal + LIVE (uses fresher /api/vitals reading HR 76 / 98%)
    final bed01 = find.byKey(const ValueKey<String>('bed_card_Bed 01'));
    expect(bed01, findsOneWidget);
    expect(find.descendant(of: bed01, matching: find.text('A. Sharma')), findsOneWidget);
    expect(find.descendant(of: bed01, matching: find.text('• PT-201')), findsOneWidget);
    expect(find.descendant(of: bed01, matching: find.text('76 bpm')), findsOneWidget);
    expect(find.descendant(of: bed01, matching: find.text('98%')), findsOneWidget);
    expect(find.descendant(of: bed01, matching: find.text('Normal')), findsOneWidget);
    expect(find.descendant(of: bed01, matching: find.text('LIVE')), findsOneWidget);

    // Bed 02: Occupied + Critical + LIVE
    final bed02 = find.byKey(const ValueKey<String>('bed_card_Bed 02'));
    expect(bed02, findsOneWidget);
    expect(find.descendant(of: bed02, matching: find.text('R. Patil')), findsOneWidget);
    expect(find.descendant(of: bed02, matching: find.text('124 bpm')), findsOneWidget);
    expect(find.descendant(of: bed02, matching: find.text('88%')), findsOneWidget);
    expect(find.descendant(of: bed02, matching: find.text('Critical')), findsOneWidget);
    expect(find.descendant(of: bed02, matching: find.text('LIVE')), findsOneWidget);

    // Bed 04: No Recent Signal (never Normal or LIVE)
    final bed04 = find.byKey(const ValueKey<String>('bed_card_Bed 04'));
    await tester.scrollUntilVisible(bed04, 240, scrollable: bedListScrollable());
    expect(bed04, findsOneWidget);
    expect(find.descendant(of: bed04, matching: find.text('M. Shah')), findsOneWidget);
    expect(find.descendant(of: bed04, matching: find.text('No Recent Signal')), findsOneWidget);
    expect(find.descendant(of: bed04, matching: find.text('Normal')), findsNothing);
    expect(find.descendant(of: bed04, matching: find.text('LIVE')), findsNothing);

    // Bed 06: Stale > 30s -> Attention + STALE (never LIVE or Normal)
    final bed06 = find.byKey(const ValueKey<String>('bed_card_Bed 06'));
    await tester.scrollUntilVisible(bed06, 240, scrollable: bedListScrollable());
    expect(bed06, findsOneWidget);
    expect(find.descendant(of: bed06, matching: find.text('K. Verma')), findsOneWidget);
    expect(find.descendant(of: bed06, matching: find.text('Attention')), findsOneWidget);
    expect(find.descendant(of: bed06, matching: find.text('STALE')), findsOneWidget);
    expect(find.descendant(of: bed06, matching: find.text('LIVE')), findsNothing);
    expect(find.descendant(of: bed06, matching: find.text('Normal')), findsNothing);

    // Bed 05: Available bed (no fake patient invented)
    final bed05 = find.byKey(const ValueKey<String>('bed_card_Bed 05'));
    await tester.scrollUntilVisible(bed05, 240, scrollable: bedListScrollable());
    expect(bed05, findsOneWidget);
    expect(find.descendant(of: bed05, matching: find.text('Available')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Stale telemetry with abnormal vitals stays Critical + STALE, never Normal or LIVE',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final staleCritical = [
      patientJson(
        id: 88,
        code: 'PT-288',
        fullName: 'D. Rao',
        bedNumber: 'Bed 09',
        latestVital: {
          'id': 808,
          'heartRate': 118,
          'spo2': 89,
          'telemetryStatus': 'stale',
          'clinicalStatus': 'abnormal',
          'recordedAt': fixedNow
              .subtract(const Duration(minutes: 9))
              .toIso8601String(),
        },
      ),
    ];

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: buildSampleRestMockClient(patients: staleCritical),
      ),
    );
    await tester.pumpAndSettle();

    final bed09 = find.byKey(const ValueKey<String>('bed_card_Bed 09'));
    expect(bed09, findsOneWidget);
    expect(find.descendant(of: bed09, matching: find.text('Critical')), findsOneWidget);
    expect(find.descendant(of: bed09, matching: find.text('STALE')), findsOneWidget);
    expect(find.descendant(of: bed09, matching: find.text('LIVE')), findsNothing);
    expect(find.descendant(of: bed09, matching: find.text('Normal')), findsNothing);
  });

  testWidgets('All 6 filters (All, Occupied, Available, Critical, Attention, No Signal) and search work on REST data',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: buildSampleRestMockClient(),
        knownBedNumbers: const ['Bed 05'],
      ),
    );
    await tester.pumpAndSettle();

    // Occupied filter excludes Available Bed 05
    await tester.tap(find.byKey(const ValueKey<String>('bed_filter_occupied')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 01')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 05')), findsNothing);

    // Available filter shows only Bed 05
    await tester.tap(find.byKey(const ValueKey<String>('bed_filter_available')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 05')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 01')), findsNothing);

    // Critical filter shows only Bed 02 and Bed 07
    final criticalFilter = find.byKey(const ValueKey<String>('bed_filter_critical'));
    await tester.ensureVisible(criticalFilter);
    await tester.tap(criticalFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 02')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 07')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 01')), findsNothing);

    // Attention filter shows only stale non-critical Bed 06
    final attentionFilter = find.byKey(const ValueKey<String>('bed_filter_attention'));
    await tester.ensureVisible(attentionFilter);
    await tester.tap(attentionFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 06')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 02')), findsNothing);

    // No Signal filter shows only Bed 04
    final noSignalFilter = find.byKey(const ValueKey<String>('bed_filter_noSignal'));
    await tester.ensureVisible(noSignalFilter);
    await tester.tap(noSignalFilter);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 04')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 06')), findsNothing);

    // All filter + Search by patient code / name
    final allFilter = find.byKey(const ValueKey<String>('bed_filter_all'));
    await tester.ensureVisible(allFilter);
    await tester.tap(allFilter);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('patients_search_field')),
      'PT-302',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 02')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 01')), findsNothing);

    // Clear search then search by patient name
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('patients_search_field')),
      'Verma',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 06')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 02')), findsNothing);
  });

  testWidgets('Empty backend response renders proper empty state without fake beds or patients',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: buildSampleRestMockClient(patients: const []),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patients_beds_empty_card')), findsOneWidget);
    expect(find.text('No active patients or beds found'), findsOneWidget);
    expect(find.text('A. Sharma'), findsNothing);
    expect(find.text('Bed 05'), findsNothing);
    expect(
      tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).activeAlertCount,
      0,
    );
  });

  testWidgets('Network error shows retry action and recovers on retry',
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
            'patients': sampleRestPatients(),
            'pagination': {'limit': 100, 'offset': 0, 'count': 5},
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'ok': true, 'vitals': []}), 200);
    });

    await tester.pumpWidget(buildPatientsBedsWithMock(mockClient: mockClient));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patients_beds_error_card')), findsOneWidget);
    expect(
      find.text(
        'Unable to reach the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('patients_beds_retry_button')), findsOneWidget);

    shouldFailNetwork = false;
    await tester.tap(find.byKey(const Key('patients_beds_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patients_beds_error_card')), findsNothing);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 01')), findsOneWidget);
  });

  testWidgets('401 unauthorized clears token and Sign In Again navigates to LoginScreen',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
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
    expect(find.byKey(const Key('patients_beds_signin_button')), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patients_beds_signin_button')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets(
      'Tapping an occupied bed navigates to AppRoutes.patientDetail with real backend patient ID; available bed does not navigate',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final observer = _RecordingNavigatorObserver();

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: buildSampleRestMockClient(),
        knownBedNumbers: const ['Bed 05'],
        observer: observer,
      ),
    );
    await tester.pumpAndSettle();

    // Scroll to Available Bed 05 and tap -> stays on Patients & Beds
    final bed05 = find.byKey(const ValueKey<String>('bed_card_Bed 05'));
    await tester.scrollUntilVisible(bed05, 240, scrollable: bedListScrollable());
    await tester.tap(bed05);
    await tester.pumpAndSettle();
    expect(find.text('Patients & Beds'), findsOneWidget);
    expect(find.text('Patient Detail'), findsNothing);

    // Scroll back up to occupied Bed 02 (backend ID = 42, code = PT-302, name = R. Patil)
    final bed02 = find.byKey(const ValueKey<String>('bed_card_Bed 02'));
    await tester.scrollUntilVisible(bed02, -240, scrollable: bedListScrollable());
    await tester.ensureVisible(bed02);
    await tester.pumpAndSettle();
    await tester.tap(bed02);
    await tester.pumpAndSettle();

    expect(observer.lastPushedRoute?.settings.name, AppRoutes.patientDetail);
    final args = observer.lastPushedRoute?.settings.arguments;
    expect(args, isA<BedPatientItem>());
    final passedItem = args! as BedPatientItem;
    expect(passedItem.backendPatientId, 42);
    expect(passedItem.patientId, 'PT-302');
    expect(passedItem.patientName, 'R. Patil');

    expect(find.text('Patient Detail'), findsOneWidget);
    expect(find.text('R. Patil'), findsOneWidget);
    expect(find.text('Bed 02 • PT-302'), findsOneWidget);
  });

  testWidgets('SentinelWardApp wires Patients & Beds route through shared ApiClient',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    final apiClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: buildSampleRestMockClient(),
    );

    await tester.pumpWidget(
      SentinelWardApp(
        initialRoute: AppRoutes.patientsBeds,
        initialUser: const ApiUser(
          id: 1,
          username: 'nurse.priya',
          fullName: 'Priya Sharma',
          role: 'nurse',
          isActive: true,
        ),
        apiClient: apiClient,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Patients & Beds'), findsOneWidget);
    expect(find.text('A. Sharma'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Compact 320x640 phone viewport renders REST Patients & Beds and scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      buildPatientsBedsWithMock(
        mockClient: buildSampleRestMockClient(),
        knownBedNumbers: const ['Bed 05'],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Patients & Beds'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('bed_card_Bed 01')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('bed_card_Bed 06')),
      200,
      scrollable: bedListScrollable(),
    );
    expect(find.text('K. Verma'), findsOneWidget);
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
