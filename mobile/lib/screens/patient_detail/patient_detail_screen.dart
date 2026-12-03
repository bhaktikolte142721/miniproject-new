import 'package:flutter/material.dart';
import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/api/api_models.dart';
import '../../models/bed_patient.dart';
import '../../models/patient_detail_data.dart';
import '../../models/ward_patient.dart';
import '../../services/api/alerts_api_service.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/patients_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../services/realtime/alarm_controller.dart';
import '../../widgets/sentinel_app_bar.dart';
import '../../widgets/sentinel_primary_button.dart';
import '../../widgets/sentinel_status_indicator.dart';
import '../../widgets/vital_trend_card.dart';

/// Nurse-facing Patient Detail screen displaying patient identity, current HR/SpO₂
/// vitals with established clinical thresholds, alert banner, native trend charts,
/// and recent readings for a selected patient.
class PatientDetailScreen extends StatefulWidget {
  const PatientDetailScreen({
    super.key,
    this.data,
    this.patientId,
    this.patientsApiService,
    this.alertsApiService,
    this.alarmController,
    this.nowProvider,
  });

  final PatientDetailData? data;
  final int? patientId;
  final PatientsApiService? patientsApiService;
  final AlertsApiService? alertsApiService;
  final AlarmController? alarmController;
  final DateTime Function()? nowProvider;

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen> {
  bool _initialized = false;
  bool _isLoading = false;
  ApiException? _error;
  PatientDetailData? _restData;
  PatientDetailData? _fallbackData;
  ApiPatient? _rawPatient;
  List<ApiVitalReading> _rawVitalsHistory = const [];
  List<ApiAlert> _rawAlerts = const [];
  int? _backendPatientId;
  late PatientsApiService _patientsApiService;
  AlertsApiService? _alertsApiService;
  ApiClient? _ownedClient;
  AlarmController? _alarmController;
  bool _alertAcknowledged = false;
  bool _acknowledging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachAlarmController(
      widget.alarmController ?? AlarmScope.maybeOf(context),
    );
    if (_initialized) return;
    _initialized = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    int? resolvedBackendId = widget.patientId ?? widget.data?.backendPatientId;
    if (resolvedBackendId == null) {
      if (args is int) {
        resolvedBackendId = args;
      } else if (args is WardPatient) {
        resolvedBackendId = args.backendId;
      } else if (args is BedPatientItem) {
        resolvedBackendId = args.backendPatientId;
      } else if (args is PatientDetailData) {
        resolvedBackendId = args.backendPatientId;
      }
    }

    if (resolvedBackendId != null) {
      _backendPatientId = resolvedBackendId;
      _isLoading = true;
      if (widget.patientsApiService != null) {
        _patientsApiService = widget.patientsApiService!;
      } else {
        final client = ApiClient(
          config: ApiConfig.fromEnvironment(),
          tokenStorage: SecureTokenStorage(),
        );
        _ownedClient = client;
        _patientsApiService = PatientsApiService(client);
      }
      _alertsApiService = widget.alertsApiService;
      _loadPatientDetail();
    } else {
      _fallbackData = widget.data ?? PatientDetailData.fromRouteArgs(args);
      _isLoading = false;
    }
  }

