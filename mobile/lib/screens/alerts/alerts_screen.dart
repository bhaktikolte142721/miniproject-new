import 'package:flutter/material.dart';
import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/alert_data.dart';
import '../../models/api/api_models.dart';
import '../../services/api/alerts_api_service.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/auth_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../services/realtime/alarm_controller.dart';
import '../../widgets/alert_card.dart';
import '../../widgets/sentinel_app_bar.dart';
import '../../widgets/sentinel_bottom_nav.dart';
import '../../widgets/sentinel_logout_action.dart';
import '../../widgets/sentinel_primary_button.dart';

/// Nurse-facing Alerts management screen for reviewing ACTIVE, ACKNOWLEDGED,
/// and RESOLVED clinical & telemetry alerts from the authenticated REST backend.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({
    super.key,
    this.initialAlerts,
    this.alertsApiService,
    this.authApiService,
    this.alarmController,
    this.enableActions,
    this.onLoggedOut,
    this.nowProvider,
  });

  final List<WardAlertItem>? initialAlerts;
  final AlertsApiService? alertsApiService;
  final AuthApiService? authApiService;
  final AlarmController? alarmController;
  final bool? enableActions;
  final VoidCallback? onLoggedOut;
  final DateTime Function()? nowProvider;

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  static const int _pageSize = 100;
  static const int _maxOffset = 2000;

  late final bool _isRestMode;
  late final AlertsApiService _alertsApiService;
  AuthApiService? _authApiService;
  ApiClient? _ownedClient;

  bool _isLoading = false;
  ApiException? _error;
  String? _actionError;
  List<WardAlertItem> _alerts = const [];
  AlertsTabSection _selectedTab = AlertsTabSection.active;
  AlertsFilterChip _selectedFilter = AlertsFilterChip.all;
  AlarmController? _alarmController;

  @override
  void initState() {
    super.initState();
    if (widget.initialAlerts != null) {
      _isRestMode = false;
      _alerts = List<WardAlertItem>.from(widget.initialAlerts!);
      _isLoading = false;
      _authApiService = widget.authApiService;
    } else {
      _isRestMode = true;
      _isLoading = true;
      if (widget.alertsApiService != null) {
        _alertsApiService = widget.alertsApiService!;
        _authApiService = widget.authApiService;
      } else {
        final tokenStorage = SecureTokenStorage();
        final client = ApiClient(
          config: ApiConfig.fromEnvironment(),
          tokenStorage: tokenStorage,
        );
        _ownedClient = client;
        _alertsApiService = AlertsApiService(client);
        _authApiService = widget.authApiService ??
            AuthApiService(client: client, tokenStorage: tokenStorage);
      }
      _loadAlerts();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isRestMode) return;
    _attachAlarmController(
      widget.alarmController ?? AlarmScope.maybeOf(context),
    );
  }

  @override
  void didUpdateWidget(covariant AlertsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isRestMode && oldWidget.alarmController != widget.alarmController) {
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
    if (controller == null || !controller.hasSyncedInitialAlerts) {
      return;
    }
    final now = widget.nowProvider?.call() ?? DateTime.now();
    final mapped = controller.allAlerts
        .map((alert) => WardAlertItem.fromApiAlert(alert, now: now))
        .toList();
    final sorted = WardAlertItem.sortNewestFirst(mapped);
    setState(() {
      _isLoading = false;
      _error = null;
      _actionError = controller.actionError ?? _actionError;
      _alerts = sorted;
    });
  }

  @override
  void dispose() {
    _alarmController?.removeListener(_onAlarmControllerChanged);
    _ownedClient?.close();
    super.dispose();
  }

  Future<void> _loadAlerts() async {
    if (!_isRestMode) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final allAlerts = <ApiAlert>[];
      var offset = 0;

      while (offset < _maxOffset) {
        final page = await _alertsApiService.listAlerts(
          limit: _pageSize,
          offset: offset,
        );
        allAlerts.addAll(page.alerts);

        if (page.alerts.length < page.pagination.limit ||
            page.alerts.isEmpty) {
          break;
        }
        offset += page.alerts.length;
      }

      final controller = _alarmController;
      if (controller != null &&
          controller.isSessionActive &&
          controller.hasSyncedInitialAlerts) {
        final merged = <int, ApiAlert>{
          for (final a in allAlerts) a.id: a,
          for (final a in controller.allAlerts) a.id: a,
        };
        allAlerts
          ..clear()
          ..addAll(merged.values);
      }

      final now = widget.nowProvider?.call() ?? DateTime.now();
      final mapped = allAlerts
          .map((alert) => WardAlertItem.fromApiAlert(alert, now: now))
          .toList();
      final sorted = WardAlertItem.sortNewestFirst(mapped);

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = null;
        _alerts = sorted;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = err;
        _alerts = const [];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = const ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unable to load alerts from the monitoring server.',
        );
        _alerts = const [];
      });
    }
  }

  String _mapErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Your session has expired or is unauthorized. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'Your account does not have permission to view monitoring alerts.';
      case ApiErrorKind.notFound:
        return 'Alerts endpoint or resource was not found.';
      case ApiErrorKind.network:
        return 'Unable to reach the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Request timed out while loading monitoring alerts.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
      case ApiErrorKind.conflict:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to load monitoring alerts right now. Please try again.';
    }
  }

  List<WardAlertItem> get _openAlerts => _alerts
      .where((a) => a.lifecycle != WardAlertLifecycle.resolved)
      .toList();

  List<WardAlertItem> get _resolvedAlerts => _alerts
      .where((a) => a.lifecycle == WardAlertLifecycle.resolved)
      .toList();

  int get _unhandledActiveCount =>
      _alerts.where((a) => a.lifecycle == WardAlertLifecycle.active).length;

  List<WardAlertItem> get _filteredOpenAlerts {
    return _openAlerts
        .where((item) => item.matchesFilter(_selectedFilter))
        .toList();
  }

  bool get _allowRestMutations =>
      _isRestMode &&
      (_alarmController != null || widget.enableActions == true);

  Future<void> _acknowledgeAlert(WardAlertItem item) async {
    if (!_isRestMode) {
      setState(() {
        _alerts = _alerts
            .map(
              (entry) => entry.id == item.id
                  ? entry.copyWith(
                      lifecycle: WardAlertLifecycle.acknowledged,
                      handledBy: 'Nurse Priya',
                    )
                  : entry,
            )
            .toList();
      });
      return;
    }
    if (!_allowRestMutations || item.backendAlertId == null) return;

    setState(() => _actionError = null);
    final controller = _alarmController;
    if (controller != null) {
      final updated = await controller.acknowledgeAlert(item.backendAlertId!);
      if (!mounted) return;
      if (updated == null && controller.actionError != null) {
        setState(() => _actionError = controller.actionError);
      } else {
        _syncFromAlarmController();
      }
      return;
    }

    try {
      final updated =
          await _alertsApiService.acknowledgeAlert(item.backendAlertId!);
      if (!mounted) return;
      final now = widget.nowProvider?.call() ?? DateTime.now();
      final mapped = WardAlertItem.fromApiAlert(updated, now: now);
      setState(() {
        _alerts = WardAlertItem.sortNewestFirst(
          _alerts.map((e) => e.id == item.id ? mapped : e).toList(),
        );
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _actionError = err.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _actionError = 'Unable to acknowledge alert right now.');
    }
  }

  Future<void> _resolveAlert(WardAlertItem item) async {
    if (!_isRestMode) {
      setState(() {
        _alerts = _alerts
            .map(
              (entry) => entry.id == item.id
                  ? entry.copyWith(
                      lifecycle: WardAlertLifecycle.resolved,
                      handledBy: entry.handledBy ?? 'Nurse Priya',
                      resolvedAgoLabel: 'Resolved just now',
                    )
                  : entry,
            )
            .toList();
      });
      return;
    }
    if (!_allowRestMutations || item.backendAlertId == null) return;

    setState(() => _actionError = null);
    final controller = _alarmController;
    if (controller != null) {
      final updated = await controller.resolveAlert(item.backendAlertId!);
      if (!mounted) return;
      if (updated == null && controller.actionError != null) {
        setState(() => _actionError = controller.actionError);
      } else {
        _syncFromAlarmController();
      }
      return;
    }

    try {
      final updated =
          await _alertsApiService.resolveAlert(item.backendAlertId!);
      if (!mounted) return;
      final now = widget.nowProvider?.call() ?? DateTime.now();
      final mapped = WardAlertItem.fromApiAlert(updated, now: now);
      setState(() {
        _alerts = WardAlertItem.sortNewestFirst(
          _alerts.map((e) => e.id == item.id ? mapped : e).toList(),
        );
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _actionError = err.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _actionError = 'Unable to resolve alert right now.');
    }
  }

  void _handleTabSelected(SentinelNavTab tab) {
    switch (tab) {
      case SentinelNavTab.liveWard:
        Navigator.of(context).pushReplacementNamed(AppRoutes.liveWard);
      case SentinelNavTab.patientsBeds:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientsBeds);
      case SentinelNavTab.alerts:
        return;
      case SentinelNavTab.patientHistory:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientHistory);
      case SentinelNavTab.nurseActivity:
        Navigator.of(context).pushReplacementNamed(AppRoutes.nurseActivity);
    }
  }

  @override
  Widget build(BuildContext context) {
    final openList = _filteredOpenAlerts;
    final resolvedList = _resolvedAlerts;

    final int allCount = _openAlerts.length;
    final int criticalCount = _openAlerts
        .where((a) => a.matchesFilter(AlertsFilterChip.critical))
        .length;
    final int warningCount = _openAlerts
        .where((a) => a.matchesFilter(AlertsFilterChip.warning))
        .length;
    final int ackCount = _openAlerts
        .where((a) => a.matchesFilter(AlertsFilterChip.acknowledged))
        .length;
    final int noSignalCount = _openAlerts
        .where((a) => a.matchesFilter(AlertsFilterChip.noSignal))
        .length;

    return Scaffold(
      backgroundColor: AppColors.navyPrimary,
      appBar: SentinelAppBar(
        title: 'SENTINEL-Ward',
        subtitle: 'Wireless Patient Vitals Monitoring',
        showBrandAccent: true,
        actions: [
          SentinelLogoutButton(
            authApiService: _authApiService,
            onLoggedOut: widget.onLoggedOut,
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xs),
            child: IconButton(
              tooltip: 'Unhandled active alerts: $_unhandledActiveCount',
              constraints: const BoxConstraints(
                minWidth: AppSpacing.minTouchTarget,
                minHeight: AppSpacing.minTouchTarget,
              ),
              onPressed: () {
                setState(() {
                  _selectedTab = AlertsTabSection.active;
                  _selectedFilter = AlertsFilterChip.all;
                });
              },
              icon: Badge(
                isLabelVisible: _unhandledActiveCount > 0,
                backgroundColor: AppColors.statusCritical,
                textColor: AppColors.surfaceWhite,
                label: Text('$_unhandledActiveCount'),
                child: const Icon(
                  Icons.notifications_outlined,
                  color: AppColors.textOnNavy,
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _AlertsHeaderBanner(),
            Expanded(
              child: Container(
                decoration: const BoxDecoration(
                  color: AppColors.creamBackground,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppRadius.xl + 4),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: _buildAlertsContent(
                  openList: openList,
                  resolvedList: resolvedList,
                  allCount: allCount,
                  criticalCount: criticalCount,
                  warningCount: warningCount,
                  ackCount: ackCount,
                  noSignalCount: noSignalCount,
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SentinelBottomNav(
        currentTab: SentinelNavTab.alerts,
        activeAlertCount: _unhandledActiveCount,
        onTabSelected: _handleTabSelected,
      ),
    );
  }

  Widget _buildAlertsContent({
    required List<WardAlertItem> openList,
    required List<WardAlertItem> resolvedList,
    required int allCount,
    required int criticalCount,
    required int warningCount,
    required int ackCount,
    required int noSignalCount,
  }) {
    if (_isLoading) {
      return ListView(
        key: const Key('alerts_list_view'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.md,
          AppSpacing.screenHorizontal,
          AppSpacing.xl,
        ),
        children: const [
          _AlertsLoadingCard(),
        ],
      );
    }

    if (_error != null) {
      return ListView(
        key: const Key('alerts_list_view'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenHorizontal,
          AppSpacing.md,
          AppSpacing.screenHorizontal,
          AppSpacing.xl,
        ),
        children: [
          _AlertsErrorCard(
            message: _mapErrorMessage(_error!),
            isUnauthorized: _error!.isUnauthorized,
            onRetry: _loadAlerts,
            onSignInAgain: () =>
                Navigator.of(context).pushReplacementNamed(AppRoutes.login),
          ),
        ],
      );
    }

    return ListView(
      key: const Key('alerts_list_view'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.md,
        AppSpacing.screenHorizontal,
        AppSpacing.xl,
      ),
      children: [
        _AlertsSegmentedToggle(
          selectedTab: _selectedTab,
          activeCount: _openAlerts.length,
          resolvedCount: resolvedList.length,
          onChanged: (tab) => setState(() => _selectedTab = tab),
        ),
        if (_selectedTab == AlertsTabSection.active) ...[
          const SizedBox(height: AppSpacing.sm + 2),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _SeverityCountChip(
                  key: const Key('alert_filter_all'),
                  label: 'All ($allCount)',
                  selected: _selectedFilter == AlertsFilterChip.all,
                  onTap: () =>
                      setState(() => _selectedFilter = AlertsFilterChip.all),
                ),
                const SizedBox(width: AppSpacing.xs),
                _SeverityCountChip(
                  key: const Key('alert_filter_critical'),
                  label: 'Critical ($criticalCount)',
                  dotColor: AppColors.statusCritical,
                  selected: _selectedFilter == AlertsFilterChip.critical,
                  onTap: () => setState(
                    () => _selectedFilter = AlertsFilterChip.critical,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                _SeverityCountChip(
                  key: const Key('alert_filter_warning'),
                  label: 'Warning ($warningCount)',
                  dotColor: AppColors.mustard,
                  selected: _selectedFilter == AlertsFilterChip.warning,
                  onTap: () => setState(
                    () => _selectedFilter = AlertsFilterChip.warning,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                _SeverityCountChip(
                  key: const Key('alert_filter_acknowledged'),
                  label: 'Acknowledged ($ackCount)',
                  dotColor: AppColors.statusNormal,
                  selected: _selectedFilter == AlertsFilterChip.acknowledged,
                  onTap: () => setState(
                    () => _selectedFilter = AlertsFilterChip.acknowledged,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                _SeverityCountChip(
                  key: const Key('alert_filter_no_signal'),
                  label: 'No Signal ($noSignalCount)',
                  dotColor: AppColors.statusNoSignal,
                  selected: _selectedFilter == AlertsFilterChip.noSignal,
                  onTap: () => setState(
                    () => _selectedFilter = AlertsFilterChip.noSignal,
                  ),
                ),
              ],
            ),
          ),
          if (_actionError != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Container(
              key: const Key('alerts_action_error_banner'),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: AppColors.statusCriticalSurface,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.statusCriticalBorder),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: AppColors.statusCritical,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      _actionError!,
                      style: AppTypography.caption.copyWith(
                        color: AppColors.statusCritical,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppColors.statusCritical,
                    ),
                    onPressed: () {
                      _alarmController?.clearActionError();
                      setState(() => _actionError = null);
                    },
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          if (openList.isEmpty)
            _NoActiveAlertsCard(
              title: 'No active alerts',
              subtitle: _selectedFilter == AlertsFilterChip.all
                  ? 'All monitored patients are currently within expected ranges.'
                  : 'No ${_selectedFilter.label.toLowerCase()} alerts found in active ward alerts.',
            )
          else ...[
            for (var i = 0; i < openList.length; i++) ...[
              AlertCard(
                key: ValueKey<String>(
                  'alert_card_${openList[i].id}',
                ),
                item: openList[i],
                onAcknowledge: (!_isRestMode || _allowRestMutations) &&
                        openList[i].lifecycle == WardAlertLifecycle.active
                    ? () => _acknowledgeAlert(openList[i])
                    : null,
                onResolve: (!_isRestMode || _allowRestMutations) &&
                        openList[i].lifecycle ==
                            WardAlertLifecycle.acknowledged
                    ? () => _resolveAlert(openList[i])
                    : null,
                onViewPatient: () => Navigator.of(context).pushNamed(
                  AppRoutes.patientDetail,
                  arguments: openList[i].detailPreset,
                ),
                onViewHistory: () => Navigator.of(context).pushNamed(
                  AppRoutes.patientHistory,
                  arguments: openList[i].detailPreset,
                ),
              ),
              if (i < openList.length - 1)
                const SizedBox(height: AppSpacing.sm),
            ],
          ],
          if (resolvedList.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recently Resolved',
                    style: AppTypography.sectionTitle,
                  ),
                ),
                TextButton(
                  key: const Key('alerts_view_all_resolved_button'),
                  onPressed: () =>
                      setState(() => _selectedTab = AlertsTabSection.resolved),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.navyPrimary,
                    minimumSize: const Size(0, 44),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('View All'),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 18),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            AlertCard(
              key: ValueKey<String>(
                'recent_resolved_card_${resolvedList.first.id}',
              ),
              item: resolvedList.first,
              onViewPatient: () => Navigator.of(context).pushNamed(
                AppRoutes.patientDetail,
                arguments: resolvedList.first.detailPreset,
              ),
              onViewHistory: () => Navigator.of(context).pushNamed(
                AppRoutes.patientHistory,
                arguments: resolvedList.first.detailPreset,
              ),
            ),
          ],
        ] else ...[
          const SizedBox(height: AppSpacing.md),
          if (resolvedList.isEmpty)
            const _NoActiveAlertsCard(
              title: 'No resolved alerts',
              subtitle:
                  'Resolved patient monitoring alerts will appear here once closed.',
            )
          else
            for (var i = 0; i < resolvedList.length; i++) ...[
              AlertCard(
                key: ValueKey<String>(
                  'resolved_card_${resolvedList[i].id}',
                ),
                item: resolvedList[i],
                onViewPatient: () => Navigator.of(context).pushNamed(
                  AppRoutes.patientDetail,
                  arguments: resolvedList[i].detailPreset,
                ),
                onViewHistory: () => Navigator.of(context).pushNamed(
                  AppRoutes.patientHistory,
                  arguments: resolvedList[i].detailPreset,
                ),
              ),
              if (i < resolvedList.length - 1)
                const SizedBox(height: AppSpacing.sm),
            ],
        ],
      ],
    );
  }
}

class _AlertsHeaderBanner extends StatelessWidget {
  const _AlertsHeaderBanner();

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
            child: CustomPaint(painter: _AlertsHeaderArcPainter()),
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
              Text(
                'Alerts',
                style: AppTypography.displayTitle.copyWith(
                  color: AppColors.surfaceWhite,
                  fontSize: 24,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Review and manage patient monitoring alerts.',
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

class _AlertsSegmentedToggle extends StatelessWidget {
  const _AlertsSegmentedToggle({
    required this.selectedTab,
    required this.activeCount,
    required this.resolvedCount,
    required this.onChanged,
  });

  final AlertsTabSection selectedTab;
  final int activeCount;
  final int resolvedCount;
  final ValueChanged<AlertsTabSection> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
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
          Expanded(
            child: _SegmentButton(
              key: const Key('alerts_tab_active'),
              label: 'Active ($activeCount)',
              selected: selectedTab == AlertsTabSection.active,
              onTap: () => onChanged(AlertsTabSection.active),
            ),
          ),
          Expanded(
            child: _SegmentButton(
              key: const Key('alerts_tab_resolved'),
              label: 'Resolved ($resolvedCount)',
              selected: selectedTab == AlertsTabSection.resolved,
              onTap: () => onChanged(AlertsTabSection.resolved),
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.mustard : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.label.copyWith(
                fontSize: 14,
                color: selected ? AppColors.navyDark : AppColors.textCharcoal,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SeverityCountChip extends StatelessWidget {
  const _SeverityCountChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
    this.dotColor,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.navyPrimary : AppColors.surfaceWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          side: BorderSide(
            color: selected ? AppColors.navyPrimary : AppColors.borderDefault,
            width: AppSpacing.borderThin,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm + 2,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dotColor != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: AppTypography.caption.copyWith(
                    color:
                        selected ? AppColors.surfaceWhite : AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AlertsLoadingCard extends StatelessWidget {
  const _AlertsLoadingCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('patient_alerts_loading_card'),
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
            'Loading monitoring alerts...',
            textAlign: TextAlign.center,
            style: AppTypography.cardTitle,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Fetching active, acknowledged, and resolved ward alerts.',
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}

class _AlertsErrorCard extends StatelessWidget {
  const _AlertsErrorCard({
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
      key: const Key('alerts_error_card'),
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
                      : 'Unable to Load Alerts',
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
              key: const Key('alerts_signin_button'),
              label: 'Sign In Again',
              icon: Icons.login_rounded,
              onPressed: onSignInAgain,
            )
          else
            SentinelPrimaryButton(
              key: const Key('alerts_retry_button'),
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
            ),
        ],
      ),
    );
  }
}

class _NoActiveAlertsCard extends StatelessWidget {
  const _NoActiveAlertsCard({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('alerts_empty_card'),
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
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: AppColors.mustardSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.monitor_heart_outlined,
              size: 28,
              color: AppColors.navyPrimary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            title,
            style: AppTypography.sectionTitle,
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: AppTypography.caption,
          ),
        ],
      ),
    );
  }
}

class _AlertsHeaderArcPainter extends CustomPainter {
  const _AlertsHeaderArcPainter();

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
