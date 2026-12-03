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
import 'package:sentinel_ward_mobile/models/patient_detail_data.dart';
import 'package:sentinel_ward_mobile/models/ward_patient.dart';
import 'package:sentinel_ward_mobile/screens/patient_detail/patient_detail_screen.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/patients_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';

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

  Widget wrapScreen(PatientDetailData data) {
    return MaterialApp(
      theme: AppTheme.light,
      home: PatientDetailScreen(data: data),
    );
  }

  Map<String, dynamic> restPatientPayload({
    required int id,
    required String code,
    required String fullName,
    String ward = 'Ward 4',
    String bedNumber = 'Bed 09',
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

  Map<String, dynamic> vitalRow({
    required int id,
    required int patientId,
    int? hr,
    int? spo2,
    String telemetryStatus = 'valid',
    String clinicalStatus = 'normal',
    required DateTime recordedAt,
  }) {
    return {
      'id': id,
      'patientId': patientId,
      'patientCode': 'PT-$patientId',
      'patientName': 'Patient',
      'ward': 'Ward 4',
      'bedNumber': 'Bed 09',
      'heartRate': hr,
      'spo2': spo2,
      'telemetryStatus': telemetryStatus,
      'clinicalStatus': clinicalStatus,
      'recordedAt': recordedAt.toIso8601String(),
    };
  }

  Widget buildRestDetailApp({
    required MockClient mockClient,
    int patientId = 509,
    Object? routeArgs,
    InMemoryTokenStorage? tokenStorage,
    NavigatorObserver? observer,
  }) {
    final storage = tokenStorage ?? InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    final patientsService = PatientsApiService(client);
    final authService = AuthApiService(client: client, tokenStorage: storage);

    return MaterialApp(
      theme: AppTheme.light,
      navigatorObservers: [?observer],
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.patientDetail || settings.name == '/') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => PatientDetailScreen(
              patientId: routeArgs == null ? patientId : null,
              patientsApiService: patientsService,
              nowProvider: () => fixedNow,
            ),
          );
        }
        return AppRouter.onGenerateRoute(
          settings,
          isAuthenticated: true,
          authApiService: authService,
          patientsApiService: patientsService,
        );
      },
      onGenerateInitialRoutes: (initialRoute) => [
        MaterialPageRoute<void>(
          settings: RouteSettings(
            name: AppRoutes.patientDetail,
            arguments: routeArgs,
          ),
          builder: (_) => PatientDetailScreen(
            patientId: routeArgs == null ? patientId : null,
            patientsApiService: patientsService,
            nowProvider: () => fixedNow,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // UI fallback & existing contract tests
  // ---------------------------------------------------------------------------

  testWidgets(
      'Critical Patient Detail fallback renders identity, vitals, alert, trends, readings at 390x844 without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(
      const SentinelWardApp(
        initialRoute: AppRoutes.patientDetail,
        initialUser: ApiUser(
          id: 1,
          username: 'nurse.priya',
          fullName: 'Priya Sharma',
          role: 'nurse',
          isActive: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Patient Detail'), findsOneWidget);
    expect(find.text('R. Patil'), findsOneWidget);
    expect(find.text('Bed 02 • PT-102'), findsOneWidget);
    expect(find.text('CRITICAL'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);

    expect(find.text('Heart Rate'), findsOneWidget);
    expect(find.text('124 bpm'), findsAtLeastNWidgets(1));
    expect(find.text('Normal range: 50 – 100 bpm'), findsOneWidget);
    expect(find.text('SpO₂'), findsOneWidget);
    expect(find.text('88 %'), findsOneWidget);
    expect(find.text('Safe level: ≥92%'), findsOneWidget);

    expect(find.text('Critical vital detected'), findsOneWidget);
    expect(find.text('• Heart rate above normal range'), findsOneWidget);
    expect(find.text('• SpO₂ below safe range'), findsOneWidget);
    expect(find.text('Acknowledge Alert'), findsOneWidget);
    expect(find.text('View History'), findsOneWidget);

    await tester.tap(find.byKey(const Key('acknowledge_alert_button')));
    await tester.pump();
    expect(find.text('Acknowledged'), findsOneWidget);

    expect(find.byKey(const Key('heart_rate_trend_card')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('spo2_trend_card')),
      240,
    );
    expect(find.byKey(const Key('spo2_trend_card')), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Recent Readings'), 240);
    expect(find.text('Recent Readings'), findsOneWidget);
    expect(find.text('10:42 AM'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Normal LIVE fallback preset renders calm status without critical alert banner',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(wrapScreen(MockPatientDetails.normalSharma));
    await tester.pumpAndSettle();

    expect(find.text('A. Sharma'), findsOneWidget);
    expect(find.text('Bed 01 • PT-101'), findsOneWidget);
    expect(find.text('NORMAL'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.text('78 bpm'), findsAtLeastNWidgets(1));
    expect(find.text('97 %'), findsOneWidget);
    expect(find.text('Critical vital detected'), findsNothing);
  });

  testWidgets('Back navigation returns from REST Patient Detail to previous Live Ward screen',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    final patient102 = restPatientPayload(
      id: 102,
      code: 'PT-102',
      fullName: 'R. Patil',
      ward: 'Ward 2',
      bedNumber: 'Bed 02',
      activeAlertCount: 1,
      latestVital: {
        'id': 501,
        'heartRate': 124,
        'spo2': 88,
        'telemetryStatus': 'valid',
        'clinicalStatus': 'abnormal',
        'recordedAt':
            fixedNow.subtract(const Duration(seconds: 3)).toIso8601String(),
      },
    );

    final mockClient = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: InMemoryTokenStorage(),
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/patients') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patients': [patient102],
              'pagination': {'limit': 100, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }
        if (request.url.path == '/api/patients/102') {
          return http.Response(
            jsonEncode({'ok': true, 'patient': patient102}),
            200,
          );
        }
        if (request.url.path == '/api/patients/102/vitals') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': 102,
              'vitals': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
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
        apiClient: mockClient,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('patient_card_PT-102')));
    await tester.pumpAndSettle();
    expect(find.text('Patient Detail'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patient_detail_back_button')));
    await tester.pumpAndSettle();
    expect(find.text('Live Ward'), findsOneWidget);
    expect(find.text('REST Connected'), findsOneWidget);
  });

  // ---------------------------------------------------------------------------
  // Real REST integration tests
  // ---------------------------------------------------------------------------

  testWidgets('Shows loading state and renders zero fake patient data while REST request is pending',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final completer = Completer<http.Response>();

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 509,
        mockClient: MockClient((_) => completer.future),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('patient_detail_loading_card')), findsOneWidget);
    expect(find.text('Loading patient telemetry...'), findsOneWidget);
    // No mock patient leaks while loading
    expect(find.text('R. Patil'), findsNothing);
    expect(find.text('PT-102'), findsNothing);
    expect(find.text('124 bpm'), findsNothing);
    expect(find.text('88 %'), findsNothing);

    completer.complete(
      http.Response(
        jsonEncode({
          'ok': true,
          'patient': restPatientPayload(
            id: 509,
            code: 'PT-509',
            fullName: 'M. Kulkarni',
            ward: 'ICU-East',
            bedNumber: 'Bed 09',
            latestVital: {
              'id': 1,
              'heartRate': 74,
              'spo2': 98,
              'telemetryStatus': 'valid',
              'clinicalStatus': 'normal',
              'recordedAt': fixedNow
                  .subtract(const Duration(seconds: 4))
                  .toIso8601String(),
            },
          ),
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('patient_detail_loading_card')), findsNothing);
  });

  testWidgets(
      'Successful REST load maps patient identity, ward, bed, vitals, chronological history, and newest vital by recordedAt without mock leaks',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    // Deliberately make /api/patients/509 embedded latestVital older (10s ago, HR 80)
    // and return out-of-order /vitals where 2s ago (HR 74, SpO2 98) is newest.
    final olderTime = fixedNow.subtract(const Duration(minutes: 12));
    final middleTime = fixedNow.subtract(const Duration(minutes: 6));
    final oneHourOnlyTime = fixedNow.subtract(const Duration(minutes: 35));
    final newestTime = fixedNow.subtract(const Duration(seconds: 2));

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 509,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/509') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 509,
                  code: 'PT-509',
                  fullName: 'M. Kulkarni',
                  ward: 'ICU-East',
                  bedNumber: 'Bed 09',
                  activeAlertCount: 0,
                  latestVital: {
                    'id': 900,
                    'heartRate': 80,
                    'spo2': 96,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'normal',
                    'recordedAt': middleTime.toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/509/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 509,
                'vitals': [
                  vitalRow(
                    id: 901,
                    patientId: 509,
                    hr: 79,
                    spo2: 97,
                    recordedAt: middleTime,
                  ),
                  vitalRow(
                    id: 903,
                    patientId: 509,
                    hr: 74,
                    spo2: 98,
                    recordedAt: newestTime,
                  ),
                  vitalRow(
                    id: 899,
                    patientId: 509,
                    hr: 82,
                    spo2: 95,
                    recordedAt: oneHourOnlyTime,
                  ),
                  vitalRow(
                    id: 900,
                    patientId: 509,
                    hr: 80,
                    spo2: 96,
                    recordedAt: olderTime,
                  ),
                ],
                'pagination': {'limit': 100, 'offset': 0, 'count': 4},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('M. Kulkarni'), findsOneWidget);
    expect(find.text('ICU-East'), findsOneWidget);
    expect(find.text('Bed 09 • PT-509'), findsOneWidget);
    expect(find.text('NORMAL'), findsOneWidget);
    expect(find.text('LIVE'), findsOneWidget);
    // Selects newest reading by recordedAt (74 bpm / 98 %)
    expect(find.text('74 bpm'), findsAtLeastNWidgets(1));
    expect(find.text('98 %'), findsOneWidget);
    // Does not invent alerts on normal patient & does not leak mock data
    expect(find.text('Critical vital detected'), findsNothing);
    expect(find.text('R. Patil'), findsNothing);
    expect(find.text('PT-102'), findsNothing);
    expect(find.text('Bed 02'), findsNothing);

    // Recent Readings displays real recorded values
    await tester.scrollUntilVisible(find.text('Recent Readings'), 240);
    expect(find.text('82 bpm'), findsOneWidget);
    expect(find.text('79 bpm'), findsOneWidget);
    expect(find.text('No live trend data — awaiting bedside signal'), findsNothing);
  });

  testWidgets(
      'Critical HR, Critical SpO2, and View History route propagation preserve real backend patient ID',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final observer = _RecordingNavigatorObserver();

    await tester.pumpWidget(
      buildRestDetailApp(
        routeArgs: const WardPatient(
          backendId: 777,
          id: 'PT-777',
          name: 'N. Deshmukh',
          ward: 'Ward 5',
          bedNumber: 'Bed 14',
          heartRateBpm: 45,
          spo2Percent: 89,
          severity: PatientSeverity.critical,
          freshness: TelemetryFreshness.live,
          signalAgeLabel: 'Updated: 4 sec ago',
        ),
        observer: observer,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/777') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 777,
                  code: 'PT-777',
                  fullName: 'N. Deshmukh',
                  ward: 'Ward 5',
                  bedNumber: 'Bed 14',
                  activeAlertCount: 1,
                  latestVital: {
                    'id': 7701,
                    'heartRate': 45,
                    'spo2': 89,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'abnormal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(seconds: 4))
                        .toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/777/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 777,
                'vitals': [
                  vitalRow(
                    id: 7701,
                    patientId: 777,
                    hr: 45,
                    spo2: 89,
                    clinicalStatus: 'abnormal',
                    recordedAt: fixedNow.subtract(const Duration(seconds: 4)),
                  ),
                ],
                'pagination': {'limit': 100, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('N. Deshmukh'), findsOneWidget);
    expect(find.text('Ward 5'), findsOneWidget);
    expect(find.text('Bed 14 • PT-777'), findsOneWidget);
    expect(find.text('CRITICAL'), findsOneWidget);
    expect(find.text('45 bpm'), findsAtLeastNWidgets(1));
    expect(find.text('89 %'), findsOneWidget);
    expect(find.text('• Heart rate below normal range'), findsOneWidget);
    expect(find.text('• SpO₂ below safe range'), findsOneWidget);

    await tester.tap(find.byKey(const Key('view_history_button')));
    await tester.pumpAndSettle();

    expect(observer.lastPushedRoute?.settings.name, AppRoutes.patientHistory);
    final historyArg = observer.lastPushedRoute?.settings.arguments;
    expect(historyArg, isA<PatientDetailData>());
    final detailArg = historyArg! as PatientDetailData;
    expect(detailArg.backendPatientId, 777);
    expect(detailArg.patientId, 'PT-777');
    expect(detailArg.patientName, 'N. Deshmukh');
    expect(find.text('N. Deshmukh • Bed 14'), findsOneWidget);
    expect(find.text('Historical Records • PT-777'), findsOneWidget);
  });

  testWidgets('Stale normal REST telemetry shows STALE + ATTENTION and never LIVE',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestDetailApp(
        routeArgs: const BedPatientItem(
          backendPatientId: 601,
          bedNumber: 'Bed 06',
          occupancyStatus: BedOccupancyStatus.occupied,
          patientId: 'PT-601',
          patientName: 'S. Nair',
        ),
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/601') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 601,
                  code: 'PT-601',
                  fullName: 'S. Nair',
                  ward: 'Ward 3',
                  bedNumber: 'Bed 06',
                  activeAlertCount: 0,
                  latestVital: {
                    'id': 61,
                    'heartRate': 86,
                    'spo2': 96,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'normal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(minutes: 10))
                        .toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/601/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 601,
                'vitals': [],
                'pagination': {'limit': 100, 'offset': 0, 'count': 0},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('S. Nair'), findsOneWidget);
    expect(find.text('STALE'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);
    expect(find.text('ATTENTION'), findsOneWidget);
    expect(find.text('Latest recorded (not live)'), findsNWidgets(2));
    expect(find.text('Stale telemetry warning'), findsOneWidget);
  });

  testWidgets(
      'Stale abnormal REST telemetry preserves CRITICAL (LAST RECORDED), shows STALE, and never implies LIVE',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 602,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/602') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 602,
                  code: 'PT-602',
                  fullName: 'K. Joshi',
                  ward: 'Ward 3',
                  bedNumber: 'Bed 11',
                  activeAlertCount: 1,
                  latestVital: {
                    'id': 62,
                    'heartRate': 122,
                    'spo2': 89,
                    'telemetryStatus': 'stale',
                    'clinicalStatus': 'abnormal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(minutes: 18))
                        .toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/602/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 602,
                'vitals': [],
                'pagination': {'limit': 100, 'offset': 0, 'count': 0},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('K. Joshi'), findsOneWidget);
    expect(find.text('CRITICAL (LAST RECORDED)'), findsOneWidget);
    expect(find.text('STALE'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);
    expect(find.text('Critical vital (last recorded — stale)'), findsOneWidget);
    expect(find.text('Latest recorded (not live)'), findsNWidgets(2));
  });

  testWidgets(
      'No recent signal and empty vitals history show NO RECENT SIGNAL, empty trend state, and no fake values',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 603,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/603') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 603,
                  code: 'PT-603',
                  fullName: 'V. Menon',
                  ward: 'Ward 1',
                  bedNumber: 'Bed 03',
                  activeAlertCount: 0,
                  latestVital: {
                    'id': 63,
                    'heartRate': null,
                    'spo2': null,
                    'telemetryStatus': 'missing',
                    'clinicalStatus': 'unknown',
                    'recordedAt': fixedNow
                        .subtract(const Duration(minutes: 40))
                        .toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/603/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 603,
                'vitals': [],
                'pagination': {'limit': 100, 'offset': 0, 'count': 0},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('V. Menon'), findsOneWidget);
    expect(find.text('NO RECENT SIGNAL'), findsOneWidget);
    expect(find.text('NO SIGNAL'), findsOneWidget);
    expect(find.text('NORMAL'), findsNothing);
    expect(find.text('LIVE'), findsNothing);
    expect(find.text('--'), findsNWidgets(2));

    await tester.scrollUntilVisible(find.text('Recent Readings'), 240);
    expect(
      find.text('No live trend data — awaiting bedside signal'),
      findsAtLeastNWidgets(1),
    );
    expect(find.text('No vital readings recorded yet.'), findsOneWidget);
  });

  testWidgets('404 patient not found renders clean empty/not-found recovery without mock patient',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 9999,
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': false,
              'error': {'code': 'PATIENT_NOT_FOUND', 'message': 'Patient not found'},
            }),
            404,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_detail_error_card')), findsOneWidget);
    expect(find.text('Patient Not Found'), findsOneWidget);
    expect(find.byKey(const Key('patient_detail_error_back_button')), findsOneWidget);
    expect(find.text('Go Back'), findsOneWidget);
    expect(find.text('R. Patil'), findsNothing);
    expect(find.text('PT-102'), findsNothing);
  });

  testWidgets('Network error shows retry action and recovers when REST request succeeds',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    var failNetwork = true;
    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 509,
        mockClient: MockClient((request) async {
          if (failNetwork) {
            throw const SocketException('Connection reset');
          }
          if (request.url.path == '/api/patients/509') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 509,
                  code: 'PT-509',
                  fullName: 'M. Kulkarni',
                  ward: 'ICU-East',
                  bedNumber: 'Bed 09',
                  latestVital: {
                    'id': 910,
                    'heartRate': 72,
                    'spo2': 98,
                    'telemetryStatus': 'valid',
                    'clinicalStatus': 'normal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(seconds: 5))
                        .toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': 509,
              'vitals': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_detail_error_card')), findsOneWidget);
    expect(
      find.text(
        'Unable to reach the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('patient_detail_retry_button')), findsOneWidget);

    failNetwork = false;
    await tester.tap(find.byKey(const Key('patient_detail_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_detail_error_card')), findsNothing);
    expect(find.text('M. Kulkarni'), findsOneWidget);
    expect(find.text('Bed 09 • PT-509'), findsOneWidget);
  });

  testWidgets('401 unauthorized clears token and Sign In Again navigates to LoginScreen',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 509,
        tokenStorage: storage,
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': false,
              'error': {'code': 'INVALID_TOKEN', 'message': 'Token expired'},
            }),
            401,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(await storage.getToken(), isNull);
    expect(find.byKey(const Key('patient_detail_signin_button')), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patient_detail_signin_button')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets('Compact 320x640 phone viewport renders REST stale-critical Patient Detail without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      buildRestDetailApp(
        patientId: 602,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/602') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': restPatientPayload(
                  id: 602,
                  code: 'PT-602',
                  fullName: 'K. Joshi',
                  ward: 'Ward 3',
                  bedNumber: 'Bed 11',
                  activeAlertCount: 1,
                  latestVital: {
                    'id': 62,
                    'heartRate': 122,
                    'spo2': 89,
                    'telemetryStatus': 'stale',
                    'clinicalStatus': 'abnormal',
                    'recordedAt': fixedNow
                        .subtract(const Duration(minutes: 18))
                        .toIso8601String(),
                  },
                ),
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': 602,
              'vitals': [
                vitalRow(
                  id: 62,
                  patientId: 602,
                  hr: 122,
                  spo2: 89,
                  telemetryStatus: 'stale',
                  clinicalStatus: 'abnormal',
                  recordedAt: fixedNow.subtract(const Duration(minutes: 18)),
                ),
              ],
              'pagination': {'limit': 100, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('K. Joshi'), findsOneWidget);
    expect(find.text('CRITICAL (LAST RECORDED)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Recent Readings'), 200);
    expect(find.text('Recent Readings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Compact 320x640 fallback Patient Detail scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      const SentinelWardApp(
        initialRoute: AppRoutes.patientDetail,
        initialUser: ApiUser(
          id: 1,
          username: 'nurse.priya',
          fullName: 'Priya Sharma',
          role: 'nurse',
          isActive: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('R. Patil'), findsOneWidget);
    expect(find.text('124 bpm'), findsAtLeastNWidgets(1));
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Recent Readings'), 200);
    expect(find.text('Recent Readings'), findsOneWidget);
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
