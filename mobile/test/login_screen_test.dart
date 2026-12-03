import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sentinel_ward_mobile/core/config/api_config.dart';
import 'package:sentinel_ward_mobile/core/constants/app_colors.dart';
import 'package:sentinel_ward_mobile/main.dart';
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

  Finder usernameTextField() => find.descendant(
        of: find.byKey(const Key('login_username_field')),
        matching: find.byType(TextField),
      );

  Finder passwordTextField() => find.descendant(
        of: find.byKey(const Key('login_password_field')),
        matching: find.byType(TextField),
      );

  Finder submitButton() => find.descendant(
        of: find.byKey(const Key('login_submit_button')),
        matching: find.byType(ElevatedButton),
      );

  ({
    AuthApiService authService,
    InMemoryTokenStorage tokenStorage,
    ApiClient client,
  }) buildMockAuth(MockClient mockClient) {
    final tokenStorage = InMemoryTokenStorage();
    final client = ApiClient(
      config: const ApiConfig.local(),
      tokenStorage: tokenStorage,
      httpClient: mockClient,
    );
    final authService = AuthApiService(
      client: client,
      tokenStorage: tokenStorage,
    );
    return (
      authService: authService,
      tokenStorage: tokenStorage,
      client: client,
    );
  }

  testWidgets(
      'Login screen renders reference layout cleanly at 390x844 without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(390, 844));

    await tester.pumpWidget(const SentinelWardApp());
    await tester.pumpAndSettle();

    expect(find.text('SENTINEL-Ward'), findsOneWidget);
    expect(
      find.text('Wireless Patient Vitals Monitoring'),
      findsOneWidget,
    );
    expect(find.text('Welcome back'), findsOneWidget);
    expect(
      find.text('Secure access to your ward monitoring system.'),
      findsOneWidget,
    );
    expect(find.text('Nurse ID / Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Remember me'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(
      find.textContaining(
        'This application is for authorized healthcare staff only.',
      ),
      findsOneWidget,
    );

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, AppColors.navyPrimary);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Username validation displays required message, disables button while unresolved, and blocks navigation',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(const SentinelWardApp());
    await tester.pumpAndSettle();

    await tester.enterText(passwordTextField(), 'shift-pass-2026');
    await tester.pump();

    await tester.tap(submitButton());
    await tester.pump();

    expect(find.text('Username is required.'), findsOneWidget);
    expect(find.text('Password is required.'), findsNothing);
    expect(find.text('Live Ward'), findsNothing);
    expect(tester.widget<ElevatedButton>(submitButton()).onPressed, isNull);

    await tester.enterText(usernameTextField(), 'nurse.patel');
    await tester.pump();

    expect(find.text('Username is required.'), findsNothing);
    expect(tester.widget<ElevatedButton>(submitButton()).onPressed, isNotNull);
  });

  testWidgets('Password validation displays required message and blocks navigation',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(const SentinelWardApp());
    await tester.pumpAndSettle();

    await tester.enterText(usernameTextField(), 'nurse.patel');
    await tester.pump();

    await tester.tap(submitButton());
    await tester.pump();

    expect(find.text('Password is required.'), findsOneWidget);
    expect(find.text('Username is required.'), findsNothing);
    expect(find.text('Live Ward'), findsNothing);
    expect(tester.widget<ElevatedButton>(submitButton()).onPressed, isNull);
  });

  testWidgets('Password visibility toggle reveals and obscures password text',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(const SentinelWardApp());
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(passwordTextField()).obscureText, isTrue);

    await tester.tap(
      find.byKey(const Key('login_password_visibility_toggle')),
    );
    await tester.pump();

    expect(tester.widget<TextField>(passwordTextField()).obscureText, isFalse);

    await tester.tap(
      find.byKey(const Key('login_password_visibility_toggle')),
    );
    await tester.pump();

    expect(tester.widget<TextField>(passwordTextField()).obscureText, isTrue);
  });

  testWidgets('Remember me toggles and Forgot password shows staff notice',
      (WidgetTester tester) async {
    setPhoneViewport(tester);
    await tester.pumpWidget(const SentinelWardApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('login_remember_me_toggle')));
    await tester.pump();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);

    await tester.tap(find.byKey(const Key('login_forgot_password_button')));
    await tester.pump();
    expect(
      find.textContaining('Contact your ward charge nurse'),
      findsOneWidget,
    );
  });

  testWidgets(
      'Valid login shows loading state, prevents duplicate submission, stores JWT, and navigates to Live Ward',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final completer = Completer<http.Response>();
    var loginRequests = 0;
    Map<String, dynamic>? capturedPayload;
    String? meAuthHeader;

    final setup = buildMockAuth(
      MockClient((request) async {
        if (request.url.path == '/api/auth/login') {
          loginRequests++;
          capturedPayload = jsonDecode(request.body) as Map<String, dynamic>;
          return completer.future;
        }
        if (request.url.path == '/api/auth/me') {
          meAuthHeader = request.headers['Authorization'];
          return http.Response(
            jsonEncode({
              'ok': true,
              'user': {
                'id': 2,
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
              'patients': [],
              'pagination': {'limit': 100, 'offset': 0, 'count': 0},
            }),
            200,
          );
        }
        if (request.url.path == '/api/vitals') {
          return http.Response(
            jsonEncode({'ok': true, 'vitals': [], 'count': 0}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );

    await tester.pumpWidget(
      SentinelWardApp(
        apiClient: setup.client,
        authApiService: setup.authService,
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(usernameTextField(), ' nurse.priya ');
    await tester.enterText(passwordTextField(), 'shift-pass-2026');
    await tester.pump();

    await tester.tap(submitButton());
    await tester.pump();

    // Loading state & duplicate submission protection
    expect(find.text('Signing in...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.widget<ElevatedButton>(submitButton()).onPressed, isNull);
    expect(tester.widget<TextField>(usernameTextField()).enabled, isFalse);
    expect(tester.widget<TextField>(passwordTextField()).enabled, isFalse);
    expect(find.text('Live Ward'), findsNothing);

    await tester.tap(submitButton(), warnIfMissed: false);
    await tester.pump();
    expect(loginRequests, 1);

    // Complete real login response
    completer.complete(
      http.Response(
        jsonEncode({
          'ok': true,
          'token': 'jwt-nurse-priya-token',
          'tokenType': 'Bearer',
          'expiresIn': '8h',
          'user': {
            'id': 2,
            'username': 'nurse.priya',
            'fullName': 'Priya Sharma',
            'role': 'nurse',
            'isActive': true,
          },
        }),
        200,
      ),
    );
    await tester.pumpAndSettle();

    expect(capturedPayload, {
      'username': 'nurse.priya',
      'password': 'shift-pass-2026',
    });
    expect(await setup.tokenStorage.getToken(), 'jwt-nurse-priya-token');
    expect(find.text('Live Ward'), findsOneWidget);
    expect(find.text('REST Connected'), findsOneWidget);

    // Verify stored token is immediately usable by ApiClient
    final me = await setup.authService.getCurrentUser();
    expect(me.username, 'nurse.priya');
    expect(meAuthHeader, 'Bearer jwt-nurse-priya-token');
  });

  testWidgets('Invalid credentials (401) shows clinical error, keeps user on Login, and does not store token',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final setup = buildMockAuth(
      MockClient((_) async {
        return http.Response(
          jsonEncode({
            'ok': false,
            'error': {
              'code': 'INVALID_CREDENTIALS',
              'message': 'Invalid username or password',
            },
          }),
          401,
        );
      }),
    );

    await tester.pumpWidget(
      SentinelWardApp(authApiService: setup.authService),
    );
    await tester.pumpAndSettle();

    await tester.enterText(usernameTextField(), 'nurse.priya');
    await tester.enterText(passwordTextField(), 'wrong-pass');
    await tester.pump();

    await tester.tap(submitButton());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('login_auth_error_banner')), findsOneWidget);
    expect(find.text('Invalid username or password.'), findsOneWidget);
    expect(find.text('Live Ward'), findsNothing);
    expect(await setup.tokenStorage.getToken(), isNull);
    expect(tester.widget<ElevatedButton>(submitButton()).onPressed, isNotNull);
  });

  testWidgets('Network failure displays connection error and restores form cleanly',
      (WidgetTester tester) async {
    setPhoneViewport(tester);

    final setup = buildMockAuth(
      MockClient((_) => throw const SocketException('Connection refused')),
    );

    await tester.pumpWidget(
      SentinelWardApp(authApiService: setup.authService),
    );
    await tester.pumpAndSettle();

    await tester.enterText(usernameTextField(), 'nurse.priya');
    await tester.enterText(passwordTextField(), 'shift-pass-2026');
    await tester.pump();

    await tester.tap(submitButton());
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Unable to connect to the monitoring server. Check your network connection.',
      ),
      findsOneWidget,
    );
    expect(find.text('Live Ward'), findsNothing);
    expect(tester.widget<ElevatedButton>(submitButton()).onPressed, isNotNull);

    // Editing username clears auth error banner
    await tester.enterText(usernameTextField(), 'nurse.priya2');
    await tester.pump();
    expect(find.byKey(const Key('login_auth_error_banner')), findsNothing);
  });

  testWidgets('Compact 320x640 phone viewport renders and validates without overflow',
      (WidgetTester tester) async {
    setPhoneViewport(tester, const Size(320, 640));
    await tester.pumpWidget(const SentinelWardApp());
    await tester.pumpAndSettle();

    await tester.ensureVisible(submitButton());
    await tester.tap(submitButton());
    await tester.pump();

    expect(find.text('Username is required.'), findsOneWidget);
    expect(find.text('Password is required.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
