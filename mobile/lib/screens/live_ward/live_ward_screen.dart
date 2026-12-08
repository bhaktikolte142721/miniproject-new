import 'package:flutter/material.dart';

import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/api/api_models.dart';
import '../../models/realtime/realtime_event.dart';
import '../../models/ward_patient.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/auth_api_service.dart';
import '../../services/api/patients_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../services/api/vitals_api_service.dart';
import '../../services/realtime/alarm_controller.dart';
import '../../widgets/patient_monitoring_card.dart';
import '../../widgets/sentinel_app_bar.dart';
import '../../widgets/sentinel_bottom_nav.dart';
import '../../widgets/sentinel_logout_action.dart';
import '../../widgets/sentinel_primary_button.dart';
import '../../widgets/sentinel_status_indicator.dart';

/// Primary nurse operational screen backed by existing SENTINEL-Ward REST APIs
/// (`GET /api/patients` and `GET /api/vitals`).
class LiveWardScreen extends StatefulWidget {
  const LiveWardScreen({
    super.key,
    this.patientsApiService,
    this.vitalsApiService,
    this.authApiService,
    this.alarmController,
    this.onLoggedOut,
    this.nowProvider,
  });

  final PatientsApiService? patientsApiService;
  final VitalsApiService? vitalsApiService;
  final AuthApiService? authApiService;
  final AlarmController? alarmController;
  final VoidCallback? onLoggedOut;
  final DateTime Function()? nowProvider;

  @override
  State<LiveWardScreen> createState() => _LiveWardScreenState();
}

class _LiveWardScreenState extends State<LiveWardScreen> {
  static const int _pageSize = 100;
  static const int _maxOffset = 2000;

  late final PatientsApiService _patientsApiService;
  late final VitalsApiService _vitalsApiService;
  AuthApiService? _authApiService;
  ApiClient? _ownedClient;

  bool _isLoading = true;
  ApiException? _error;
  List<ApiPatient> _rawPatients = const [];
  Map<int, ApiVitalReading> _restLatestVitalsByPatientId = const {};
  List<WardPatient> _patients = const [];
  AlarmController? _alarmController;
  Map<int, ApiVitalReading> _lastAppliedLiveVitals = const {};
  int? _lastObservedAlertCount;
  RealtimeConnectionStatus? _lastObservedConnectionStatus;
  WardSummary _summary = const WardSummary(
    wardName: 'Ward Monitoring',
    totalPatients: 0,
    criticalCount: 0,
    attentionCount: 0,
    connectionLabel: 'REST Connecting',
  );

  @override
  void initState() {
    super.initState();
    if (widget.patientsApiService != null && widget.vitalsApiService != null) {
      _patientsApiService = widget.patientsApiService!;
      _vitalsApiService = widget.vitalsApiService!;
      _authApiService = widget.authApiService;
    } else {
      final tokenStorage = SecureTokenStorage();
      final client = ApiClient(
        config: ApiConfig.fromEnvironment(),
        tokenStorage: tokenStorage,
      );
      _ownedClient = client;
      _patientsApiService =
          widget.patientsApiService ?? PatientsApiService(client);
      _vitalsApiService = widget.vitalsApiService ?? VitalsApiService(client);
      _authApiService = widget.authApiService ??
          AuthApiService(client: client, tokenStorage: tokenStorage);
    }

    _loadWardData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachAlarmController(widget.alarmController ?? AlarmScope.maybeOf(context));
  }

  @override
  void didUpdateWidget(covariant LiveWardScreen oldWidget) {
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
    _applyLiveVitalsIfNeeded();
  }

  ({String label, ClinicalStatusLevel level}) _resolveLiveConnectionState() {
    final controller = _alarmController;
    if (controller == null) {
      return (label: 'REST Connected', level: ClinicalStatusLevel.normal);
    }
    switch (controller.connectionStatus) {
      case RealtimeConnectionStatus.connected:
        return (
          label: 'Live Stream Connected',
          level: ClinicalStatusLevel.normal,
        );
      case RealtimeConnectionStatus.reconnecting:
        return (
          label: 'Stream Lost — Reconnecting',
          level: ClinicalStatusLevel.warning,
        );
      case RealtimeConnectionStatus.disconnected:
        if (controller.hasEverConnectedStream) {
          return (
            label: 'Live Stream Disconnected',
            level: ClinicalStatusLevel.critical,
          );
        }
        return (label: 'REST Connected', level: ClinicalStatusLevel.normal);
      case RealtimeConnectionStatus.connecting:
        return (label: 'REST Connected', level: ClinicalStatusLevel.normal);
    }
  }

