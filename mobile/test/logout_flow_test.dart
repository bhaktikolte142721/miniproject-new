import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/core/routing/app_routes.dart';
import 'package:sentinel_ward_mobile/main.dart';
import 'package:sentinel_ward_mobile/screens/login/login_screen.dart';
import 'package:sentinel_ward_mobile/services/api/api_client.dart';
import 'package:sentinel_ward_mobile/services/api/auth_api_service.dart';
import 'package:sentinel_ward_mobile/services/api/token_storage.dart';

void main() {
  void setPhoneViewport(
    WidgetTester tester, [
    Size size = const Size(390, 844),
  ]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  ApiClient buildTestClient({
    required InMemoryTokenStorage storage,
    required Future<http.Response> Function(http.Request request) onLogout,
  }) {
    return ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: storage,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/auth/login') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'token': 'jwt-active-session',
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
        if (request.url.path == '/api/auth/logout') {
          return onLogout(request);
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
  }

  Future<void> signInThroughUi(WidgetTester tester) async {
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
  }

  testWidgets(
      'Logout confirmation dialog cancels cleanly and confirms POST /api/auth/logout, clears token/state, and gates protected routes',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final storage = InMemoryTokenStorage();
    var logoutCalls = 0;
    String? logoutAuthHeader;

    final client = buildTestClient(
      storage: storage,
      onLogout: (request) async {
        logoutCalls += 1;
        logoutAuthHeader = request.headers['Authorization'];
        return http.Response(jsonEncode({'ok': true}), 200);
      },
    );

    await tester.pumpWidget(
      SentinelWardApp(
        apiClient: client,
        authApiService: AuthApiService(client: client, tokenStorage: storage),
      ),
    );
    await tester.pumpAndSettle();

    await signInThroughUi(tester);
    expect(await storage.getToken(), 'jwt-active-session');

    // Logout action is visible immediately to the left of the notification bell
    final logoutButton = find.byKey(const Key('app_bar_logout_button'));
    final bellButton = find.byIcon(Icons.notifications_outlined).first;
    expect(logoutButton, findsOneWidget);
    expect(bellButton, findsOneWidget);
    final logoutRect = tester.getRect(logoutButton);
    final bellRect = tester.getRect(bellButton);
    expect(logoutRect.right, lessThanOrEqualTo(bellRect.left));
    expect(bellRect.right, lessThanOrEqualTo(390.0));

    // Tapping Logout opens confirmation dialog
    await tester.tap(logoutButton);
    await tester.pumpAndSettle();
    expect(find.text('Log out?'), findsOneWidget);
    expect(
      find.text('Are you sure you want to log out of SENTINEL-Ward?'),
      findsOneWidget,
    );
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Log Out'), findsOneWidget);

    // Cancel keeps user authenticated
    await tester.tap(find.byKey(const Key('logout_cancel_button')));
    await tester.pumpAndSettle();
    expect(find.text('Live Ward'), findsOneWidget);
    expect(logoutCalls, 0);
    expect(await storage.getToken(), 'jwt-active-session');

    // Confirming Logout revokes token via POST /api/auth/logout, clears state, returns to /login
    await tester.tap(logoutButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logout_confirm_button')));
    await tester.pumpAndSettle();

    expect(logoutCalls, 1);
    expect(logoutAuthHeader, 'Bearer jwt-active-session');
    expect(await storage.getToken(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Live Ward'), findsNothing);

    // User cannot return via back navigation or manual route entry after logout
    final NavigatorState navigator = tester.state(find.byType(Navigator));
    expect(navigator.canPop(), isFalse);
    navigator.pushNamed(AppRoutes.liveWard);
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('Live Ward'), findsNothing);
  });

  testWidgets(
      'Logout from Nurse Activity profile action succeeds even when backend returns network/server failure',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    for (final failureMode in ['network', 'timeout', 'server']) {
      final storage = InMemoryTokenStorage();
      var logoutAttempts = 0;

      final client = buildTestClient(
        storage: storage,
        onLogout: (_) async {
          logoutAttempts += 1;
          if (failureMode == 'network') {
            throw const SocketException('Network unreachable');
          }
          if (failureMode == 'timeout') {
            throw TimeoutException('Timed out');
          }
          return http.Response(
            jsonEncode({
              'ok': false,
              'error': {'code': 'INTERNAL_ERROR', 'message': 'Sensitive stack trace'},
            }),
            500,
          );
        },
      );

      await tester.pumpWidget(
        SentinelWardApp(
          key: ValueKey<String>('app_$failureMode'),
          apiClient: client,
          authApiService: AuthApiService(client: client, tokenStorage: storage),
        ),
      );
      await tester.pumpAndSettle();

      await signInThroughUi(tester);
      expect(await storage.getToken(), 'jwt-active-session');

      // Navigate to Nurse Activity and tap its profile logout icon
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Nurse Activity'), findsOneWidget);

      final profileLogout =
          find.byKey(const Key('nurse_activity_profile_logout_button'));
      expect(profileLogout, findsOneWidget);
      await tester.tap(profileLogout);
      await tester.pumpAndSettle();

      expect(find.text('Log out?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('logout_confirm_button')));
      await tester.pumpAndSettle();

      expect(logoutAttempts, 1);
      expect(await storage.getToken(), isNull);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.textContaining('Sensitive stack trace'), findsNothing);
    }
  });

  testWidgets('Compact 320x640 AppBar logout action renders cleanly without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));
    final storage = InMemoryTokenStorage();
    final client = buildTestClient(
      storage: storage,
      onLogout: (_) async => http.Response(jsonEncode({'ok': true}), 200),
    );

    await tester.pumpWidget(
      SentinelWardApp(
        apiClient: client,
        authApiService: AuthApiService(client: client, tokenStorage: storage),
      ),
    );
    await tester.pumpAndSettle();
    await signInThroughUi(tester);

    void expectLogoutLeftOfBell() {
      final logoutFinder = find.byKey(const Key('app_bar_logout_button'));
      final bellFinder = find.byIcon(Icons.notifications_outlined).first;
      expect(logoutFinder, findsOneWidget);
      expect(bellFinder, findsOneWidget);
      expect(
        tester.getRect(logoutFinder).right,
        lessThanOrEqualTo(tester.getRect(bellFinder).left),
      );
      expect(tester.getRect(bellFinder).right, lessThanOrEqualTo(320.0));
      expect(tester.takeException(), isNull);
    }

    expectLogoutLeftOfBell();

    await tester.tap(find.text('Beds'));
    await tester.pumpAndSettle();
    expectLogoutLeftOfBell();

    await tester.tap(find.text('Alerts'));
    await tester.pumpAndSettle();
    expectLogoutLeftOfBell();

    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('nurse_activity_profile_logout_button')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
