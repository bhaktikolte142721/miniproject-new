import 'package:flutter/material.dart';
import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/api/api_models.dart';
import '../../models/nurse_activity_data.dart';
import '../../services/api/activity_api_service.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/auth_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../services/realtime/alarm_controller.dart';
import '../../widgets/nurse_activity_timeline_item.dart';
import '../../widgets/sentinel_app_bar.dart';
import '../../widgets/sentinel_bottom_nav.dart';
import '../../widgets/sentinel_logout_action.dart';
import '../../widgets/sentinel_primary_button.dart';

/// Nurse-facing audit trail screen displaying chronological monitoring actions
/// loaded from `GET /api/activity` with Date, Nurse, Action, and Patient filters.
class NurseActivityScreen extends StatefulWidget {
  const NurseActivityScreen({
    super.key,
    this.records,
    this.activeAlertCount = 0,
    this.activityApiService,
    this.authApiService,
    this.alarmController,
    this.onLoggedOut,
    this.nowProvider,
  });

  final List<NurseActivityItem>? records;
  final int activeAlertCount;
  final ActivityApiService? activityApiService;
  final AuthApiService? authApiService;
  final AlarmController? alarmController;
  final VoidCallback? onLoggedOut;
  final DateTime Function()? nowProvider;

  @override
  State<NurseActivityScreen> createState() => _NurseActivityScreenState();
}

class _NurseActivityScreenState extends State<NurseActivityScreen> {
  static const int _pageSize = 100;
  static const int _maxOffset = 2000;

  late final bool _isRestMode;
  late final ActivityApiService _activityApiService;
  AuthApiService? _authApiService;
  ApiClient? _ownedClient;

  bool _isLoading = false;
  ApiException? _error;
  List<NurseActivityItem> _records = const [];

  ActivityDateFilter _selectedDate = ActivityDateFilter.allDates;
  String _selectedNurse = 'All Nurses';
  ActivityActionFilter _selectedAction = ActivityActionFilter.allActions;
  String _selectedPatient = 'All Patients';

  @override
  void initState() {
    super.initState();
    if (widget.records != null) {
      _isRestMode = false;
      _records = List<NurseActivityItem>.from(widget.records!);
      _isLoading = false;
      _authApiService = widget.authApiService;
    } else {
      _isRestMode = true;
      _isLoading = true;
      if (widget.activityApiService != null) {
        _activityApiService = widget.activityApiService!;
        _authApiService = widget.authApiService;
      } else {
        final tokenStorage = SecureTokenStorage();
        final client = ApiClient(
          config: ApiConfig.fromEnvironment(),
          tokenStorage: tokenStorage,
        );
        _ownedClient = client;
        _activityApiService = ActivityApiService(client);
        _authApiService = widget.authApiService ??
            AuthApiService(client: client, tokenStorage: tokenStorage);
      }
      _loadActivity();
    }
  }

  @override
  void dispose() {
    _ownedClient?.close();
    super.dispose();
  }

