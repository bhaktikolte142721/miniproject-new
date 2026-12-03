import 'package:flutter/material.dart';
import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/api/api_models.dart';
import '../../models/patient_detail_data.dart';
import '../../models/patient_history_data.dart';
import '../../services/api/alerts_api_service.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/patients_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../widgets/sentinel_app_bar.dart';
import '../../widgets/sentinel_primary_button.dart';
import '../../widgets/sentinel_status_indicator.dart';
import '../../widgets/vital_trend_card.dart';

/// Nurse-facing historical monitoring & archived alerts screen for SENTINEL-Ward.
///
/// Clearly labels all records as historical (never LIVE), supports local
/// Date Range / relative time-window and Vital filtering, native trend charts,
/// historical readings, alert history, and empty/loading/error states.
class PatientHistoryScreen extends StatefulWidget {
  const PatientHistoryScreen({
    super.key,
    this.initialDateRange = HistoricalDateRange.nov23To29,
    this.initialRestRange = RestHistoryRange.last24Hours,
    this.patientId,
    this.data,
    this.patientsApiService,
    this.alertsApiService,
    this.nowProvider,
  });

  final HistoricalDateRange initialDateRange;
  final RestHistoryRange initialRestRange;
  final int? patientId;
  final PatientHistoryData? data;
  final PatientsApiService? patientsApiService;
  final AlertsApiService? alertsApiService;
  final DateTime Function()? nowProvider;

  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

class _PatientHistoryScreenState extends State<PatientHistoryScreen> {
  late HistoricalDateRange _selectedDateRange;
  late RestHistoryRange _selectedRestRange;
  HistoricalVitalFilter _selectedVital = HistoricalVitalFilter.allVitals;

  bool _initialized = false;
  bool _isRestMode = false;
  bool _isLoading = false;
  ApiException? _error;
  int? _backendPatientId;
  ({int? backendPatientId, String id, String name, String bed, String? ward})?
      _fallbackIdentity;

  ApiPatient? _restPatient;
  List<ApiVitalReading> _restVitals = const [];
  List<ApiAlert> _restAlerts = const [];

  late PatientsApiService _patientsApiService;
  AlertsApiService? _alertsApiService;
  ApiClient? _ownedClient;

  @override
  void initState() {
    super.initState();
    _selectedDateRange = widget.initialDateRange;
    _selectedRestRange = widget.initialRestRange;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    final identity = PatientHistoryData.resolvePatientIdentity(args);
    _fallbackIdentity = identity;

    final int? resolvedBackendId = widget.patientId ??
        widget.data?.backendPatientId ??
        identity.backendPatientId;

    if (widget.data != null && widget.data!.backendPatientId == null) {
      _isRestMode = false;
      _isLoading = false;
      return;
    }

    if (resolvedBackendId != null) {
      _isRestMode = true;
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
      _loadHistoryData();
    } else {
      _isRestMode = false;
      _isLoading = false;
    }
  }

  @override
  void dispose() {
    _ownedClient?.close();
    super.dispose();
  }

  Future<void> _loadHistoryData() async {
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
        limit: 200,
      );

