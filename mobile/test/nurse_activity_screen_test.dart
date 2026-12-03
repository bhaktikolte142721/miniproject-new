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
import 'package:sentinel_ward_mobile/models/nurse_activity_data.dart';
import 'package:sentinel_ward_mobile/screens/activity/nurse_activity_screen.dart';
import 'package:sentinel_ward_mobile/services/api/activity_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/widgets/nurse_activity_timeline_item.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_bottom_nav.dart';

void main() {
  final fixedNow = DateTime(2026, 12, 2, 14, 0, 0).toUtc();

  void setPhoneViewport(
    WidgetTester tester, [
    Size size = const Size(390, 844),
  ]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder activityListScrollable() => find.descendant(
        of: find.byKey(const Key('nurse_activity_list_view')),
        matching: find.byType(Scrollable),
      );

  Map<String, dynamic> apiActivityJson({
    required int id,
    int? userId = 2,
    String? username = 'nurse.priya',
    String? userFullName = 'Priya Sharma',
    String? userRole = 'nurse',
    required String action,
    String? entityType = 'patient',
    int? patientId,
    String? patientCode,
    int? alertId,
    int? deviceId,
    String? deviceUid,
    Map<String, dynamic>? metadata,
    DateTime? occurredAt,
  }) {
    return {
      'id': id,
      'userId': userId,
      'username': username,
      'userFullName': userFullName,
      'userRole': userRole,
      'action': action,
      'entityType': entityType,
      'patientId': patientId,
      'patientCode': patientCode,
      'alertId': alertId,
      'deviceId': deviceId,
      'deviceUid': deviceUid,
      'metadata': metadata,
      'occurredAt': occurredAt?.toIso8601String(),
    };
  }

  List<Map<String, dynamic>> sampleBackendActivity() {
    final localToday1045 = DateTime(2026, 12, 2, 10, 45).toUtc();
    final localToday0958 = DateTime(2026, 12, 2, 9, 58).toUtc();
    final localToday0928 = DateTime(2026, 12, 2, 9, 28).toUtc();
    final localYesterday2015 = DateTime(2026, 12, 1, 20, 15).toUtc();
    final localYesterday1955 = DateTime(2026, 12, 1, 19, 55).toUtc();

    // Intentionally unsorted in response to prove chronological newest-first sorting
    return [
      apiActivityJson(
        id: 602,
        userId: 3,
        username: 'nurse.rahul',
        userFullName: 'Rahul Verma',
        action: 'alert_resolved',
        entityType: 'alert',
        patientId: 502,
        patientCode: 'PT-502',
        alertId: 88,
        metadata: {'alertType': 'spo2_low', 'note': 'SpO2 stabilized'},
        occurredAt: localToday0958,
      ),
      apiActivityJson(
        id: 598,
        userId: 2,
        username: 'nurse.priya',
        userFullName: 'Priya Sharma',
        action: 'login',
        entityType: 'user',
        occurredAt: localYesterday1955,
      ),
      apiActivityJson(
        id: 605,
        userId: 2,
        username: 'nurse.priya',
        userFullName: 'Priya Sharma',
        action: 'alert_acknowledged',
        entityType: 'alert',
        patientId: 501,
        patientCode: 'PT-501',
        alertId: 91,
        metadata: {
          'alertType': 'heart_rate_high',
          'severity': 'critical',
          'patientName': 'R. Patil',
          'bedNumber': 'Bed 02',
        },
        occurredAt: localToday1045,
      ),
      apiActivityJson(
        id: 599,
        userId: 3,
        username: 'nurse.rahul',
        userFullName: 'Rahul Verma',
        action: 'vitals_reviewed',
        entityType: 'patient',
        patientId: 501,
        patientCode: 'PT-501',
        metadata: {'patientName': 'R. Patil', 'bedNumber': 'Bed 02'},
        occurredAt: localYesterday2015,
      ),
      apiActivityJson(
        id: 601,
        userId: 4,
        username: 'nurse.anita',
        userFullName: 'Anita Deshmukh',
        action: 'patient_updated',
        entityType: 'patient',
        patientId: 503,
        patientCode: 'PT-503',
        metadata: {
          'updatedFields': ['notes'],
          'note': 'Adjusted oxygen flow',
        },
        occurredAt: localToday0928,
      ),
    ];
  }

  Widget buildRestActivityApp({
    required MockClient mockClient,
    InMemoryTokenStorage? tokenStorage,
  }) {
    final storage = tokenStorage ?? InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: mockClient,
    );
    final activityService = ActivityApiService(client);
    final authService = AuthApiService(client: client, tokenStorage: storage);

    return MaterialApp(
      theme: AppTheme.light,
      onGenerateRoute: (settings) {
        if (settings.name == AppRoutes.nurseActivity || settings.name == '/') {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => NurseActivityScreen(
              activityApiService: activityService,
              nowProvider: () => fixedNow,
            ),
          );
        }
        return AppRouter.onGenerateRoute(
          settings,
          isAuthenticated: true,
          authApiService: authService,
          activityApiService: activityService,
        );
      },
      initialRoute: AppRoutes.nurseActivity,
    );
  }

  // ---------------------------------------------------------------------------
  // Local fallback UI test
  // ---------------------------------------------------------------------------

  testWidgets('Local fallback mode preserves mock Nurse Activity filters and empty reset',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const NurseActivityScreen(records: MockNurseActivityData.records),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('activity_item_ACT-301')), findsOneWidget);

    await tester.tap(find.byKey(const Key('activity_filter_date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No Data').last);
    await tester.pumpAndSettle();

    expect(find.text('No activity recorded'), findsOneWidget);

    await tester.tap(find.byKey(const Key('activity_reset_filters_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('activity_item_ACT-301')), findsOneWidget);
  });

  // ---------------------------------------------------------------------------
  // REST integration tests
  // ---------------------------------------------------------------------------

  testWidgets('Shows loading state without fake activity records while GET /api/activity is pending',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final completer = Completer<http.Response>();

    await tester.pumpWidget(
      buildRestActivityApp(
        mockClient: MockClient((_) => completer.future),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('nurse_activity_loading_card')), findsOneWidget);
    expect(find.text('Loading nurse activity...'), findsOneWidget);
    expect(find.byType(NurseActivityTimelineItem), findsNothing);
    expect(find.text('Acknowledged Critical Alert'), findsNothing);

    completer.complete(
      http.Response(
        jsonEncode({
          'ok': true,
          'activity': [],
          'pagination': {'limit': 100, 'offset': 0, 'count': 0},
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nurse_activity_loading_card')), findsNothing);
  });

  testWidgets(
      'REST Nurse Activity maps backend records, sorts newest-first, and supports Date, Nurse, Action, and Patient filters',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final rows = sampleBackendActivity();

    await tester.pumpWidget(
      buildRestActivityApp(
        mockClient: MockClient((request) async {
          if (request.url.path == '/api/activity') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'activity': rows,
                'pagination': {'limit': 100, 'offset': 0, 'count': rows.length},
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      ),
    );
    await tester.pumpAndSettle();

    // Chronological newest-first order: 605, 602, 601, 599, 598
    final visibleIds = tester
        .widgetList<NurseActivityTimelineItem>(
          find.byType(NurseActivityTimelineItem),
        )
        .map((w) => w.item.id)
        .toList();
    expect(visibleIds.first, '605');

    final item605 = find.byKey(const ValueKey<String>('activity_item_605'));
    expect(item605, findsOneWidget);
    expect(find.descendant(of: item605, matching: find.text('Priya Sharma')), findsOneWidget);
    expect(find.descendant(of: item605, matching: find.text('Acknowledged Critical Alert')), findsOneWidget);
    expect(find.descendant(of: item605, matching: find.text('R. Patil • Bed 02 • PT-501')), findsOneWidget);

    // Date filter: Yesterday -> keeps 599 and 598, hides Today 605
    await tester.tap(find.byKey(const Key('activity_filter_date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yesterday').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('activity_item_599')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_598')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_605')), findsNothing);

    // Reset Date to All Dates -> filter by Nurse = Rahul Verma
    await tester.tap(find.byKey(const Key('activity_filter_date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Dates').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('activity_filter_nurse')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rahul Verma').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('activity_item_602')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_599')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_605')), findsNothing);

    // Action filter -> Patients (keeps only 599 for Rahul Verma)
    await tester.tap(find.byKey(const Key('activity_filter_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Patients').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('activity_item_599')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_602')), findsNothing);

    // Reset Nurse & Action -> filter by Patient PT-502 (shows 602 only)
    await tester.tap(find.byKey(const Key('activity_filter_nurse')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Nurses').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('activity_filter_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Actions').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('activity_filter_patient')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PT-502').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('activity_item_602')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_605')), findsNothing);

    final bottomNav = tester.widget<SentinelBottomNav>(
      find.byType(SentinelBottomNav),
    );
    expect(bottomNav.currentTab, SentinelNavTab.nurseActivity);
  });

  testWidgets('Empty backend activity response renders clean empty state without fake items',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    await tester.pumpWidget(
      buildRestActivityApp(
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': true,
              'activity': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nurse_activity_empty_card')), findsOneWidget);
    expect(find.text('No activity recorded'), findsOneWidget);
    expect(find.byKey(const Key('activity_refresh_button')), findsOneWidget);
    expect(find.byType(NurseActivityTimelineItem), findsNothing);
  });

  testWidgets('Network error shows retry action and recovers when GET /api/activity succeeds',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    var failNetwork = true;

    await tester.pumpWidget(
      buildRestActivityApp(
        mockClient: MockClient((_) async {
          if (failNetwork) {
            throw const SocketException('Network down');
          }
          return http.Response(
            jsonEncode({
              'ok': true,
              'activity': sampleBackendActivity(),
              'pagination': {'limit': 100, 'offset': 0, 'count': 5},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nurse_activity_error_card')), findsOneWidget);
    expect(
      find.text(
        'Unable to reach the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );

    failNetwork = false;
    await tester.tap(find.byKey(const Key('nurse_activity_retry_button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('nurse_activity_error_card')), findsNothing);
    expect(find.byKey(const ValueKey<String>('activity_item_605')), findsOneWidget);
  });

  testWidgets('401 unauthorized clears token and Sign In Again navigates to LoginScreen',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    final storage = InMemoryTokenStorage();
    await storage.saveToken('expired-jwt');

    await tester.pumpWidget(
      buildRestActivityApp(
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
    expect(find.byKey(const Key('nurse_activity_signin_button')), findsOneWidget);
    expect(find.text('Sign In Again'), findsOneWidget);

    await tester.tap(find.byKey(const Key('nurse_activity_signin_button')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });

  testWidgets('Navigating to Nurse Activity from Live Ward bottom nav loads REST activity cleanly',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));
    final apiClient = ApiClient(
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
        if (request.url.path == '/api/activity') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'activity': sampleBackendActivity(),
              'pagination': {'limit': 100, 'offset': 0, 'count': 5},
            }),
            200,
          );
        }
        return http.Response(
          jsonEncode({'ok': true, 'vitals': [], 'count': 0}),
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
        apiClient: apiClient,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();

    expect(find.text('Nurse Activity'), findsOneWidget);
    expect(find.text('Priya Sharma'), findsOneWidget);
    expect(
      tester.widget<SentinelBottomNav>(find.byType(SentinelBottomNav)).currentTab,
      SentinelNavTab.nurseActivity,
    );
  });

  testWidgets('Compact 320x640 phone viewport renders REST Nurse Activity and scrolls without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));

    await tester.pumpWidget(
      buildRestActivityApp(
        mockClient: MockClient((_) async {
          return http.Response(
            jsonEncode({
              'ok': true,
              'activity': sampleBackendActivity(),
              'pagination': {'limit': 100, 'offset': 0, 'count': 5},
            }),
            200,
          );
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nurse Activity'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('activity_item_605')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('activity_item_598')),
      200,
      scrollable: activityListScrollable(),
    );
    expect(find.text('Signed In to Shift'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