  Future<void> _loadActivity() async {
    if (!_isRestMode) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final allLogs = <ApiActivityLog>[];
      var offset = 0;

      while (offset < _maxOffset) {
        final page = await _activityApiService.listActivity(
          limit: _pageSize,
          offset: offset,
        );
        allLogs.addAll(page.activity);

        if (page.activity.length < page.pagination.limit ||
            page.activity.isEmpty) {
          break;
        }
        offset += page.activity.length;
      }

      final now = widget.nowProvider?.call() ?? DateTime.now();
      final mapped = allLogs
          .map((log) => NurseActivityItem.fromApiActivityLog(log, now: now))
          .toList();
      final sorted = NurseActivityItem.sortNewestFirst(mapped);

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = null;
        _records = sorted;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = err;
        _records = const [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = const ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unable to load nurse activity from the monitoring server.',
        );
        _records = const [];
      });
    }
  }

  String _mapErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Your session has expired or is unauthorized. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'Your account does not have permission to view nurse activity.';
      case ApiErrorKind.notFound:
        return 'Activity audit endpoint or resource was not found.';
      case ApiErrorKind.network:
        return 'Unable to reach the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Request timed out while loading nurse activity logs.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
      case ApiErrorKind.conflict:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to load nurse activity right now. Please try again.';
    }
  }

  List<String> get _nurseOptions {
    final names = <String>{'All Nurses'};
    for (final item in _records) {
      names.add(item.userName);
    }
    return names.toList();
  }

  List<String> get _patientOptions {
    final patients = <String>{'All Patients'};
    for (final item in _records) {
      final label = item.patientFilterLabel;
      if (label != null && label.isNotEmpty) {
        patients.add(label);
      }
    }
    return patients.toList();
  }

  List<NurseActivityItem> get _filteredRecords {
    if (_selectedDate == ActivityDateFilter.emptyRange) {
      return const [];
    }

    return _records.where((item) {
      if (_selectedDate != ActivityDateFilter.allDates &&
          item.dateGroup != _selectedDate) {
        return false;
      }
      if (_selectedNurse != 'All Nurses' && item.userName != _selectedNurse) {
        return false;
      }
      if (_selectedAction != ActivityActionFilter.allActions &&
          item.activityType.filterGroup != _selectedAction.label) {
        return false;
      }
      if (_selectedPatient != 'All Patients' &&
          item.patientFilterLabel != _selectedPatient) {
        return false;
      }
      return true;
    }).toList();
  }

  void _resetFilters() {
    setState(() {
      _selectedDate = ActivityDateFilter.allDates;
      _selectedNurse = 'All Nurses';
      _selectedAction = ActivityActionFilter.allActions;
      _selectedPatient = 'All Patients';
    });
  }

  void _handleTabSelected(SentinelNavTab tab) {
    switch (tab) {
      case SentinelNavTab.liveWard:
        Navigator.of(context).pushReplacementNamed(AppRoutes.liveWard);
      case SentinelNavTab.patientsBeds:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientsBeds);
      case SentinelNavTab.alerts:
        Navigator.of(context).pushReplacementNamed(AppRoutes.alerts);
      case SentinelNavTab.patientHistory:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientHistory);
      case SentinelNavTab.nurseActivity:
        return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final alarmController =
        widget.alarmController ?? AlarmScope.maybeOf(context);
    final int effectiveAlertCount =
        (alarmController != null && alarmController.hasSyncedInitialAlerts)
            ? alarmController.unhandledActiveCount
            : widget.activeAlertCount;

    final nurseOptions = _nurseOptions;
    final patientOptions = _patientOptions;
    final effectiveNurse =
        nurseOptions.contains(_selectedNurse) ? _selectedNurse : 'All Nurses';
    final effectivePatient = patientOptions.contains(_selectedPatient)
        ? _selectedPatient
        : 'All Patients';
    final filteredRecords = _filteredRecords;

    return Scaffold(
      backgroundColor: AppColors.navyPrimary,
      appBar: SentinelAppBar(
        title: 'SENTINEL-Ward',
        subtitle: 'Wireless Patient Vitals Monitoring',
        showBrandAccent: true,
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
              isLabelVisible: effectiveAlertCount > 0,
              backgroundColor: AppColors.mustard,
              textColor: AppColors.navyDark,
              label: Text('$effectiveAlertCount'),
              child: const Icon(
                Icons.notifications_outlined,
                color: AppColors.textOnNavy,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: SentinelLogoutButton(
              authApiService: _authApiService,
              onLoggedOut: widget.onLoggedOut,
              useProfileAvatar: true,
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _ActivityHeaderBanner(),
            Expanded(
              child: Container(
                decoration: const BoxDecoration(
                  color: AppColors.creamBackground,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppRadius.xl + 4),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: _buildActivityContent(
                  nurseOptions: nurseOptions,
                  patientOptions: patientOptions,
                  effectiveNurse: effectiveNurse,
                  effectivePatient: effectivePatient,
                  filteredRecords: filteredRecords,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SentinelBottomNav(
        currentTab: SentinelNavTab.nurseActivity,
        activeAlertCount: effectiveAlertCount,
        onTabSelected: _handleTabSelected,
      ),
    );
  }

  Widget _buildActivityContent({
    required List<String> nurseOptions,
    required List<String> patientOptions,
    required String effectiveNurse,
    required String effectivePatient,
    required List<NurseActivityItem> filteredRecords,
  }) {
    if (_isLoading) {
      return ListView(
        key: const Key('nurse_activity_list_view'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.md,
          AppSpacing.screenHorizontal,
          AppSpacing.xl,
        ),
        children: const [
          _ActivityLoadingCard(),
        ],
      );
    }

    if (_error != null) {
      return ListView(
        key: const Key('nurse_activity_list_view'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.md,
          AppSpacing.screenHorizontal,
          AppSpacing.xl,
        ),
        children: [
          _ActivityErrorCard(
            message: _mapErrorMessage(_error!),
            isUnauthorized: _error!.isUnauthorized,
            onRetry: _loadActivity,
            onSignInAgain: () =>
                Navigator.of(context).pushReplacementNamed(AppRoutes.login),
          ),
        ],
      );
    }

    return ListView(
      key: const Key('nurse_activity_list_view'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.md,
        AppSpacing.screenHorizontal,
        AppSpacing.xl,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: _ActivityDropdownPill<ActivityDateFilter>(
                key: const Key('activity_filter_date'),
                icon: Icons.calendar_today_outlined,
                caption: 'Date',
                value: _selectedDate,
                items: ActivityDateFilter.values,
                labelBuilder: (item) => item.label,
                onChanged: (next) {
                  if (next != null) {
                    setState(() => _selectedDate = next);
                  }
                },
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _ActivityDropdownPill<String>(
                key: const Key('activity_filter_nurse'),
                icon: Icons.person_outline_rounded,
                caption: 'Nurse',
                value: effectiveNurse,
                items: nurseOptions,
                labelBuilder: (item) => item,
                onChanged: (next) {
                  if (next != null) {
                    setState(() => _selectedNurse = next);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: _ActivityDropdownPill<ActivityActionFilter>(
                key: const Key('activity_filter_action'),
                icon: Icons.bolt_rounded,
                caption: 'Action',
                value: _selectedAction,
                items: ActivityActionFilter.values,
                labelBuilder: (item) => item.label,
                onChanged: (next) {
                  if (next != null) {
                    setState(() => _selectedAction = next);
                  }
                },
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _ActivityDropdownPill<String>(
                key: const Key('activity_filter_patient'),
                icon: Icons.bed_outlined,
                caption: 'Patient',
                value: effectivePatient,
                items: patientOptions,
                labelBuilder: (item) => item,
                onChanged: (next) {
                  if (next != null) {
                    setState(() => _selectedPatient = next);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (_records.isEmpty)
          _NoActivityRecordedCard(
            actionLabel: _isRestMode ? 'Refresh' : 'Reset Filters',
            onAction: _isRestMode ? _loadActivity : _resetFilters,
          )
        else if (filteredRecords.isEmpty)
          _NoActivityRecordedCard(
            actionLabel: 'Reset Filters',
            onAction: _resetFilters,
          )
        else
          for (var i = 0; i < filteredRecords.length; i++)
            NurseActivityTimelineItem(
              key: ValueKey<String>(
                'activity_item_${filteredRecords[i].id}',
              ),
              item: filteredRecords[i],
              isFirst: i == 0,
              isLast: i == filteredRecords.length - 1,
            ),
      ],
    );
  }
}

class _ActivityHeaderBanner extends StatelessWidget {
  const _ActivityHeaderBanner();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned(
          top: 0,
          right: 0,
          bottom: 0,
          width: 140,
          child: IgnorePointer(
            child: CustomPaint(painter: _ActivityHeaderArcPainter()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenHorizontal,
            AppSpacing.xs,
            AppSpacing.screenHorizontal,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.mustard,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: const Icon(
                      Icons.assignment_outlined,
                      size: 20,
                      color: AppColors.navyDark,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Expanded(
                    child: Text(
                      'Nurse Activity',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.displayTitle.copyWith(
                        color: AppColors.surfaceWhite,
                        fontSize: 23,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Recent actions performed in the monitoring system.',
                style: AppTypography.caption.copyWith(
                  color: AppColors.creamBackground.withValues(alpha: 0.85),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActivityDropdownPill<T> extends StatelessWidget {
  const _ActivityDropdownPill({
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
        horizontal: AppSpacing.xs + 2,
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
          Icon(icon, size: 16, color: AppColors.navyPrimary),
          const SizedBox(width: 6),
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
                            style: AppTypography.caption.copyWith(
                              fontSize: 10,
                            ),
                          ),
                          Text(
                            labelBuilder(item),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label.copyWith(fontSize: 12),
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

class _ActivityLoadingCard extends StatelessWidget {
  const _ActivityLoadingCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('nurse_activity_loading_card'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xl,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.xl),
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
          Text(
            'Loading nurse activity...',
            textAlign: TextAlign.center,
            style: AppTypography.cardTitle,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Fetching recent clinical and system audit records.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}

class _ActivityErrorCard extends StatelessWidget {
  const _ActivityErrorCard({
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
      key: const Key('nurse_activity_error_card'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.statusCriticalSurface,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.statusCriticalBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
                  isUnauthorized
                      ? 'Session Expired'
                      : 'Unable to Load Activity',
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
              key: const Key('nurse_activity_signin_button'),
              label: 'Sign In Again',
              icon: Icons.login_rounded,
              onPressed: onSignInAgain,
            )
          else
            SentinelPrimaryButton(
              key: const Key('nurse_activity_retry_button'),
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
            ),
        ],
      ),
    );
  }
}

class _NoActivityRecordedCard extends StatelessWidget {
  const _NoActivityRecordedCard({
    required this.onAction,
    this.actionLabel = 'Reset Filters',
  });

  final VoidCallback onAction;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final isRefresh = actionLabel == 'Refresh';

    return Container(
      key: const Key('nurse_activity_empty_card'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xl,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.assignment_outlined,
            size: 36,
            color: AppColors.textMuted,
          ),
          const SizedBox(height: AppSpacing.xs + 2),
          Text('No activity recorded', style: AppTypography.sectionTitle),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            isRefresh
                ? 'Audit entries from clinical and system events will appear here.'
                : 'Adjust the date, nurse, action, or patient filter to view entries.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            key: Key(
              isRefresh
                  ? 'activity_refresh_button'
                  : 'activity_reset_filters_button',
            ),
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _ActivityHeaderArcPainter extends CustomPainter {
  const _ActivityHeaderArcPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.mustard
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..cubicTo(
        size.width * 0.42,
        size.height * 0.78,
        size.width * 0.76,
        size.height * 0.44,
        size.width,
        0,
      )
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