      List<ApiAlert> alerts = const [];
      if (_alertsApiService != null) {
        try {
          final alertsPage = await _alertsApiService!.listAlerts(
            patientId: patientId,
            limit: 50,
          );
          alerts = alertsPage.alerts;
        } on ApiException catch (err) {
          if (err.kind == ApiErrorKind.unauthorized) rethrow;
          if (err.kind != ApiErrorKind.notFound) rethrow;
        }
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = null;
        _restPatient = patient;
        _restVitals = vitals;
        _restAlerts = alerts;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = err;
        _restPatient = null;
        _restVitals = const [];
        _restAlerts = const [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = const ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unable to load historical records from the monitoring server.',
        );
        _restPatient = null;
        _restVitals = const [];
        _restAlerts = const [];
      });
    }
  }

  String _mapErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Your session has expired or is unauthorized. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'Your account does not have permission to view historical records.';
      case ApiErrorKind.notFound:
        return 'The requested patient history record was not found.';
      case ApiErrorKind.network:
        return 'Unable to reach the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Request timed out while loading patient history.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
      case ApiErrorKind.conflict:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to load patient history right now. Please try again.';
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

  @override
  Widget build(BuildContext context) {
    final PatientHistoryData? history;
    if (_isRestMode) {
      history = (_restPatient != null && !_isLoading && _error == null)
          ? PatientHistoryData.fromApiResponse(
              patient: _restPatient!,
              vitals: _restVitals,
              alerts: _restAlerts,
              range: _selectedRestRange,
              now: widget.nowProvider?.call(),
            )
          : null;
    } else {
      final identity = _fallbackIdentity!;
      history = widget.data ??
          MockPatientHistory.forRange(
            range: _selectedDateRange,
            patientId: identity.id,
            patientName: identity.name,
            bedNumber: identity.bed,
          );
    }

    final String appBarSubtitle = (_isRestMode &&
            history?.ward != null &&
            history!.ward!.isNotEmpty)
        ? '${history.ward} • Historical Records'
        : 'SENTINEL-Ward • Historical Records';

    return Scaffold(
      backgroundColor: AppColors.navyPrimary,
      appBar: SentinelAppBar(
        title: 'Patient History',
        subtitle: appBarSubtitle,
        leading: IconButton(
          key: const Key('patient_history_back_button'),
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
            icon: const Icon(
              Icons.notifications_outlined,
              color: AppColors.textOnNavy,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Container(
          decoration: const BoxDecoration(
            color: AppColors.creamBackground,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppRadius.xl + 4),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: _buildBody(history),
        ),
      ),
    );
  }

  Widget _buildBody(PatientHistoryData? history) {
    if (_isRestMode && _isLoading) {
      return const _HistoryLoadingState();
    }

    if (_isRestMode && _error != null) {
      return _HistoryErrorState(
        error: _error!,
        message: _mapErrorMessage(_error!),
        onRetry: _loadHistoryData,
        onBack: _navigateBack,
        onSignInAgain: () =>
            Navigator.of(context).pushReplacementNamed(AppRoutes.login),
      );
    }

    final resolved = history!;
    final bool showHr = _selectedVital == HistoricalVitalFilter.allVitals ||
        _selectedVital == HistoricalVitalFilter.heartRate;
    final bool showSpo2 = _selectedVital == HistoricalVitalFilter.allVitals ||
        _selectedVital == HistoricalVitalFilter.spo2;

    final filteredAlerts = resolved.alertHistory.where((entry) {
      if (_selectedVital == HistoricalVitalFilter.heartRate) {
        return entry.isHeartRate;
      }
      if (_selectedVital == HistoricalVitalFilter.spo2) {
        return !entry.isHeartRate;
      }
      return true;
    }).toList();

    final bool hasLowHr = resolved.hrPoints.any((p) => p.value < 60);
    final double hrYMin = hasLowHr ? 40 : 60;
    final List<double> hrTicks = hasLowHr
        ? const [140, 120, 100, 80, 60, 40]
        : const [140, 120, 100, 80, 60];

    final bool hasLowSpo2 = resolved.spo2Points.any((p) => p.value < 84);
    final double spo2YMin = hasLowSpo2 ? 70 : 84;
    final List<double> spo2Ticks = hasLowSpo2
        ? const [100, 92, 84, 76, 70]
        : const [100, 96, 92, 88, 84];

    final String activeRangeLabel =
        _isRestMode ? _selectedRestRange.label : _selectedDateRange.label;
    final bool isEmptyHistory = _isRestMode
        ? resolved.readings.isEmpty && filteredAlerts.isEmpty
        : resolved.isEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.md,
        AppSpacing.screenHorizontal,
        AppSpacing.xl,
      ),
      children: [
        _HistoryPatientContextCard(
          patientName: resolved.patientName,
          bedNumber: resolved.bedNumber,
          patientId: resolved.patientId,
          isRestBacked: _isRestMode,
        ),
        const SizedBox(height: AppSpacing.sm + 2),
        LayoutBuilder(
          builder: (context, constraints) {
            final Widget dateSelector = _isRestMode
                ? _HistoryFilterDropdown<RestHistoryRange>(
                    key: const Key('history_date_range_selector'),
                    icon: Icons.calendar_today_outlined,
                    caption: 'Date Range',
                    value: _selectedRestRange,
                    items: RestHistoryRange.values,
                    labelBuilder: (item) => item.label,
                    onChanged: (next) {
                      if (next != null) {
                        setState(() => _selectedRestRange = next);
                      }
                    },
                  )
                : _HistoryFilterDropdown<HistoricalDateRange>(
                    key: const Key('history_date_range_selector'),
                    icon: Icons.calendar_today_outlined,
                    caption: 'Date Range',
                    value: _selectedDateRange,
                    items: HistoricalDateRange.values,
                    labelBuilder: (item) => item.label,
                    onChanged: (next) {
                      if (next != null) {
                        setState(() => _selectedDateRange = next);
                      }
                    },
                  );

            final vitalSelector = _HistoryFilterDropdown<HistoricalVitalFilter>(
              key: const Key('history_vital_selector'),
              icon: Icons.monitor_heart_outlined,
              caption: 'Vital',
              value: _selectedVital,
              items: HistoricalVitalFilter.values,
              labelBuilder: (item) => item.label,
              onChanged: (next) {
                if (next != null) {
                  setState(() => _selectedVital = next);
                }
              },
            );

            if (constraints.maxWidth < 340) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  dateSelector,
                  const SizedBox(height: AppSpacing.xs),
                  vitalSelector,
                ],
              );
            }

            return Row(
              children: [
                Expanded(child: dateSelector),
                const SizedBox(width: AppSpacing.xs + 2),
                Expanded(child: vitalSelector),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        if (isEmptyHistory)
          _EmptyHistoricalRecordsCard(
            resetLabel: _isRestMode
                ? (_restVitals.isEmpty ? 'Refresh' : 'Show Last 7 days')
                : 'Show Nov 23 – Nov 29',
            onReset: () {
              if (_isRestMode) {
                if (_restVitals.isEmpty) {
                  _loadHistoryData();
                } else {
                  setState(() => _selectedRestRange = RestHistoryRange.last7Days);
                }
              } else {
                setState(
                  () => _selectedDateRange = HistoricalDateRange.nov23To29,
                );
              }
            },
          )
        else ...[
          if (showHr) ...[
            VitalTrendCard(
              key: const Key('history_hr_trend_card'),
              title: 'Heart Rate (HR)',
              icon: Icons.favorite_border_rounded,
              showIconTile: true,
              useSolidNavySurface: true,
              summaryBadgeText: resolved.averageHrBpm != null
                  ? 'Avg: ${resolved.averageHrBpm} bpm'
                  : null,
              points15Min: resolved.hrPoints,
              points1Hour: resolved.hrPoints,
              yMin: hrYMin,
              yMax: 140,
              yTicks: hrTicks,
              thresholdValue: 100,
              shadeAboveThreshold: false,
              unitSuffix: 'bpm',
              emptyMessage: 'No historical heart rate readings in selected range.',
            ),
            const SizedBox(height: AppSpacing.sm + 2),
          ],
          if (showSpo2) ...[
            VitalTrendCard(
              key: const Key('history_spo2_trend_card'),
              title: 'SpO₂ (Oxygen Saturation)',
              icon: Icons.air_outlined,
              showIconTile: true,
              useSolidNavySurface: true,
              summaryBadgeText: resolved.averageSpo2Percent != null
                  ? 'Avg: ${resolved.averageSpo2Percent}%'
                  : null,
              points15Min: resolved.spo2Points,
              points1Hour: resolved.spo2Points,
              yMin: spo2YMin,
              yMax: 100,
              yTicks: spo2Ticks,
              yTickSuffix: '%',
              thresholdValue: 92,
              shadeAboveThreshold: false,
              unitSuffix: '',
              emptyMessage: 'No historical SpO₂ readings in selected range.',
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (resolved.readings.isNotEmpty) ...[
            const _SectionHeaderRow(
              icon: Icons.list_alt_rounded,
              title: 'Historical Readings',
            ),
            const SizedBox(height: AppSpacing.xs + 2),
            for (var i = 0; i < resolved.readings.length; i++) ...[
              _HistoricalReadingTile(
                key: ValueKey<String>('history_reading_$i'),
                entry: resolved.readings[i],
                showHr: showHr,
                showSpo2: showSpo2,
                dateRangeLabel: activeRangeLabel,
              ),
              if (i < resolved.readings.length - 1)
                const SizedBox(height: AppSpacing.xs),
            ],
            const SizedBox(height: AppSpacing.md),
          ],
          const _SectionHeaderRow(
            icon: Icons.notifications_outlined,
            title: 'Alert History',
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          _AlertHistoryCard(alerts: filteredAlerts),
        ],
      ],
    );
  }
}

class _HistoryLoadingState extends StatelessWidget {
  const _HistoryLoadingState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patient_history_loading_card'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.xl),
          decoration: BoxDecoration(
            color: AppColors.surfaceWhite,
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
                'Loading patient history...',
                textAlign: TextAlign.center,
                style: AppTypography.cardTitle,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Fetching historical vitals and recorded alert timeline.',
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

class _HistoryErrorState extends StatelessWidget {
  const _HistoryErrorState({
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
            : 'Unable to Load Patient History');

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patient_history_error_card'),
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: isNotFound
                ? AppColors.surfaceWhite
                : AppColors.statusCriticalSurface,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(
              color: isNotFound
                  ? AppColors.borderDefault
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
                  key: const Key('patient_history_signin_button'),
                  label: 'Sign In Again',
                  icon: Icons.login_rounded,
                  onPressed: onSignInAgain,
                )
              else if (isNotFound)
                SentinelPrimaryButton(
                  key: const Key('patient_history_error_back_button'),
                  label: 'Go Back',
                  icon: Icons.arrow_back_rounded,
                  onPressed: onBack,
                )
              else ...[
                SentinelPrimaryButton(
                  key: const Key('patient_history_retry_button'),
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
                const SizedBox(height: AppSpacing.xs),
                OutlinedButton.icon(
                  key: const Key('patient_history_error_back_button'),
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

class _HistoryPatientContextCard extends StatelessWidget {
  const _HistoryPatientContextCard({
    required this.patientName,
    required this.bedNumber,
    required this.patientId,
    this.isRestBacked = false,
  });

  final String patientName;
  final String bedNumber;
  final String patientId;
  final bool isRestBacked;

  @override
  Widget build(BuildContext context) {
    final String noteText = isRestBacked
        ? 'Historical data reflects recorded database entries and is not live telemetry.'
        : 'Historical data shows archived mock readings and is not live telemetry.';
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + 2,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.mustardSoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.statusWarningBorder),
            ),
            child: const Icon(
              Icons.person_outline_rounded,
              size: 22,
              color: AppColors.navyPrimary,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$patientName • $bedNumber',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.sectionTitle.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 2),
                Text(
                  'Historical Records • $patientId',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.caption,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Historical records note',
            constraints: const BoxConstraints(
              minWidth: AppSpacing.minTouchTarget,
              minHeight: AppSpacing.minTouchTarget,
            ),
            icon: const Icon(
              Icons.info_outline_rounded,
              size: 21,
              color: AppColors.navyPrimary,
            ),
            onPressed: () {
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(noteText),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
            },
          ),
        ],
      ),
    );
  }
}

class _HistoryFilterDropdown<T> extends StatelessWidget {
  const _HistoryFilterDropdown({
    required this.icon,
    required this.caption,
    required this.value,
    required this.items,
    required this.labelBuilder,
    required this.onChanged,
    super.key,
  });

  final IconData icon;
  final String caption;
  final T value;
  final List<T> items;
  final String Function(T) labelBuilder;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: AppColors.borderDefault,
          width: AppSpacing.borderThin,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.navyPrimary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                isExpanded: true,
                itemHeight: kMinInteractiveDimension,
                value: value,
                icon: const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                onChanged: onChanged,
                selectedItemBuilder: (context) => items
                    .map(
                      (item) => Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption.copyWith(fontSize: 10.5),
                          ),
                          Text(
                            labelBuilder(item),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label.copyWith(fontSize: 12.5),
                          ),
                        ],
                      ),
                    )
                    .toList(),
                items: items
                    .map(
                      (item) => DropdownMenuItem<T>(
                        value: item,
                        child: Text(
                          labelBuilder(item),
                          style: AppTypography.bodyStrong,
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeaderRow extends StatelessWidget {
  const _SectionHeaderRow({
    required this.icon,
    required this.title,
  });

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: AppColors.mustard,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Icon(icon, size: 18, color: AppColors.navyDark),
        ),
        const SizedBox(width: AppSpacing.xs + 2),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.sectionTitle.copyWith(fontSize: 17),
          ),
        ),
      ],
    );
  }
}

class _HistoricalReadingTile extends StatelessWidget {
  const _HistoricalReadingTile({
    required this.entry,
    required this.showHr,
    required this.showSpo2,
    required this.dateRangeLabel,
    super.key,
  });

  final VitalReadingEntry entry;
  final bool showHr;
  final bool showSpo2;
  final String dateRangeLabel;

  @override
  Widget build(BuildContext context) {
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

    final Color metricAccent;
    switch (entry.severity) {
      case PatientDetailSeverity.critical:
        metricAccent = AppColors.statusCritical;
      case PatientDetailSeverity.warning:
        metricAccent = AppColors.statusWarning;
      case PatientDetailSeverity.normal:
        metricAccent = AppColors.statusNormal;
      case PatientDetailSeverity.noSignal:
        metricAccent = AppColors.statusNoSignal;
    }

    return Semantics(
      button: true,
      label:
          'Recorded at ${entry.timeLabel}, Heart rate ${entry.heartRateBpm ?? '--'} bpm, SpO2 ${entry.spo2Percent ?? '--'} percent, Status ${entry.severity.label}',
      child: Material(
        color: AppColors.surfaceWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          side: const BorderSide(
            color: AppColors.borderSubtle,
            width: AppSpacing.borderThin,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    'Recorded at ${entry.timeLabel} ($dateRangeLabel) • Historical snapshot',
                  ),
                  behavior: SnackBarBehavior.floating,
                ),
              );
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + 2,
                vertical: AppSpacing.xs + 2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.access_time_rounded,
                              size: 15,
                              color: AppColors.navyPrimary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              entry.timeLabel,
                              style: AppTypography.bodyStrong.copyWith(
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        if (showHr)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.favorite_border_rounded,
                                size: 15,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'HR ${entry.heartRateBpm ?? '--'} bpm',
                                style: AppTypography.bodyStrong.copyWith(
                                  fontSize: 13,
                                  color: metricAccent,
                                ),
                              ),
                            ],
                          ),
                        if (showSpo2)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.air_outlined,
                                size: 15,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'SpO₂ ${entry.spo2Percent ?? '--'}%',
                                style: AppTypography.bodyStrong.copyWith(
                                  fontSize: 13,
                                  color: metricAccent,
                                ),
                              ),
                            ],
                          ),
                        SentinelStatusIndicator(
                          level: level,
                          label: entry.severity.label,
                          compact: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AlertHistoryCard extends StatelessWidget {
  const _AlertHistoryCard({required this.alerts});

  final List<HistoricalAlertEntry> alerts;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: AppColors.mustard,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Archived Clinical Alerts',
                    style: AppTypography.label.copyWith(
                      color: AppColors.navyDark,
                      fontSize: 13,
                    ),
                  ),
                ),
                Text(
                  '${alerts.length} records',
                  style: AppTypography.badge.copyWith(
                    color: AppColors.navyDark,
                  ),
                ),
              ],
            ),
          ),
          if (alerts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                'No alerts recorded for the selected vital filter.',
                style: AppTypography.caption,
              ),
            )
          else
            for (var i = 0; i < alerts.length; i++) ...[
              _AlertHistoryRow(entry: alerts[i]),
              if (i < alerts.length - 1) const Divider(height: 1),
            ],
        ],
      ),
    );
  }
}