  void _onAlarmControllerChanged() {
    if (!mounted) return;
    final didRebuild = _applyLiveVitalsIfNeeded();
    final controller = _alarmController;
    final int? nextBadgeCount =
        (controller != null && controller.hasSyncedInitialAlerts)
            ? controller.unhandledActiveCount
            : null;
    final nextConnectionStatus = controller?.connectionStatus;
    if (!didRebuild &&
        (nextBadgeCount != _lastObservedAlertCount ||
            nextConnectionStatus != _lastObservedConnectionStatus)) {
      setState(() {
        _lastObservedAlertCount = nextBadgeCount;
        _lastObservedConnectionStatus = nextConnectionStatus;
        if (_rawPatients.isNotEmpty && !_isLoading && _error == null) {
          _summary = WardSummary.fromPatients(
            _patients,
            connectionLabel: _resolveLiveConnectionState().label,
          );
        }
      });
    }
  }

  bool _applyLiveVitalsIfNeeded() {
    final controller = _alarmController;
    if (controller == null || _rawPatients.isEmpty || _isLoading || _error != null) {
      return false;
    }
    final liveVitals = controller.latestVitalsByPatientId;
    if (_mapsMatchByVitalIdAndTime(_lastAppliedLiveVitals, liveVitals)) {
      return false;
    }
    _lastAppliedLiveVitals = Map<int, ApiVitalReading>.from(liveVitals);
    final merged = <int, ApiVitalReading>{
      ..._restLatestVitalsByPatientId,
    };
    for (final entry in liveVitals.entries) {
      final existing = merged[entry.key];
      if (existing == null || _isNewerVital(entry.value, existing)) {
        merged[entry.key] = entry.value;
      }
    }
    final now = widget.nowProvider?.call() ?? DateTime.now();
    final mapped = _rawPatients
        .map(
          (patient) => WardPatient.fromApiPatient(
            patient,
            fallbackVital: merged[patient.id],
            now: now,
          ),
        )
        .toList();
    setState(() {
      _lastObservedAlertCount = controller.hasSyncedInitialAlerts
          ? controller.unhandledActiveCount
          : null;
      _lastObservedConnectionStatus = controller.connectionStatus;
      _patients = mapped;
      _summary = WardSummary.fromPatients(
        mapped,
        connectionLabel: _resolveLiveConnectionState().label,
      );
    });
    return true;
  }

  static bool _isNewerVital(ApiVitalReading candidate, ApiVitalReading current) {
    final candidateTime = candidate.recordedAt?.toUtc();
    final currentTime = current.recordedAt?.toUtc();
    if (candidateTime == null && currentTime == null) {
      return candidate.id >= current.id;
    }
    if (currentTime == null) return true;
    if (candidateTime == null) return false;
    if (candidateTime.isAfter(currentTime)) return true;
    if (candidateTime.isBefore(currentTime)) return false;
    return candidate.id >= current.id;
  }

  static bool _mapsMatchByVitalIdAndTime(
    Map<int, ApiVitalReading> a,
    Map<int, ApiVitalReading> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      final other = b[entry.key];
      if (other == null) return false;
      if (other.id != entry.value.id ||
          other.recordedAt != entry.value.recordedAt) {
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

  Future<void> _loadWardData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final allPatients = <ApiPatient>[];
      var offset = 0;

      while (offset < _maxOffset) {
        final page = await _patientsApiService.listPatients(
          status: 'active',
          limit: _pageSize,
          offset: offset,
        );
        allPatients.addAll(page.patients);

        if (page.patients.length < page.pagination.limit ||
            page.patients.isEmpty) {
          break;
        }
        offset += page.patients.length;
      }

      final Map<int, ApiVitalReading> latestByPatientId = {};
      if (allPatients.isNotEmpty) {
        final vitalsPage = await _vitalsApiService.listVitals(limit: 200);
        for (final reading in vitalsPage.vitals) {
          final existing = latestByPatientId[reading.patientId];
          if (existing == null) {
            latestByPatientId[reading.patientId] = reading;
          } else {
            final existingTime = existing.recordedAt;
            final candidateTime = reading.recordedAt;
            if (existingTime == null ||
                (candidateTime != null && candidateTime.isAfter(existingTime))) {
              latestByPatientId[reading.patientId] = reading;
            }
          }
        }
      }

      final now = widget.nowProvider?.call() ?? DateTime.now();
      final liveVitals =
          _alarmController?.latestVitalsByPatientId ?? const <int, ApiVitalReading>{};
      final mergedVitals = <int, ApiVitalReading>{...latestByPatientId};
      for (final entry in liveVitals.entries) {
        final existing = mergedVitals[entry.key];
        if (existing == null || _isNewerVital(entry.value, existing)) {
          mergedVitals[entry.key] = entry.value;
        }
      }
      final mapped = allPatients
          .map(
            (patient) => WardPatient.fromApiPatient(
              patient,
              fallbackVital: mergedVitals[patient.id],
              now: now,
            ),
          )
          .toList();

      if (!mounted) return;
      final liveConn = _resolveLiveConnectionState();
      setState(() {
        _isLoading = false;
        _error = null;
        _rawPatients = allPatients;
        _restLatestVitalsByPatientId = latestByPatientId;
        _lastAppliedLiveVitals = Map<int, ApiVitalReading>.from(liveVitals);
        _lastObservedConnectionStatus = _alarmController?.connectionStatus;
        _patients = mapped;
        _summary = WardSummary.fromPatients(
          mapped,
          connectionLabel: liveConn.label,
        );
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = err;
        _patients = const [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = const ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unable to load ward telemetry from the monitoring server.',
        );
        _patients = const [];
      });
    }
  }

