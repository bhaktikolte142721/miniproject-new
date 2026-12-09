import 'dart:async';

import 'package:flutter/material.dart';

import 'core/config/api_config.dart';
import 'core/routing/app_router.dart';
import 'core/routing/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'models/api/api_models.dart';
import 'services/api/activity_api_service.dart';
import 'services/api/alerts_api_service.dart';
import 'services/api/api_client.dart';
import 'services/api/auth_api_service.dart';
import 'services/api/patients_api_service.dart';
import 'services/api/token_storage.dart';
import 'services/api/vitals_api_service.dart';
import 'services/realtime/alarm_controller.dart';
import 'services/realtime/push_alarm_registration.dart';
import 'services/realtime/realtime_client.dart';
import 'widgets/global_alarm_banner.dart';

void main() {
  runApp(const SentinelWardApp());
}

class SentinelWardApp extends StatefulWidget {
  const SentinelWardApp({
    super.key,
    this.initialRoute = AppRoutes.login,
    this.initialUser,
    this.apiClient,
    this.authApiService,
    this.patientsApiService,
    this.vitalsApiService,
    this.alertsApiService,
    this.activityApiService,
    this.realtimeClient,
    this.alarmController,
    this.enableRealtime,
  });

  final String initialRoute;
  final ApiUser? initialUser;
  final ApiClient? apiClient;
  final AuthApiService? authApiService;
  final PatientsApiService? patientsApiService;
  final VitalsApiService? vitalsApiService;
  final AlertsApiService? alertsApiService;
  final ActivityApiService? activityApiService;
  final RealtimeClient? realtimeClient;
  final AlarmController? alarmController;
  final bool? enableRealtime;

  @override
  State<SentinelWardApp> createState() => _SentinelWardAppState();
}

