import 'package:flutter/material.dart';
import '../../models/api/api_models.dart';
import '../../screens/activity/nurse_activity_screen.dart';
import '../../screens/alerts/alerts_screen.dart';
import '../../screens/live_ward/live_ward_screen.dart';
import '../../screens/login/login_screen.dart';
import '../../screens/patient_detail/patient_detail_screen.dart';
import '../../screens/patient_history/patient_history_screen.dart';
import '../../screens/patients_beds/patients_beds_screen.dart';
import '../../services/api/activity_api_service.dart';
import '../../services/api/alerts_api_service.dart';
import '../../services/api/auth_api_service.dart';
import '../../services/api/patients_api_service.dart';
import '../../services/api/vitals_api_service.dart';
import '../../services/realtime/alarm_controller.dart';
import 'app_routes.dart';

/// Centralized route generator with authentication gating for SENTINEL-Ward.
abstract final class AppRouter {
  static const Set<String> protectedRoutes = <String>{
    AppRoutes.liveWard,
    AppRoutes.patientsBeds,
    AppRoutes.patientDetail,
    AppRoutes.patientHistory,
    AppRoutes.alerts,
    AppRoutes.nurseActivity,
  };

  static bool isProtectedRoute(String routeName) =>
      protectedRoutes.contains(routeName);

  static Route<dynamic> onGenerateRoute(
    RouteSettings settings, {
    bool isAuthenticated = false,
    AuthApiService? authApiService,
    PatientsApiService? patientsApiService,
    VitalsApiService? vitalsApiService,
    AlertsApiService? alertsApiService,
    ActivityApiService? activityApiService,
    AlarmController? alarmController,
    ValueChanged<LoginResponse>? onAuthenticated,
    VoidCallback? onLoginRequested,
    VoidCallback? onLoggedOut,
  }) {
    final String requestedRoute = settings.name ?? AppRoutes.login;
    final String effectiveRoute;

    if (requestedRoute == AppRoutes.root) {
      effectiveRoute = isAuthenticated ? AppRoutes.liveWard : AppRoutes.login;
    } else if (!isAuthenticated && requestedRoute != AppRoutes.login) {
      // Unauthenticated requests for protected or unknown routes always resolve
      // to the Login screen.
      effectiveRoute = AppRoutes.login;
    } else {
      effectiveRoute = requestedRoute;
    }

    final RouteSettings resolvedSettings = effectiveRoute == settings.name
        ? settings
        : RouteSettings(
            name: effectiveRoute,
            arguments:
                effectiveRoute == AppRoutes.login ? null : settings.arguments,
          );

    switch (effectiveRoute) {
      case AppRoutes.login:
        onLoginRequested?.call();
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => LoginScreen(
            authApiService: authApiService,
            onAuthenticated: onAuthenticated,
          ),
        );
      case AppRoutes.liveWard:
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => LiveWardScreen(
            patientsApiService: patientsApiService,
            vitalsApiService: vitalsApiService,
            authApiService: authApiService,
            alarmController: alarmController,
            onLoggedOut: onLoggedOut,
          ),
        );
      case AppRoutes.patientsBeds:
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => PatientsBedsScreen(
            patientsApiService: patientsApiService,
            vitalsApiService: vitalsApiService,
            authApiService: authApiService,
            alarmController: alarmController,
            onLoggedOut: onLoggedOut,
          ),
        );
      case AppRoutes.patientDetail:
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => PatientDetailScreen(
            patientsApiService: patientsApiService,
            alertsApiService: alertsApiService,
            alarmController: alarmController,
          ),
        );
      case AppRoutes.patientHistory:
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => PatientHistoryScreen(
            patientsApiService: patientsApiService,
            alertsApiService: alertsApiService,
          ),
        );
      case AppRoutes.alerts:
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => AlertsScreen(
            alertsApiService: alertsApiService,
            authApiService: authApiService,
            alarmController: alarmController,
            onLoggedOut: onLoggedOut,
          ),
        );
      case AppRoutes.nurseActivity:
        return MaterialPageRoute<void>(
          settings: resolvedSettings,
          builder: (_) => NurseActivityScreen(
            activityApiService: activityApiService,
            authApiService: authApiService,
            alarmController: alarmController,
            onLoggedOut: onLoggedOut,
          ),
        );
      default:
        return MaterialPageRoute<void>(
          settings: RouteSettings(
            name: isAuthenticated ? AppRoutes.liveWard : AppRoutes.login,
          ),
          builder: (_) => isAuthenticated
              ? LiveWardScreen(
                  patientsApiService: patientsApiService,
                  vitalsApiService: vitalsApiService,
                  authApiService: authApiService,
                  alarmController: alarmController,
                  onLoggedOut: onLoggedOut,
                )
              : LoginScreen(
                  authApiService: authApiService,
                  onAuthenticated: onAuthenticated,
                ),
        );
    }
  }
}