  String _mapErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Your session has expired or is unauthorized. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'Your account does not have permission to view ward monitoring.';
      case ApiErrorKind.notFound:
        return 'Monitoring endpoint or ward resource was not found.';
      case ApiErrorKind.network:
        return 'Unable to reach the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Request timed out while loading ward patients.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
      case ApiErrorKind.conflict:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to load ward patient data right now. Please try again.';
    }
  }

  void _handleTabSelected(BuildContext context, SentinelNavTab tab) {
    switch (tab) {
      case SentinelNavTab.liveWard:
        return;
      case SentinelNavTab.patientsBeds:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientsBeds);
      case SentinelNavTab.alerts:
        Navigator.of(context).pushReplacementNamed(AppRoutes.alerts);
      case SentinelNavTab.patientHistory:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientHistory);
      case SentinelNavTab.nurseActivity:
        Navigator.of(context).pushReplacementNamed(AppRoutes.nurseActivity);
    }
  }

  void _openPatientDetail(BuildContext context, WardPatient patient) {
    Navigator.of(context).pushNamed(
      AppRoutes.patientDetail,
      arguments: patient,
    );
  }

  @override
  Widget build(BuildContext context) {
    final alarmController =
        _alarmController ?? AlarmScope.maybeOf(context);
    final int activeBadgeCount =
        (alarmController != null && alarmController.hasSyncedInitialAlerts)
            ? alarmController.unhandledActiveCount
            : _summary.criticalCount;

    final String appBarSubtitle = _isLoading
        ? 'Loading active ward patients...'
        : '${_summary.wardName} • Clinical monitoring';

    return Scaffold(
      appBar: SentinelAppBar(
        title: 'Live Ward',
        subtitle: appBarSubtitle,
        actions: [
          SentinelLogoutButton(
            authApiService: _authApiService,
            onLoggedOut: widget.onLoggedOut,
          ),
          IconButton(
            tooltip: 'View active alerts',
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            onPressed: () =>
                Navigator.of(context).pushReplacementNamed(AppRoutes.alerts),
            icon: Badge(
              isLabelVisible: activeBadgeCount > 0,
              backgroundColor: AppColors.statusCritical,
              textColor: AppColors.surfaceWhite,
              label: Text('$activeBadgeCount'),
              child: const Icon(
                Icons.notifications_outlined,
                color: AppColors.textOnNavy,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: CustomScrollView(
          key: const Key('live_ward_scroll_view'),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                AppSpacing.md,
                AppSpacing.screenHorizontal,
                _isLoading || _error != null || _patients.isEmpty
                    ? AppSpacing.md
                    : 0,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _WardConnectionBanner(
                      wardName: _summary.wardName,
                      connectionLabel: _isLoading
                          ? 'Syncing REST...'
                          : (_error != null
                              ? 'REST Error'
                              : _resolveLiveConnectionState().label),
                      statusLevel: _error != null
                          ? ClinicalStatusLevel.critical
                          : (_isLoading
                              ? ClinicalStatusLevel.warning
                              : _resolveLiveConnectionState().level),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_isLoading)
                      const _WardLoadingCard()
                    else if (_error != null)
                      _WardErrorCard(
                        message: _mapErrorMessage(_error!),
                        isUnauthorized: _error!.isUnauthorized,
                        onRetry: _loadWardData,
                        onSignInAgain: () => Navigator.of(context)
                            .pushReplacementNamed(AppRoutes.login),
                      )
                    else ...[
                      _WardSummaryGrid(summary: _summary),
                      const SizedBox(height: AppSpacing.lg),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_summary.wardName} — Patient Monitoring',
                              style: AppTypography.sectionTitle,
                            ),
                          ),
                          Text(
                            '${_patients.length} shown',
                            style: AppTypography.caption,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs + 2),
                      if (_patients.isEmpty) const _WardEmptyCard(),
                    ],
                  ],
                ),
              ),
            ),
            if (!_isLoading && _error == null && _patients.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.screenHorizontal,
                  0,
                  AppSpacing.screenHorizontal,
                  AppSpacing.md,
                ),
                sliver: SliverList.builder(
                  itemCount: _patients.length,
                  addAutomaticKeepAlives: false,
                  itemBuilder: (context, index) {
                    final patient = _patients[index];
                    final isLast = index == _patients.length - 1;
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: isLast ? 0 : AppSpacing.sm,
                      ),
                      child: PatientMonitoringCard(
                        key: ValueKey<String>('patient_card_${patient.id}'),
                        patient: patient,
                        onTap: () => _openPatientDetail(context, patient),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SentinelBottomNav(
        currentTab: SentinelNavTab.liveWard,
        activeAlertCount: activeBadgeCount,
        onTabSelected: (tab) => _handleTabSelected(context, tab),
      ),
    );
  }
}

