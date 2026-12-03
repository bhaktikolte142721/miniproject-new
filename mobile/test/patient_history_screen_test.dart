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
import 'package:sentinel_ward_mobile/models/patient_history_data.dart';
import 'package:sentinel_ward_mobile/screens/patient_detail/patient_detail_screen.dart';
import 'package:sentinel_ward_mobile/screens/patient_history/patient_history_screen.dart';
import 'package:sentinel_ward_mobile/services/api/alerts_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/patients_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/widgets/vital_trend_card.dart';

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

  Map<String, dynamic> patientJson({
    required int id,
    required String code,
    required String fullName,
    String ward = 'Ward 6',
    String bedNumber = 'Bed 15',
    int activeAlertCount = 0,
  }) {
    return {
      'id': id,
      'patientCode': code,
      'fullName': fullName,
      'ward': ward,
      'bedNumber': bedNumber,
      'status': 'active',
      'activeAlertCount': activeAlertCount,
      'latestVital': null,
    };
  }

  Map<String, dynamic> vitalJson({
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
      'ward': 'Ward 6',
      'bedNumber': 'Bed 15',
      'heartRate': hr,
      'spo2': spo2,
      'telemetryStatus': telemetryStatus,
      'clinicalStatus': clinicalStatus,
      'recordedAt': recordedAt.toIso8601String(),
    };
  }

  Map<String, dynamic> alertJson({
    required int id,
    required int patientId,
    required String alertType,
    required String severity,
    required String message,
    required String status,
    required DateTime triggeredAt,
  }) {
    return {
      'id': id,
      'patientId': patientId,
      'patientCode': 'PT-$patientId',
      'patientName': 'Patient',
      'ward': 'Ward 6',
      'bedNumber': 'Bed 15',
      'alertType': alertType,
      'severity': severity,
      'message': message,
      'status': status,
      'triggeredAt': triggeredAt.toIso8601String(),
    };
  }

  Widget buildRestHistoryApp({
    required MockClient mockClient,
    int? patientId = 808,
    Object? routeArgs,
    RestHistoryRange initialRestRange = RestHistoryRange.last24Hours,
    InMemoryTokenStorage? tokenStorage,
  }) {
    final storage = tokenStorage ?? InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    final patientsService = PatientsApiService(client);
    final alertsService = AlertsApiService(client);
    final authService = AuthApiService(client: client, tokenStorage: storage);

    return MaterialApp(
      theme: AppTheme.light,
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.patientHistory) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => PatientHistoryScreen(
              patientId: settings.arguments == null ? patientId : null,
              initialRestRange: initialRestRange,
              patientsApiService: patientsService,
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
      onGenerateInitialRoutes: (_) => [
        MaterialPageRoute<void>(
          settings: RouteSettings(
            name: AppRoutes.patientHistory,
            arguments: routeArgs,
          ),
          builder: (_) => PatientHistoryScreen(
            patientId: routeArgs == null ? patientId : null,
            initialRestRange: initialRestRange,
            patientsApiService: patientsService,
            alertsApiService: alertsService,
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
      'Fallback Patient History renders context, filters, native trend charts, readings, and alert history at 390x844 without overflow or LIVE tag',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(
      const SentinelWardApp(
        initialRoute: AppRoutes.patientHistory,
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

    expect(find.text('Patient History'), findsOneWidget);
    expect(find.text('R. Patil • Bed 02'), findsOneWidget);
    expect(find.text('Historical Records • PT-102'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);

    expect(find.byKey(const Key('history_date_range_selector')), findsOneWidget);
    expect(find.text('Nov 23 – Nov 29'), findsOneWidget);
    expect(find.byKey(const Key('history_vital_selector')), findsOneWidget);
    expect(find.text('All Vitals'), findsOneWidget);

    expect(find.byKey(const Key('history_hr_trend_card')), findsOneWidget);
    expect(find.text('Heart Rate (HR)'), findsOneWidget);
    expect(find.text('Avg: 108 bpm'), findsOneWidget);

    expect(find.byKey(const Key('history_spo2_trend_card')), findsOneWidget);
    expect(find.text('SpO₂ (Oxygen Saturation)'), findsOneWidget);
    expect(find.text('Avg: 91%'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Historical Readings'), 240);
    expect(find.text('Historical Readings'), findsOneWidget);
    expect(find.text('HR 124 bpm'), findsAtLeastNWidgets(1));
    expect(find.text('SpO₂ 88%'), findsAtLeastNWidgets(1));
    expect(find.text('Critical'), findsAtLeastNWidgets(1));
    expect(find.text('Warning'), findsAtLeastNWidgets(1));

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('history_reading_3')),
      240,
    );
    expect(find.text('Normal'), findsAtLeastNWidgets(1));

    await tester.scrollUntilVisible(find.text('Alert History'), 240);
    expect(find.text('Alert History'), findsOneWidget);
    expect(find.text('High Heart Rate'), findsAtLeastNWidgets(1));
    expect(find.text('Acknowledged'), findsAtLeastNWidgets(1));
    expect(find.text('Resolved'), findsAtLeastNWidgets(1));

    expect(tester.takeException(), isNull);
  });

  testWidgets('Fallback Date Range and Vital filter dropdowns update historical view locally including empty state',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(
      const SentinelWardApp(
        initialRoute: AppRoutes.patientHistory,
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

    await tester.tap(find.byKey(const Key('history_vital_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heart Rate').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history_hr_trend_card')), findsOneWidget);
    expect(find.byKey(const Key('history_spo2_trend_card')), findsNothing);

    await tester.tap(find.byKey(const Key('history_date_range_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nov 01 – Nov 07').last);
    await tester.pumpAndSettle();

    expect(find.text('No historical records available'), findsOneWidget);
    expect(find.byKey(const Key('history_hr_trend_card')), findsNothing);
  });

  testWidgets('Opening fallback Patient History from fallback Patient Detail preserves context and back navigation works',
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

    await tester.tap(find.byKey(const Key('view_history_button')));
    await tester.pumpAndSettle();

    expect(find.text('Patient History'), findsOneWidget);
    expect(find.text('R. Patil • Bed 02'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patient_history_back_button')));
    await tester.pumpAndSettle();

    expect(find.text('Patient Detail'), findsOneWidget);
  });

  testWidgets('Compact 320x640 phone viewport renders fallback Patient History and scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      const SentinelWardApp(
        initialRoute: AppRoutes.patientHistory,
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

    expect(find.text('Patient History'), findsOneWidget);
    expect(find.text('R. Patil • Bed 02'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Alert History'), 240);
    expect(find.text('Alert History'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // ---------------------------------------------------------------------------
  // Real REST integration tests
  // ---------------------------------------------------------------------------

  testWidgets('Shows loading state without fake charts, readings, or alerts while REST history loads',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final completer = Completer<http.Response>();

    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 808,
        mockClient: MockClient((_) => completer.future),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('patient_history_loading_card')), findsOneWidget);
    expect(find.text('Loading patient history...'), findsOneWidget);
    expect(find.byType(VitalTrendCard), findsNothing);
    expect(find.text('R. Patil'), findsNothing);
    expect(find.text('PT-102'), findsNothing);

    completer.complete(
      http.Response(
        jsonEncode({
          'ok': true,
          'patient': patientJson(
            id: 808,
            code: 'PT-808',
            fullName: 'T. Deshmukh',
          ),
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('patient_history_loading_card')), findsNothing);
  });

  testWidgets(
      'REST history maps identity, chronological charts, reverse-chronological readings, time-window filters, vital selector, real alerts, and never labels LIVE or STALE',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final t5MinAgo = fixedNow.subtract(const Duration(minutes: 5));
    final t35MinAgo = fixedNow.subtract(const Duration(minutes: 35));
    final t3HoursAgo = fixedNow.subtract(const Duration(hours: 3));
    final t4HoursAgo = fixedNow.subtract(const Duration(hours: 4));

    Map<String, String>? capturedAlertQuery;
    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 808,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/808') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': patientJson(
                  id: 808,
                  code: 'PT-808',
                  fullName: 'T. Deshmukh',
                  ward: 'Ward 6',
                  bedNumber: 'Bed 15',
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/808/vitals') {
            // Return readings intentionally unsorted to verify normalization
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 808,
                'vitals': [
                  vitalJson(
                    id: 102,
                    patientId: 808,
                    hr: 88,
                    spo2: 95,
                    recordedAt: t35MinAgo,
                  ),
                  vitalJson(
                    id: 104,
                    patientId: 808,
                    hr: 112,
                    spo2: 90,
                    clinicalStatus: 'abnormal',
                    recordedAt: t5MinAgo,
                  ),
                  vitalJson(
                    id: 101,
                    patientId: 808,
                    hr: 76,
                    spo2: 97,
                    recordedAt: t3HoursAgo,
                  ),
                  // Out of 24h window -> excluded by 24h default unless switched to 7d
                  vitalJson(
                    id: 100,
                    patientId: 808,
                    hr: 68,
                    spo2: 99,
                    recordedAt: t4HoursAgo,
                  ),
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 4},
              }),
              200,
            );
          }
          if (request.url.path == '/api/alerts') {
            capturedAlertQuery = request.url.queryParameters;
            return http.Response(
              jsonEncode({
                'ok': true,
                'alerts': [
                  alertJson(
                    id: 71,
                    patientId: 808,
                    alertType: 'high_hr',
                    severity: 'critical',
                    message: 'HR 112 bpm',
                    status: 'acknowledged',
                    triggeredAt: t5MinAgo,
                  ),
                  alertJson(
                    id: 72,
                    patientId: 808,
                    alertType: 'low_spo2',
                    severity: 'critical',
                    message: 'SpO2 90%',
                    status: 'resolved',
                    triggeredAt: t5MinAgo,
                  ),
                ],
                'pagination': {'limit': 50, 'offset': 0, 'count': 2},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(capturedAlertQuery?['patientId'], '808');
    expect(find.byKey(const Key('patient_history_error_card')), findsNothing);
    // Real patient identity & no LIVE / STALE badges
    expect(find.text('T. Deshmukh • Bed 15'), findsOneWidget);
    expect(find.text('Ward 6 • Historical Records'), findsOneWidget);
    expect(find.text('Historical Records • PT-808'), findsOneWidget);
    expect(find.text('LIVE'), findsNothing);
    expect(find.text('STALE'), findsNothing);
    // Zero fake mock identity
    expect(find.text('R. Patil'), findsNothing);
    expect(find.text('PT-102'), findsNothing);
    expect(find.text('Bed 02'), findsNothing);

    // Chronological trend points in HR chart: [68, 76, 88, 112]
    final hrChart = tester.widget<VitalTrendCard>(
      find.byKey(const Key('history_hr_trend_card')),
    );
    expect(
      hrChart.points15Min.map((p) => p.value).toList(),
      const [68.0, 76.0, 88.0, 112.0],
    );

    // Readings list is newest-first: reading_0 is 112 bpm / 90% Critical
    final row0 = find.byKey(const ValueKey<String>('history_reading_0'));
    await tester.scrollUntilVisible(row0, 200);
    expect(find.descendant(of: row0, matching: find.text('HR 112 bpm')), findsOneWidget);
    expect(find.descendant(of: row0, matching: find.text('SpO₂ 90%')), findsOneWidget);
    expect(find.descendant(of: row0, matching: find.text('Critical')), findsOneWidget);

    // Alert History reflects real backend alerts
    await tester.scrollUntilVisible(find.text('Archived Clinical Alerts'), 240);
    expect(find.text('High Heart Rate'), findsOneWidget);
    expect(find.text('Low SpO₂'), findsOneWidget);
    expect(find.text('2 records'), findsOneWidget);

    // Scroll back up to filter dropdowns
    await tester.scrollUntilVisible(
      find.byKey(const Key('history_date_range_selector')),
      -240,
    );

    // Switch Date Range to Last 1 hour -> includes t5MinAgo (112) and t35MinAgo (88), excludes t3HoursAgo (76) & t4HoursAgo (68)
    await tester.tap(find.byKey(const Key('history_date_range_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 1 hour').last);
    await tester.pumpAndSettle();

    final hrChart1Hour = tester.widget<VitalTrendCard>(
      find.byKey(const Key('history_hr_trend_card')),
    );
    expect(hrChart1Hour.points15Min.map((p) => p.value).toList(), const [88.0, 112.0]);

    // Switch Date Range to Last 15 min -> includes only t5MinAgo (112)
    await tester.tap(find.byKey(const Key('history_date_range_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 15 min').last);
    await tester.pumpAndSettle();

    final hrChart15Min = tester.widget<VitalTrendCard>(
      find.byKey(const Key('history_hr_trend_card')),
    );
    expect(hrChart15Min.points15Min.map((p) => p.value).toList(), const [112.0]);

    // Switch Vital Selector -> SpO2 (hides HR chart & HR values)
    await tester.tap(find.byKey(const Key('history_vital_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SpO₂').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history_hr_trend_card')), findsNothing);
    expect(find.byKey(const Key('history_spo2_trend_card')), findsOneWidget);
    expect(find.text('HR 112 bpm'), findsNothing);

    // Switch Vital Selector -> Heart Rate (hides SpO2 chart)
    await tester.tap(find.byKey(const Key('history_vital_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Heart Rate').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('history_hr_trend_card')), findsOneWidget);
    expect(find.byKey(const Key('history_spo2_trend_card')), findsNothing);
  });

  testWidgets(
      'Missing HR / Missing SpO2, critical HR bradycardia, and zero fabricated alerts when backend has no alerts',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final t10MinAgo = fixedNow.subtract(const Duration(minutes: 10));
    final t5MinAgo = fixedNow.subtract(const Duration(minutes: 5));

    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 809,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/809') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': patientJson(
                  id: 809,
                  code: 'PT-809',
                  fullName: 'A. Bose',
                  ward: 'Ward 1',
                  bedNumber: 'Bed 04',
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/809/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 809,
                'vitals': [
                  // Missing HR, Critical SpO2 (89%)
                  vitalJson(
                    id: 201,
                    patientId: 809,
                    hr: null,
                    spo2: 89,
                    clinicalStatus: 'abnormal',
                    recordedAt: t10MinAgo,
                  ),
                  // Critical bradycardia HR (42 bpm), Missing SpO2
                  vitalJson(
                    id: 202,
                    patientId: 809,
                    hr: 42,
                    spo2: null,
                    clinicalStatus: 'abnormal',
                    recordedAt: t5MinAgo,
                  ),
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 2},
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
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    // Verify reading_0 has HR 42 bpm and missing SpO2 (`--%`)
    final row0 = find.byKey(const ValueKey<String>('history_reading_0'));
    await tester.scrollUntilVisible(row0, 240);
    expect(find.descendant(of: row0, matching: find.text('HR 42 bpm')), findsOneWidget);
    expect(find.descendant(of: row0, matching: find.text('SpO₂ --%')), findsOneWidget);
    expect(find.descendant(of: row0, matching: find.text('Critical')), findsOneWidget);

    // Verify reading_1 has missing HR (`-- bpm`) and SpO2 89%
    final row1 = find.byKey(const ValueKey<String>('history_reading_1'));
    expect(find.descendant(of: row1, matching: find.text('HR -- bpm')), findsOneWidget);
    expect(find.descendant(of: row1, matching: find.text('SpO₂ 89%')), findsOneWidget);

    // Zero fabricated alerts even though vitals are clinically critical
    await tester.scrollUntilVisible(find.text('Archived Clinical Alerts'), 240);
    expect(find.text('0 records'), findsOneWidget);
    expect(find.text('No alerts recorded for the selected vital filter.'), findsOneWidget);
  });

  testWidgets('Empty backend readings and out-of-range readings render empty state cleanly without fake data',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    // Case 1: Backend returns 0 historical readings at all
    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 810,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/810') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': patientJson(
                  id: 810,
                  code: 'PT-810',
                  fullName: 'P. Rao',
                  bedNumber: 'Bed 10',
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/810/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 810,
                'vitals': [],
                'pagination': {'limit': 200, 'offset': 0, 'count': 0},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'ok': true, 'alerts': [], 'pagination': {'limit': 50, 'offset': 0, 'count': 0}}),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_history_empty_card')), findsOneWidget);
    expect(find.text('No historical records available'), findsOneWidget);
    expect(find.byType(VitalTrendCard), findsNothing);
    expect(find.text('R. Patil'), findsNothing);
  });

  testWidgets('Readings outside selected time range trigger empty state cleanly',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final oldReading = fixedNow.subtract(const Duration(hours: 3));
    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 811,
        initialRestRange: RestHistoryRange.last15Min,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/811') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': patientJson(
                  id: 811,
                  code: 'PT-811',
                  fullName: 'R. Sen',
                  bedNumber: 'Bed 11',
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/811/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 811,
                'vitals': [
                  vitalJson(
                    id: 301,
                    patientId: 811,
                    hr: 79,
                    spo2: 96,
                    recordedAt: oldReading,
                  ),
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'ok': true, 'alerts': [], 'pagination': {'limit': 50, 'offset': 0, 'count': 0}}),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_history_empty_card')), findsOneWidget);
    expect(find.byType(VitalTrendCard), findsNothing);

    await tester.tap(find.byKey(const Key('patient_history_empty_reset_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history_hr_trend_card')), findsOneWidget);
    expect(find.text('HR 79 bpm'), findsOneWidget);
  });

  testWidgets('404 patient not found renders clean recovery without mock PT-102 fallback',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 999,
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

    expect(find.byKey(const Key('patient_history_error_card')), findsOneWidget);
    expect(find.text('Patient Not Found'), findsOneWidget);
    expect(find.byKey(const Key('patient_history_error_back_button')), findsOneWidget);
    expect(find.text('R. Patil'), findsNothing);
    expect(find.text('PT-102'), findsNothing);
  });

  testWidgets('Network error shows retry action and recovers when REST request succeeds',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    var failNetwork = true;

    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 808,
        mockClient: MockClient((request) async {
          if (failNetwork) {
            throw const SocketException('Network down');
          }
          if (request.url.path == '/api/patients/808') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': patientJson(
                  id: 808,
                  code: 'PT-808',
                  fullName: 'T. Deshmukh',
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/808/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 808,
                'vitals': [
                  vitalJson(
                    id: 1,
                    patientId: 808,
                    hr: 74,
                    spo2: 98,
                    recordedAt: fixedNow.subtract(const Duration(minutes: 4)),
                  ),
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'ok': true, 'alerts': [], 'pagination': {'limit': 50, 'offset': 0, 'count': 0}}),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_history_error_card')), findsOneWidget);
    expect(
      find.text(
        'Unable to reach the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );

    failNetwork = false;
    await tester.tap(find.byKey(const Key('patient_history_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('patient_history_error_card')), findsNothing);
    expect(find.text('T. Deshmukh • Bed 15'), findsOneWidget);
    expect(find.text('HR 74 bpm'), findsOneWidget);
  });

  testWidgets('401 unauthorized clears token and Sign In Again navigates to LoginScreen',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');

    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 808,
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
    expect(find.byKey(const Key('patient_history_signin_button')), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);

    await tester.tap(find.byKey(const Key('patient_history_signin_button')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets(
      'Patient Detail View History flow propagates exact backendPatientId to Patient History REST endpoint',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    final requestedPaths = <String>[];
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.path == '/api/patients/777') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patient': {
                'id': 777,
                'patientCode': 'PT-777',
                'fullName': 'N. Deshmukh',
                'ward': 'Ward 5',
                'bedNumber': 'Bed 14',
                'status': 'active',
                'activeAlertCount': 1,
                'latestVital': {
                  'id': 7701,
                  'heartRate': 118,
                  'spo2': 89,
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
        if (request.url.path == '/api/patients/777/vitals') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'patientId': 777,
              'vitals': [
                vitalJson(
                  id: 7701,
                  patientId: 777,
                  hr: 118,
                  spo2: 89,
                  clinicalStatus: 'abnormal',
                  recordedAt: fixedNow.subtract(const Duration(minutes: 2)),
                ),
              ],
              'pagination': {'limit': 200, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'ok': true, 'alerts': [], 'pagination': {'limit': 50, 'offset': 0, 'count': 0}}),
          200,
        );
      }),
    );

    final patientsService = PatientsApiService(client);
    final alertsService = AlertsApiService(client);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: PatientDetailScreen(
          patientId: 777,
          patientsApiService: patientsService,
          nowProvider: () => fixedNow,
        ),
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.patientHistory) {
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => PatientHistoryScreen(
                patientsApiService: patientsService,
                alertsApiService: alertsService,
                nowProvider: () => fixedNow,
              ),
            );
          }
          return AppRouter.onGenerateRoute(
            settings,
            isAuthenticated: true,
            patientsApiService: patientsService,
            alertsApiService: alertsService,
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('view_history_button')));
    await tester.pumpAndSettle();

    expect(find.text('Patient History'), findsOneWidget);
    expect(find.text('N. Deshmukh • Bed 14'), findsOneWidget);
    expect(find.text('Historical Records • PT-777'), findsOneWidget);
    expect(
      requestedPaths.where((p) => p == '/api/patients/777/vitals').length,
      greaterThanOrEqualTo(2),
    );
  });

  testWidgets('Compact 320x640 phone viewport renders REST Patient History and scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      buildRestHistoryApp(
        patientId: 808,
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/patients/808') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': patientJson(
                  id: 808,
                  code: 'PT-808',
                  fullName: 'T. Deshmukh',
                  ward: 'Ward 6',
                  bedNumber: 'Bed 15',
                ),
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/808/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patientId': 808,
                'vitals': [
                  vitalJson(
                    id: 1,
                    patientId: 808,
                    hr: 112,
                    spo2: 90,
                    clinicalStatus: 'abnormal',
                    recordedAt: fixedNow.subtract(const Duration(minutes: 5)),
                  ),
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'alerts': [
                alertJson(
                  id: 1,
                  patientId: 808,
                  alertType: 'high_hr',
                  severity: 'critical',
                  message: 'HR 112 bpm',
                  status: 'active',
                  triggeredAt: fixedNow.subtract(const Duration(minutes: 5)),
                ),
              ],
              'pagination': {'limit': 50, 'offset': 0, 'count': 1},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('T. Deshmukh • Bed 15'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Archived Clinical Alerts'), 240);
    expect(find.text('Archived Clinical Alerts'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