class _SentinelWardAppState extends State<SentinelWardApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final ValueNotifier<ApiUser?> _currentUser = ValueNotifier<ApiUser?>(
    widget.initialUser,
  );
  ApiClient? _ownedClient;
  RealtimeClient? _ownedRealtimeClient;
  AlarmController? _ownedAlarmController;
  late final AuthApiService _authApiService;
  late final PatientsApiService _patientsApiService;
  late final VitalsApiService _vitalsApiService;
  late final AlertsApiService _alertsApiService;
  late final ActivityApiService _activityApiService;
  late final AlarmController _alarmController;
  PushAlarmRegistration? _pushAlarms;
  late final bool _realtimeEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final bool isWidgetTest = WidgetsBinding.instance.runtimeType
        .toString()
        .contains('Test');
    _realtimeEnabled =
        widget.enableRealtime ??
        (widget.realtimeClient != null ||
            widget.alarmController != null ||
            !isWidgetTest);

    final ApiConfig apiConfig =
        widget.apiClient?.config ?? ApiConfig.fromEnvironment();
    final TokenStorage tokenStorage =
        widget.apiClient?.tokenStorage ?? SecureTokenStorage();

    final ApiClient sharedClient =
        widget.apiClient ??
        ApiClient(
          config: apiConfig,
          tokenStorage: tokenStorage,
          onUnauthorized: _handleUnauthorized,
        );
    if (widget.apiClient == null) {
      _ownedClient = sharedClient;
    }
    if (!isWidgetTest) {
      _pushAlarms = PushAlarmRegistration(sharedClient);
      if (widget.initialUser != null) {
        unawaited(_pushAlarms?.sync(mayRequestPermission: false));
      }
    }

    _authApiService =
        widget.authApiService ??
        AuthApiService(client: sharedClient, tokenStorage: tokenStorage);
    _patientsApiService =
        widget.patientsApiService ?? PatientsApiService(sharedClient);
    _vitalsApiService =
        widget.vitalsApiService ?? VitalsApiService(sharedClient);
    _alertsApiService =
        widget.alertsApiService ?? AlertsApiService(sharedClient);
    _activityApiService =
        widget.activityApiService ?? ActivityApiService(sharedClient);

    final RealtimeClient realtimeClient =
        widget.realtimeClient ??
        RealtimeClient(config: apiConfig, tokenStorage: tokenStorage);
    if (widget.realtimeClient == null) {
      _ownedRealtimeClient = realtimeClient;
    }

    _alarmController =
        widget.alarmController ??
        AlarmController(
          alertsApiService: _alertsApiService,
          realtimeClient: realtimeClient,
        );
    if (widget.alarmController == null) {
      _ownedAlarmController = _alarmController;
    }

    if (_realtimeEnabled && widget.initialUser != null) {
      _alarmController.startSession();
    }
  }

  void _handleUnauthorized() {
    if (!mounted || _currentUser.value == null) return;
    _currentUser.value = null;
    if (_realtimeEnabled) {
      unawaited(_alarmController.stopSession());
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _currentUser.value != null) return;
      final navigator = _navigatorKey.currentState;
      if (navigator != null) {
        unawaited(
          navigator.pushNamedAndRemoveUntil<void>(
            AppRoutes.login,
            (route) => false,
          ),
        );
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _currentUser.value != null) {
      unawaited(_pushAlarms?.sync(mayRequestPermission: false));
    }
    if (state == AppLifecycleState.resumed &&
        _realtimeEnabled &&
        _currentUser.value != null) {
      _alarmController.ensureRealtimeConnected();
      _alarmController.syncInitialAlerts();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ownedAlarmController?.dispose();
    _pushAlarms?.dispose();
    _ownedRealtimeClient?.dispose();
    _ownedClient?.close();
    _currentUser.dispose();
    super.dispose();
  }

  Route<dynamic> _buildRoute(RouteSettings settings) {
    return AppRouter.onGenerateRoute(
      settings,
      isAuthenticated: _currentUser.value != null,
      authApiService: _authApiService,
      patientsApiService: _patientsApiService,
      vitalsApiService: _vitalsApiService,
      alertsApiService: _alertsApiService,
      activityApiService: _activityApiService,
      alarmController: _realtimeEnabled ? _alarmController : null,
      onAuthenticated: (response) {
        _currentUser.value = response.user;
        unawaited(_pushAlarms?.sync(mayRequestPermission: true));
        if (_realtimeEnabled) {
          _alarmController.startSession();
        }
      },
      onLoginRequested: () {
        if (_currentUser.value == null) return;
        _currentUser.value = null;
        if (_realtimeEnabled) {
          _alarmController.stopSession();
        }
      },
      onLoggedOut: () {
        _currentUser.value = null;
        if (_realtimeEnabled) {
          _alarmController.stopSession();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlarmScope(
      controller: _alarmController,
      child: MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'SENTINEL-Ward',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        initialRoute: widget.initialRoute,
        onGenerateInitialRoutes: (String initialRouteName) {
          final String requestedRoute =
              (initialRouteName == Navigator.defaultRouteName ||
                  initialRouteName.trim().isEmpty)
              ? widget.initialRoute
              : initialRouteName;
          return <Route<dynamic>>[
            _buildRoute(RouteSettings(name: requestedRoute)),
          ];
        },
        onGenerateRoute: _buildRoute,
        builder: (context, child) {
          if (!_realtimeEnabled || child == null) {
            return child ?? const SizedBox.shrink();
          }
          return ValueListenableBuilder<ApiUser?>(
            valueListenable: _currentUser,
            builder: (context, user, _) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (user != null)
                    GlobalAlarmBanner(
                      controller: _alarmController,
                      onViewPatient: (patientId) {
                        _navigatorKey.currentState?.pushNamed(
                          AppRoutes.patientDetail,
                          arguments: patientId,
                        );
                      },
                      onOpenAlerts: () {
                        _navigatorKey.currentState?.pushReplacementNamed(
                          AppRoutes.alerts,
                        );
                      },
                    )
                  else
                    const SizedBox.shrink(),
                  Expanded(child: child),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