class _WardConnectionBanner extends StatelessWidget {
  const _WardConnectionBanner({
    required this.wardName,
    required this.connectionLabel,
    required this.statusLevel,
  });

  final String wardName;
  final String connectionLabel;
  final ClinicalStatusLevel statusLevel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          SentinelStatusIndicator(
            level: statusLevel,
            label: connectionLabel,
            compact: true,
          ),
          Text(
            '$wardName Telemetry',
            style: AppTypography.caption.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _WardLoadingCard extends StatelessWidget {
  const _WardLoadingCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('live_ward_loading_card'),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.6,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.navyPrimary),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text('Loading ward patients...', style: AppTypography.cardTitle),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Fetching active patients and latest vital readings.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}

class _WardEmptyCard extends StatelessWidget {
  const _WardEmptyCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('live_ward_empty_card'),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.bed_outlined,
            size: 32,
            color: AppColors.navyPrimary,
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Text('No active patients in the ward', style: AppTypography.cardTitle),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Active patients assigned to beds will appear here.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}

class _WardErrorCard extends StatelessWidget {
  const _WardErrorCard({
    required this.message,
    required this.isUnauthorized,
    required this.onRetry,
    required this.onSignInAgain,
  });

  final String message;
  final bool isUnauthorized;
  final VoidCallback onRetry;
  final VoidCallback onSignInAgain;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('live_ward_error_card'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.statusCriticalSurface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.statusCriticalBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 22,
                color: AppColors.statusCritical,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Unable to Load Live Ward',
                  style: AppTypography.sectionTitle.copyWith(
                    color: AppColors.statusCritical,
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
              key: const Key('live_ward_signin_button'),
              label: 'Sign In Again',
              icon: Icons.login_rounded,
              onPressed: onSignInAgain,
            )
          else
            SentinelPrimaryButton(
              key: const Key('live_ward_retry_button'),
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
            ),
        ],
      ),
    );
  }
}

class _WardSummaryGrid extends StatelessWidget {
  const _WardSummaryGrid({
    required this.summary,
  });

  final WardSummary summary;

  static const double _compactContentThreshold =
      350 - (AppSpacing.screenHorizontal * 2);

  @override
  Widget build(BuildContext context) {
    final totalTile = _SummaryMetricCard(
      icon: Icons.bed_outlined,
      title: '${summary.totalPatients} Patients',
      subtitle: 'Total in Ward',
      accentColor: AppColors.navyPrimary,
      backgroundColor: AppColors.surfaceWhite,
      borderColor: AppColors.borderSubtle,
    );

    final criticalTile = _SummaryMetricCard(
      icon: Icons.warning_amber_rounded,
      title: '${summary.criticalCount} Critical',
      subtitle: 'Immediate review',
      accentColor: AppColors.statusCritical,
      backgroundColor: AppColors.statusCriticalSurface,
      borderColor: AppColors.statusCriticalBorder,
    );

    final attentionTile = _SummaryMetricCard(
      icon: Icons.sensors_off_outlined,
      title: '${summary.attentionCount} Attention',
      subtitle: 'Stale / signal',
      accentColor: AppColors.statusWarning,
      backgroundColor: AppColors.statusWarningSurface,
      borderColor: AppColors.statusWarningBorder,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool compact = constraints.maxWidth < _compactContentThreshold;
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              totalTile,
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Expanded(child: criticalTile),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: attentionTile),
                ],
              ),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: totalTile),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: criticalTile),
            const SizedBox(width: AppSpacing.xs),
            Expanded(child: attentionTile),
          ],
        );
      },
    );
  }
}

class _SummaryMetricCard extends StatelessWidget {
  const _SummaryMetricCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.backgroundColor,
    required this.borderColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final Color backgroundColor;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: borderColor, width: AppSpacing.borderThin),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accentColor),
          const SizedBox(height: AppSpacing.xs),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.cardTitle.copyWith(
              color: accentColor == AppColors.navyPrimary
                  ? AppColors.textCharcoal
                  : accentColor,
              fontSize: 14.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.caption.copyWith(fontSize: 11.5),
          ),
        ],
      ),
    );
  }
}