  @override
  void didUpdateWidget(covariant PatientDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.alarmController != widget.alarmController) {
      _attachAlarmController(
        widget.alarmController ?? AlarmScope.maybeOf(context),
      );
    }
  }

  void _attachAlarmController(AlarmController? next) {
    if (identical(_alarmController, next)) return;
    _alarmController?.removeListener(_onAlarmControllerChanged);
    _alarmController = next;
    _alarmController?.addListener(_onAlarmControllerChanged);
    _syncFromAlarmController();
  }

  void _onAlarmControllerChanged() {
    if (!mounted) return;
    _syncFromAlarmController();
  }

  void _syncFromAlarmController() {
    final controller = _alarmController;
    final patientId = _backendPatientId;
    final rawPatient = _rawPatient;
    if (controller == null || patientId == null || rawPatient == null) {
      return;
    }

    var changed = false;
    var nextHistory = _rawVitalsHistory;
    final liveVital = controller.latestVitalsByPatientId[patientId];
    if (liveVital != null && !nextHistory.any((v) => v.id == liveVital.id)) {
      nextHistory = [liveVital, ...nextHistory];
      changed = true;
    }

    var nextAlerts = _rawAlerts;
    if (controller.hasSyncedInitialAlerts) {
      final controllerAlerts = controller.allAlerts
          .where((a) => a.patientId == patientId)
          .toList();
      if (!_sameAlertStates(controllerAlerts, _rawAlerts)) {
        nextAlerts = controllerAlerts;
        changed = true;
      }
    }

    if (!changed) return;

    final updatedPatient = ApiPatient(
      id: rawPatient.id,
      patientCode: rawPatient.patientCode,
      fullName: rawPatient.fullName,
      ward: rawPatient.ward,
      bedNumber: rawPatient.bedNumber,
      assignedDeviceId: rawPatient.assignedDeviceId,
      assignedDevice: rawPatient.assignedDevice,
      status: rawPatient.status,
      admittedAt: rawPatient.admittedAt,
      dischargedAt: rawPatient.dischargedAt,
      notes: rawPatient.notes,
      activeAlertCount: controller.hasSyncedInitialAlerts
          ? nextAlerts
              .where((a) => a.status == 'active' || a.status == 'acknowledged')
              .length
          : rawPatient.activeAlertCount,
      latestVital: liveVital != null
          ? ApiLatestVital(
              id: liveVital.id,
              heartRate: liveVital.heartRate,
              spo2: liveVital.spo2,
              telemetryStatus: liveVital.telemetryStatus,
              clinicalStatus: liveVital.clinicalStatus,
              recordedAt: liveVital.recordedAt,
            )
          : rawPatient.latestVital,
      createdAt: rawPatient.createdAt,
      updatedAt: rawPatient.updatedAt,
    );

    final mapped = PatientDetailData.fromApiResponse(
      patient: updatedPatient,
      vitalsHistory: nextHistory,
      activeAlerts: nextAlerts,
      now: widget.nowProvider?.call(),
    );

    setState(() {
      _rawPatient = updatedPatient;
      _rawVitalsHistory = nextHistory;
      _rawAlerts = nextAlerts;
      _restData = mapped;
      _alertAcknowledged = mapped.hasPreAcknowledgedAlert;
    });
  }

  static bool _sameAlertStates(List<ApiAlert> a, List<ApiAlert> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].status != b[i].status) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _alarmController?.removeListener(_onAlarmControllerChanged);
    _ownedClient?.close();
    super.dispose();
  }

  Future<void> _loadPatientDetail() async {
    final patientId = _backendPatientId;
    if (patientId == null) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final patient = await _patientsApiService.getPatientById(patientId);
      final vitals = await _patientsApiService.getPatientVitals(
        patientId,
        limit: 100,
      );

      List<ApiAlert> alerts = const [];
      if (_alertsApiService != null) {
        try {
          final page = await _alertsApiService!.listAlerts(
            patientId: patientId,
            limit: 20,
          );
          alerts = page.alerts;
        } on ApiException catch (err) {
          if (err.isUnauthorized) rethrow;
          if (_alarmController != null &&
              _alarmController!.hasSyncedInitialAlerts) {
            alerts = _alarmController!.allAlerts
                .where((a) => a.patientId == patientId)
                .toList();
          }
        }
      } else if (_alarmController != null &&
          _alarmController!.hasSyncedInitialAlerts) {
        alerts = _alarmController!.allAlerts
            .where((a) => a.patientId == patientId)
            .toList();
      }

      var mergedHistory = vitals;
      var effectivePatient = patient;
      final liveVital = _alarmController?.latestVitalsByPatientId[patientId];
      if (liveVital != null && !mergedHistory.any((v) => v.id == liveVital.id)) {
        mergedHistory = [liveVital, ...mergedHistory];
      }

      final mapped = PatientDetailData.fromApiResponse(
        patient: effectivePatient,
        vitalsHistory: mergedHistory,
        activeAlerts: alerts,
        now: widget.nowProvider?.call(),
      );

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = null;
        _rawPatient = effectivePatient;
        _rawVitalsHistory = mergedHistory;
        _rawAlerts = alerts;
        _restData = mapped;
        _alertAcknowledged = mapped.hasPreAcknowledgedAlert;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = err;
        _restData = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = const ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unable to load patient details from the monitoring server.',
        );
        _restData = null;
      });
    }
  }

  String _mapErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Your session has expired or is unauthorized. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'Your account does not have permission to view this patient record.';
      case ApiErrorKind.notFound:
        return 'The requested patient record was not found.';
      case ApiErrorKind.network:
        return 'Unable to reach the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Request timed out while loading patient telemetry.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
      case ApiErrorKind.conflict:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to load patient telemetry right now. Please try again.';
    }
  }

  void _navigateBack() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      navigator.pushReplacementNamed(AppRoutes.liveWard);
    }
  }

  PatientDetailData? get _activePatient =>
      _backendPatientId != null ? _restData : _fallbackData;

  Future<void> _handleAcknowledgePatientAlerts() async {
    if (_acknowledging) return;
    final patientId = _backendPatientId;
    final controller = _alarmController;

    final List<ApiAlert> openActive = (_rawAlerts.isNotEmpty
            ? _rawAlerts
            : (controller?.allAlerts
                    .where((a) => a.patientId == patientId)
                    .toList() ??
                const <ApiAlert>[]))
        .where((a) => a.status.trim().toLowerCase() == 'active')
        .toList();

    if (patientId == null ||
        openActive.isEmpty ||
        (controller == null && _alertsApiService == null)) {
      setState(() => _alertAcknowledged = true);
      return;
    }

    setState(() => _acknowledging = true);
    try {
      final updatedAlerts = List<ApiAlert>.from(_rawAlerts);
      for (final active in openActive) {
        final ApiAlert? updated = controller != null
            ? await controller.acknowledgeAlert(active.id)
            : await _alertsApiService!.acknowledgeAlert(active.id);
        if (updated != null) {
          final idx = updatedAlerts.indexWhere((a) => a.id == updated.id);
          if (idx >= 0) {
            updatedAlerts[idx] = updated;
          } else {
            updatedAlerts.add(updated);
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _acknowledging = false;
        _rawAlerts = updatedAlerts;
        if (controller?.actionError == null) {
          _alertAcknowledged = true;
        }
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _acknowledging = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _acknowledging = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final patient = _activePatient;
    final alarmController =
        _alarmController ?? AlarmScope.maybeOf(context);
    final bool hasUnacknowledgedBadge =
        (alarmController != null && alarmController.hasSyncedInitialAlerts)
            ? alarmController.unhandledActiveCount > 0
            : (patient != null &&
                patient.hasBackendActiveAlert &&
                !_alertAcknowledged);
    final String? appBarSubtitle = (patient?.ward != null &&
            patient!.ward!.trim().isNotEmpty)
        ? patient.ward!.trim()
        : null;

    return Scaffold(
      backgroundColor: AppColors.navyPrimary,
      appBar: SentinelAppBar(
        title: 'Patient Detail',
        subtitle: appBarSubtitle,
        showBrandAccent: false,
        leading: IconButton(
          key: const Key('patient_detail_back_button'),
          tooltip: 'Back',
          constraints: const BoxConstraints(
            minWidth: AppSpacing.minTouchTarget,
            minHeight: AppSpacing.minTouchTarget,
          ),
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: AppColors.textOnNavy,
          ),
          onPressed: _navigateBack,
        ),
        actions: [
          IconButton(
            tooltip: 'View active alerts',
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            onPressed: () =>
                Navigator.of(context).pushReplacementNamed(AppRoutes.alerts),
            icon: Badge(
              isLabelVisible: hasUnacknowledgedBadge,
              backgroundColor: AppColors.mustard,
              textColor: AppColors.navyDark,
              smallSize: 8,
              child: const Icon(
                Icons.notifications_outlined,
                color: AppColors.textOnNavy,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(right: AppSpacing.xs),
            child: CircleAvatar(
              radius: 15,
              backgroundColor: AppColors.creamBackground,
              child: Icon(
                Icons.person_outline_rounded,
                size: 18,
                color: AppColors.navyPrimary,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            const Positioned(
              top: 0,
              right: 0,
              width: 150,
              height: 64,
              child: IgnorePointer(
                child: CustomPaint(painter: _TopRightAccentArcPainter()),
              ),
            ),
            _buildBody(patient),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(PatientDetailData? patient) {
    if (_isLoading) {
      return const _PatientDetailLoadingState();
    }

    if (_error != null) {
      return _PatientDetailErrorState(
        error: _error!,
        message: _mapErrorMessage(_error!),
        onRetry: _loadPatientDetail,
        onBack: _navigateBack,
        onSignInAgain: () =>
            Navigator.of(context).pushReplacementNamed(AppRoutes.login),
      );
    }

    if (patient == null) {
      return _PatientDetailErrorState(
        error: const ApiException(
          kind: ApiErrorKind.notFound,
          message: 'Patient record is unavailable.',
        ),
        message: 'Patient record is unavailable.',
        onRetry: _loadPatientDetail,
        onBack: _navigateBack,
        onSignInAgain: () =>
            Navigator.of(context).pushReplacementNamed(AppRoutes.login),
      );
    }

    final allHrValues = [
      ...patient.hrTrend15Min.map((e) => e.value),
      ...patient.hrTrend1Hour.map((e) => e.value),
    ];
    final bool hasLowHr = allHrValues.any((v) => v < 60);
    final double hrYMin = hasLowHr ? 40 : 60;
    final List<double> hrTicks = hasLowHr
        ? const [140, 120, 100, 80, 60, 40]
        : const [140, 120, 100, 80, 60];

    final allSpo2Values = [
      ...patient.spo2Trend15Min.map((e) => e.value),
      ...patient.spo2Trend1Hour.map((e) => e.value),
    ];
    final bool hasHighSpo2 = allSpo2Values.any((v) => v > 98);
    final double spo2YMax = hasHighSpo2 ? 100 : 98;
    final List<double> spo2Ticks = hasHighSpo2
        ? const [100, 96, 94, 92, 90, 88]
        : const [98, 96, 94, 92, 90, 88];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.md,
        AppSpacing.screenHorizontal,
        AppSpacing.xl,
      ),
      children: [
        _PatientIdentityCard(patient: patient),
        const SizedBox(height: AppSpacing.sm + 2),
        _CurrentVitalsPair(patient: patient),
        if (patient.showAlertBanner) ...[
          const SizedBox(height: AppSpacing.sm + 2),
          _ClinicalAlertCard(
            patient: patient,
            acknowledged: _alertAcknowledged,
            onAcknowledge: _handleAcknowledgePatientAlerts,
            onViewHistory: () => Navigator.of(context).pushNamed(
              AppRoutes.patientHistory,
              arguments: patient,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.sm + 2),
        VitalTrendCard(
          key: const Key('heart_rate_trend_card'),
          title: 'Heart Rate Trend',
          icon: Icons.favorite_rounded,
          points15Min: patient.hrTrend15Min,
          points1Hour: patient.hrTrend1Hour,
          yMin: hrYMin,
          yMax: 140,
          yTicks: hrTicks,
          thresholdValue: 100,
          shadeAboveThreshold: false,
          unitSuffix: 'bpm',
        ),
        const SizedBox(height: AppSpacing.sm + 2),
        VitalTrendCard(
          key: const Key('spo2_trend_card'),
          title: 'SpO₂ Trend',
          icon: Icons.air_outlined,
          points15Min: patient.spo2Trend15Min,
          points1Hour: patient.spo2Trend1Hour,
          yMin: 88,
          yMax: spo2YMax,
          yTicks: spo2Ticks,
          thresholdValue: 92,
          shadeAboveThreshold: false,
          unitSuffix: '',
        ),
        const SizedBox(height: AppSpacing.sm + 2),
        _RecentReadingsCard(readings: patient.recentReadings),
      ],
    );
  }
}

class _PatientDetailLoadingState extends StatelessWidget {
  const _PatientDetailLoadingState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patient_detail_loading_card'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: AppColors.creamBackground,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(
              color: AppColors.borderSubtle,
              width: AppSpacing.borderThin,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  valueColor:
                      AlwaysStoppedAnimation<Color>(AppColors.navyPrimary),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'Loading patient telemetry...',
                textAlign: TextAlign.center,
                style: AppTypography.cardTitle,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Fetching patient details and recent vital readings.',
                textAlign: TextAlign.center,
                style: AppTypography.caption,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PatientDetailErrorState extends StatelessWidget {
  const _PatientDetailErrorState({
    required this.error,
    required this.message,
    required this.onRetry,
    required this.onBack,
    required this.onSignInAgain,
  });

  final ApiException error;
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onBack;
  final VoidCallback onSignInAgain;

  @override
  Widget build(BuildContext context) {
    final bool isNotFound = error.kind == ApiErrorKind.notFound;
    final bool isUnauthorized = error.isUnauthorized;
    final String heading = isNotFound
        ? 'Patient Not Found'
        : (isUnauthorized
            ? 'Session Expired'
            : 'Unable to Load Patient Detail');

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patient_detail_error_card'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: isNotFound
                ? AppColors.creamBackground
                : AppColors.statusCriticalSurface,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(
              color: isNotFound
                  ? AppColors.borderSubtle
                  : AppColors.statusCriticalBorder,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    isNotFound
                        ? Icons.person_search_outlined
                        : Icons.error_outline_rounded,
                    size: 24,
                    color: isNotFound
                        ? AppColors.navyPrimary
                        : AppColors.statusCritical,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      heading,
                      style: AppTypography.sectionTitle.copyWith(
                        color: isNotFound
                            ? AppColors.navyPrimary
                            : AppColors.statusCritical,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                message,
                style: AppTypography.body.copyWith(color: AppColors.textPrimary),
              ),
              const SizedBox(height: AppSpacing.md),
              if (isUnauthorized)
                SentinelPrimaryButton(
                  key: const Key('patient_detail_signin_button'),
                  label: 'Sign In Again',
                  icon: Icons.login_rounded,
                  onPressed: onSignInAgain,
                )
              else if (isNotFound)
                SentinelPrimaryButton(
                  key: const Key('patient_detail_error_back_button'),
                  label: 'Go Back',
                  icon: Icons.arrow_back_rounded,
                  onPressed: onBack,
                )
              else ...[
                SentinelPrimaryButton(
                  key: const Key('patient_detail_retry_button'),
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
                const SizedBox(height: AppSpacing.xs),
                OutlinedButton.icon(
                  key: const Key('patient_detail_error_back_button'),
                  onPressed: onBack,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Go Back'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.navyPrimary,
                    backgroundColor: AppColors.surfaceWhite,
                    side: const BorderSide(color: AppColors.navyPrimary),
                    minimumSize:
                        const Size(double.infinity, AppSpacing.buttonHeight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PatientIdentityCard extends StatelessWidget {
  const _PatientIdentityCard({required this.patient});

  final PatientDetailData patient;

  @override
  Widget build(BuildContext context) {
    final bool isCritical = patient.severity == PatientDetailSeverity.critical;
    final bool isStale = patient.telemetryState == PatientTelemetryState.stale;
    final bool isNoSignal =
        patient.telemetryState == PatientTelemetryState.noRecentSignal;

    final ClinicalStatusLevel severityLevel;
    final String severityText;
    if (isNoSignal) {
      severityLevel = ClinicalStatusLevel.noSignal;
      severityText = 'NO SIGNAL';
    } else if (isCritical) {
      severityLevel = ClinicalStatusLevel.critical;
      severityText = isStale ? 'CRITICAL (LAST RECORDED)' : 'CRITICAL';
    } else if (patient.severity == PatientDetailSeverity.warning || isStale) {
      severityLevel = ClinicalStatusLevel.warning;
      severityText = 'ATTENTION';
    } else {
      severityLevel = ClinicalStatusLevel.normal;
      severityText = 'NORMAL';
    }

    final ClinicalStatusLevel freshnessLevel;
    switch (patient.telemetryState) {
      case PatientTelemetryState.live:
        freshnessLevel = ClinicalStatusLevel.normal;
      case PatientTelemetryState.stale:
        freshnessLevel = ClinicalStatusLevel.warning;
      case PatientTelemetryState.noRecentSignal:
        freshnessLevel = ClinicalStatusLevel.noSignal;
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.creamBackground,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: const Icon(
              Icons.local_hospital_outlined,
              size: 28,
              color: AppColors.navyPrimary,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Container(
            width: 1,
            height: 54,
            color: AppColors.borderDefault,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    Text(
                      patient.patientName,
                      style: AppTypography.screenTitle.copyWith(fontSize: 20),
                    ),
                    SentinelStatusIndicator(
                      level: severityLevel,
                      label: severityText,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs + 2,
                        vertical: AppSpacing.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.borderSubtle,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.bed_outlined,
                            size: 14,
                            color: AppColors.navyPrimary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              '${patient.bedNumber} • ${patient.patientId}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.badge.copyWith(
                                color: AppColors.textCharcoal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SentinelStatusIndicator(
                      level: freshnessLevel,
                      label: patient.telemetryState.label,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  isStale
                      ? '${patient.signalAgeLabel} (not live telemetry)'
                      : patient.signalAgeLabel,
                  style: AppTypography.caption.copyWith(
                    color: isStale
                        ? AppColors.statusWarning
                        : AppColors.textSecondary,
                    fontWeight: isStale ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrentVitalsPair extends StatelessWidget {
  const _CurrentVitalsPair({required this.patient});

  final PatientDetailData patient;

  @override
  Widget build(BuildContext context) {
    final bool isStale = patient.telemetryState == PatientTelemetryState.stale;
    final bool isNoSignal =
        patient.telemetryState == PatientTelemetryState.noRecentSignal;

    final String hrValue = isNoSignal || patient.heartRateBpm == null
        ? '--'
        : '${patient.heartRateBpm} bpm';
    final String spo2Value = isNoSignal || patient.spo2Percent == null
        ? '--'
        : '${patient.spo2Percent} %';

    final Color hrColor;
    if (isNoSignal) {
      hrColor = AppColors.creamBackground.withValues(alpha: 0.65);
    } else if (patient.isHeartRateCritical) {
      hrColor = AppColors.statusCriticalBorder;
    } else if (isStale) {
      hrColor = AppColors.mustard;
    } else {
      hrColor = AppColors.statusNormalBorder;
    }

    final Color spo2Color;
    if (isNoSignal) {
      spo2Color = AppColors.creamBackground.withValues(alpha: 0.65);
    } else if (patient.isSpo2Critical) {
      spo2Color = AppColors.statusCriticalBorder;
    } else if (isStale) {
      spo2Color = AppColors.mustard;
    } else {
      spo2Color = AppColors.statusNormalBorder;
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _VitalHeroCard(
              key: const Key('current_hr_card'),
              icon: Icons.monitor_heart_outlined,
              title: 'Heart Rate',
              valueText: hrValue,
              valueColor: hrColor,
              rangeText: 'Normal range: 50 – 100 bpm',
              staleCaption: isStale ? 'Latest recorded (not live)' : null,
            ),
          ),
          const SizedBox(width: AppSpacing.xs + 2),
          Expanded(
            child: _VitalHeroCard(
              key: const Key('current_spo2_card'),
              icon: Icons.air_outlined,
              title: 'SpO₂',
              valueText: spo2Value,
              valueColor: spo2Color,
              rangeText: 'Safe level: ≥92%',
              staleCaption: isStale ? 'Latest recorded (not live)' : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _VitalHeroCard extends StatelessWidget {
  const _VitalHeroCard({
    required this.icon,
    required this.title,
    required this.valueText,
    required this.valueColor,
    required this.rangeText,
    this.staleCaption,
    super.key,
  });

  final IconData icon;
  final String title;
  final String valueText;
  final Color valueColor;
  final String rangeText;
  final String? staleCaption;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: AppColors.navyDark.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: AppColors.creamBackground.withValues(alpha: 0.28),
          width: AppSpacing.borderThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: AppColors.mustard),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.cardTitle.copyWith(
                    color: AppColors.surfaceWhite,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              valueText,
              style: AppTypography.vitalValue.copyWith(
                fontSize: 28,
                color: valueColor,
              ),
            ),
          ),
          if (staleCaption != null) ...[
            const SizedBox(height: 2),
            Text(
              staleCaption!,
              textAlign: TextAlign.center,
              style: AppTypography.caption.copyWith(
                color: AppColors.mustard,
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xs + 2),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xs,
              vertical: AppSpacing.xxs + 1,
            ),
            decoration: BoxDecoration(
              color: AppColors.creamBackground.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                rangeText,
                style: AppTypography.badge.copyWith(
                  color: AppColors.textCharcoal,
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClinicalAlertCard extends StatelessWidget {
  const _ClinicalAlertCard({
    required this.patient,
    required this.acknowledged,
    required this.onAcknowledge,
    required this.onViewHistory,
  });

  final PatientDetailData patient;
  final bool acknowledged;
  final VoidCallback onAcknowledge;
  final VoidCallback onViewHistory;

  @override
  Widget build(BuildContext context) {
    final bool isCritical = patient.severity == PatientDetailSeverity.critical;
    final bool isStale = patient.telemetryState == PatientTelemetryState.stale;
    final bool isNoSignal =
        patient.telemetryState == PatientTelemetryState.noRecentSignal;
    final bool showAckButton = patient.hasBackendActiveAlert;

    final String heading;
    if (isNoSignal) {
      heading = 'No recent telemetry signal';
    } else if (isCritical && isStale) {
      heading = acknowledged
          ? 'Critical vital acknowledged (stale)'
          : 'Critical vital (last recorded — stale)';
    } else if (isCritical) {
      heading = acknowledged
          ? 'Critical vital acknowledged'
          : 'Critical vital detected';
    } else {
      heading = 'Stale telemetry warning';
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.mustardSoft,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: isCritical
              ? AppColors.statusCriticalBorder
              : AppColors.statusWarningBorder,
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isNoSignal
                    ? Icons.portable_wifi_off_rounded
                    : Icons.warning_rounded,
                size: 32,
                color: isCritical
                    ? AppColors.statusCritical
                    : AppColors.statusWarning,
              ),
              const SizedBox(width: AppSpacing.sm),
              Container(
                width: 1,
                height: 46,
                color: AppColors.borderDefault,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(heading, style: AppTypography.sectionTitle),
                    const SizedBox(height: 4),
                    for (final reason in patient.alertReasons)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          '• $reason',
                          style: AppTypography.body.copyWith(
                            fontSize: 13,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, constraints) {
              final ackButton = SentinelPrimaryButton(
                key: const Key('acknowledge_alert_button'),
                label: acknowledged ? 'Acknowledged' : 'Acknowledge Alert',
                icon: Icons.check_rounded,
                onPressed: acknowledged ? null : onAcknowledge,
              );

              final historyButton = OutlinedButton.icon(
                key: const Key('view_history_button'),
                onPressed: onViewHistory,
                icon: const Icon(Icons.history_rounded, size: 18),
                label: const Text(
                  'View History',
                  overflow: TextOverflow.ellipsis,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.navyPrimary,
                  backgroundColor: AppColors.surfaceWhite,
                  side: const BorderSide(color: AppColors.navyPrimary),
                  minimumSize:
                      const Size(double.infinity, AppSpacing.buttonHeight),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                ),
              );

              if (!showAckButton) {
                return historyButton;
              }

              if (constraints.maxWidth < 300) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ackButton,
                    const SizedBox(height: AppSpacing.xs),
                    historyButton,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: ackButton),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: historyButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RecentReadingsCard extends StatelessWidget {
  const _RecentReadingsCard({required this.readings});

  final List<VitalReadingEntry> readings;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.creamBackground,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.assignment_outlined,
                size: 20,
                color: AppColors.navyPrimary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Recent Readings',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.sectionTitle,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (readings.isEmpty)
            Text(
              'No vital readings recorded yet.',
              style: AppTypography.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            )
          else
            for (var i = 0; i < readings.length; i++) ...[
              _ReadingRow(entry: readings[i]),
              if (i < readings.length - 1) const Divider(height: 1),
            ],
        ],
      ),
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow({required this.entry});

  final VitalReadingEntry entry;

  @override
  Widget build(BuildContext context) {
    final bool isCritical = entry.severity == PatientDetailSeverity.critical;

    final ClinicalStatusLevel level;
    switch (entry.severity) {
      case PatientDetailSeverity.critical:
        level = ClinicalStatusLevel.critical;
      case PatientDetailSeverity.warning:
        level = ClinicalStatusLevel.warning;
      case PatientDetailSeverity.normal:
        level = ClinicalStatusLevel.normal;
      case PatientDetailSeverity.noSignal:
        level = ClinicalStatusLevel.noSignal;
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: isCritical ? AppColors.statusCriticalSurface : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xxs,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.access_time_rounded,
                size: 14,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 4),
              Text(
                entry.timeLabel,
                style: AppTypography.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          Text(
            entry.heartRateBpm != null ? '${entry.heartRateBpm} bpm' : '--',
            style: AppTypography.bodyStrong,
          ),
          Text(
            entry.spo2Percent != null ? '${entry.spo2Percent}%' : '--',
            style: AppTypography.bodyStrong,
          ),
          SentinelStatusIndicator(
            level: level,
            label: entry.severity.label,
            compact: true,
          ),
        ],
      ),
    );
  }
}

class _TopRightAccentArcPainter extends CustomPainter {
  const _TopRightAccentArcPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.mustard
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..cubicTo(
        size.width * 0.72,
        size.height * 0.65,
        size.width * 0.35,
        size.height * 0.45,
        0,
        size.height * 0.38,
      )
      ..cubicTo(
        size.width * 0.42,
        size.height * 0.32,
        size.width * 0.78,
        size.height * 0.18,
        size.width,
        0,
      )
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
