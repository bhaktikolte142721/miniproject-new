import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/core/routing/app_routes.dart';
import 'package:sentinel_ward_mobile/core/theme/app_theme.dart';
import 'package:sentinel_ward_mobile/main.dart';
import 'package:sentinel_ward_mobile/models/api/api_models.dart';
import 'package:sentinel_ward_mobile/screens/login/login_screen.dart';
import 'package:sentinel_ward_mobile/screens/placeholder_foundation_screen.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_bottom_nav.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_primary_button.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_status_indicator.dart';
import 'package:sentinel_ward_mobile/widgets/sentinel_text_field.dart';

void main() {
  testWidgets('A revoked session removes open patient routes', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      SecureTokenStorage.tokenKey: 'revoked-test-session',
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          const SentinelWardApp(
            initialRoute: AppRoutes.liveWard,
            enableRealtime: false,
            initialUser: ApiUser(
              id: 1,
              username: 'fixture.nurse',
              fullName: 'Fixture Nurse',
              role: 'nurse',
              isActive: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.byType(SentinelBottomNav), findsNothing);
        final loginContext = tester.element(find.byType(LoginScreen));
        expect(Navigator.of(loginContext).canPop(), isFalse);
      },
      () => MockClient((request) async {
        return http.Response('{"error":{"code":"TOKEN_REVOKED"}}', 401);
      }),
    );
  });

  testWidgets(
    'App launches at LoginScreen, guards protected routes, and routes login to LiveWard',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final storage = InMemoryTokenStorage();
      final mockApiClient = ApiClient(
        config: const ApiConfig.local(),
        tokenStorage: storage,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/auth/login') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'token': 'jwt-test-token',
                'user': {
                  'id': 1,
                  'username': 'nurse.priya',
                  'fullName': 'Priya Sharma',
                  'role': 'nurse',
                  'isActive': true,
                },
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
                    'ward': 'Ward 3',
                    'bedNumber': 'Bed 02',
                    'status': 'active',
                    'activeAlertCount': 1,
                  },
                ],
                'pagination': {'limit': 100, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/102') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'patient': {
                  'id': 102,
                  'patientCode': 'PT-102',
                  'fullName': 'R. Patil',
                  'ward': 'Ward 3',
                  'bedNumber': 'Bed 02',
                  'status': 'active',
                  'activeAlertCount': 1,
                },
              }),
              200,
            );
          }
          if (request.url.path == '/api/patients/102/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'vitals': [
                  {
                    'id': 1,
                    'patientId': 102,
                    'heartRate': 124,
                    'spo2': 88,
                    'status': 'critical',
                    'recordedAt': DateTime.now().toUtc().toIso8601String(),
                  },
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 1},
              }),
              200,
            );
          }
          if (request.url.path == '/api/vitals') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'vitals': [
                  {
                    'id': 1,
                    'patientId': 102,
                    'heartRate': 124,
                    'spo2': 88,
                    'status': 'critical',
                    'recordedAt': DateTime.now().toUtc().toIso8601String(),
                  },
                ],
                'pagination': {'limit': 200, 'offset': 0, 'count': 1},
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

      final authService = AuthApiService(
        client: mockApiClient,
        tokenStorage: storage,
      );

      await tester.pumpWidget(
        SentinelWardApp(apiClient: mockApiClient, authApiService: authService),
      );
      await tester.pumpAndSettle();

      // Launches at Login screen, never Design System Foundation
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Design System Foundation'), findsNothing);
      expect(find.textContaining('Active Route: /'), findsNothing);

      // Unauthenticated manual navigation to protected routes stays gated at Login
      final NavigatorState navigator = tester.state(find.byType(Navigator));
      for (final protectedRoute in [
        AppRoutes.root,
        AppRoutes.liveWard,
        AppRoutes.patientsBeds,
        AppRoutes.patientDetail,
        AppRoutes.patientHistory,
        AppRoutes.alerts,
        AppRoutes.nurseActivity,
      ]) {
        navigator.pushNamed(protectedRoute);
        await tester.pumpAndSettle();
        expect(find.byType(LoginScreen), findsOneWidget);
        expect(find.text('Design System Foundation'), findsNothing);
      }

      // Real login through AuthApiService navigates to /ward
      await tester.enterText(
        find.byKey(const Key('login_username_field')),
        'nurse.priya',
      );
      await tester.enterText(
        find.byKey(const Key('login_password_field')),
        'secret123',
      );
      await tester.tap(find.byKey(const Key('login_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('Live Ward'), findsOneWidget);
      expect(find.text('Design System Foundation'), findsNothing);

      final bottomNavRect = tester.getRect(find.byType(SentinelBottomNav));
      expect(bottomNavRect.height, greaterThanOrEqualTo(68.0));
      expect(bottomNavRect.bottom, lessThanOrEqualTo(844.0));
      expect(
        tester
            .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
            .currentTab,
        SentinelNavTab.liveWard,
      );

      // Patient Detail -> View History -> Back -> Back
      await tester.tap(
        find.byKey(const ValueKey<String>('patient_card_PT-102')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Patient Detail'), findsOneWidget);

      await tester.tap(find.byKey(const Key('view_history_button')));
      await tester.pumpAndSettle();
      expect(find.text('Patient History'), findsOneWidget);

      await tester.tap(find.byKey(const Key('patient_history_back_button')));
      await tester.pumpAndSettle();
      expect(find.text('Patient Detail'), findsOneWidget);

      await tester.tap(find.byKey(const Key('patient_detail_back_button')));
      await tester.pumpAndSettle();
      expect(find.text('Live Ward'), findsOneWidget);

      // Bottom navigation reaches Beds (/patients), Alerts (/alerts), Activity (/activity), and Ward (/ward)
      await tester.tap(find.text('Beds'));
      await tester.pumpAndSettle();
      expect(find.text('Patients & Beds'), findsOneWidget);
      expect(
        tester
            .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
            .currentTab,
        SentinelNavTab.patientsBeds,
      );

      await tester.tap(find.text('Alerts'));
      await tester.pumpAndSettle();
      expect(find.text('Alerts'), findsAtLeastNWidgets(1));
      expect(
        tester
            .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
            .currentTab,
        SentinelNavTab.alerts,
      );

      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Nurse Activity'), findsOneWidget);
      expect(
        tester
            .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
            .currentTab,
        SentinelNavTab.nurseActivity,
      );

      await tester.tap(find.text('Ward'));
      await tester.pumpAndSettle();
      expect(find.text('Live Ward'), findsOneWidget);
      expect(
        tester
            .widget<SentinelBottomNav>(find.byType(SentinelBottomNav))
            .currentTab,
        SentinelNavTab.liveWard,
      );
    },
  );

  testWidgets(
    'Standalone PlaceholderFoundationScreen preserves theme and design widgets',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const PlaceholderFoundationScreen(
            routeTitle: 'Foundation Verification',
            routePath: AppRoutes.root,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('SENTINEL-Ward'), findsOneWidget);
      expect(find.text('Foundation Verification'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('Warning / Stale'), findsOneWidget);
      expect(find.text('Critical'), findsOneWidget);
      expect(find.text('No Signal'), findsOneWidget);
    },
  );

  testWidgets(
    'Reusable widgets enforce accessible sizing and states on compact widths',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var pressed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const SentinelTextField(
                    label: 'Nurse ID',
                    errorText: 'Required field',
                  ),
                  const SizedBox(height: 12),
                  SentinelPrimaryButton(
                    label: 'Acknowledge Alert',
                    variant: SentinelButtonVariant.danger,
                    onPressed: () => pressed = true,
                  ),
                  const SizedBox(height: 12),
                  const SentinelStatusIndicator(
                    level: ClinicalStatusLevel.critical,
                    compact: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Required field'), findsOneWidget);
      final buttonRect = tester.getRect(find.byType(ElevatedButton));
      expect(buttonRect.height, greaterThanOrEqualTo(48.0));

      await tester.tap(find.text('Acknowledge Alert'));
      expect(pressed, isTrue);
    },
  );
}