class _AlertHistoryRow extends StatelessWidget {
  const _AlertHistoryRow({required this.entry});

  final HistoricalAlertEntry entry;

  @override
  Widget build(BuildContext context) {
    final bool isCritical = entry.severity == HistoricalAlertSeverity.critical;
    final bool isAcknowledged =
        entry.resolution == HistoricalAlertResolution.acknowledged;
    final bool isActive = entry.resolution == HistoricalAlertResolution.active;

    final Color statusBg = isActive
        ? AppColors.statusCriticalSurface
        : (isAcknowledged
            ? AppColors.statusNormalSurface
            : AppColors.surfaceMuted);
    final Color statusBorder = isActive
        ? AppColors.statusCriticalBorder
        : (isAcknowledged
            ? AppColors.statusNormalBorder
            : AppColors.borderDefault);
    final Color statusColor = isActive
        ? AppColors.statusCritical
        : (isAcknowledged
            ? AppColors.statusNormal
            : AppColors.textSecondary);
    final IconData statusIcon = isActive
        ? Icons.notifications_active_outlined
        : Icons.check_rounded;
    final String statusLabel = isActive
        ? 'Active'
        : (isAcknowledged ? 'Acknowledged' : 'Resolved');

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: AppSpacing.xs + 3,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    entry.isHeartRate
                        ? Icons.favorite_border_rounded
                        : Icons.air_outlined,
                    size: 16,
                    color: AppColors.navyPrimary,
                  ),
                  const SizedBox(width: 6),
                  Text(entry.alertType, style: AppTypography.bodyStrong),
                ],
              ),
              Text(
                entry.valueLabel,
                style: AppTypography.bodyStrong.copyWith(
                  color: isCritical
                      ? AppColors.statusCritical
                      : AppColors.statusWarning,
                ),
              ),
              Text(
                entry.timeLabel,
                style: AppTypography.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SentinelStatusIndicator(
                level: isCritical
                    ? ClinicalStatusLevel.critical
                    : ClinicalStatusLevel.warning,
                label: isCritical ? 'Critical' : 'Warning',
                compact: true,
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xs,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: statusBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      statusIcon,
                      size: 13,
                      color: statusColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      statusLabel,
                      style: AppTypography.badge.copyWith(
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyHistoricalRecordsCard extends StatelessWidget {
  const _EmptyHistoricalRecordsCard({
    required this.onReset,
    this.resetLabel = 'Show Nov 23 – Nov 29',
  });

  final VoidCallback onReset;
  final String resetLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('patient_history_empty_card'),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.borderDefault),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.storage_outlined,
            size: 32,
            color: AppColors.navyPrimary,
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Text(
            'No historical records available',
            textAlign: TextAlign.center,
            style: AppTypography.sectionTitle,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Select a different date range or patient to view past data.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton(
            key: const Key('patient_history_empty_reset_button'),
            onPressed: onReset,
            child: Text(resetLabel),
          ),
        ],
      ),
    );
  }
}
