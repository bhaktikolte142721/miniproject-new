import 'package:flutter/material.dart';
import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/api/api_models.dart';
import '../../models/bed_patient.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/auth_api_service.dart';
import '../../services/api/patients_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../services/api/vitals_api_service.dart';
import '../../services/realtime/alarm_controller.dart';
import '../../widgets/bed_patient_card.dart';
import '../../widgets/sentinel_app_bar.dart';
import '../../widgets/sentinel_bottom_nav.dart';
import '../../widgets/sentinel_logout_action.dart';
import '../../widgets/sentinel_primary_button.dart';

/// Nurse-facing Patients & Beds management screen.
///
/// Loads active ward patients and latest telemetry from the authenticated REST API,
/// preserving clinical severity tiers, telemetry freshness (`LIVE`, `STALE`,
/// `NO RECENT SIGNAL`), local search, and chip filtering.
class PatientsBedsScreen extends StatefulWidget {
  const PatientsBedsScreen({
    super.key,
    this.patientsApiService,
    this.vitalsApiService,
    this.authApiService,
    this.alarmController,
    this.onLoggedOut,
    this.knownBedNumbers = const <String>[],
    this.nowProvider,
  });

  final PatientsApiService? patientsApiService;
  final VitalsApiService? vitalsApiService;
  final AuthApiService? authApiService;
  final AlarmController? alarmController;
  final VoidCallback? onLoggedOut;
  final List<String> knownBedNumbers;
  final DateTime Function()? nowProvider;

  @override
  State<PatientsBedsScreen> createState() => _PatientsBedsScreenState();
}

class _PatientsBedsScreenState extends State<PatientsBedsScreen> {
  static const int _pageSize = 100;
  static const int _maxOffset = 2000;

  late final PatientsApiService _patientsApiService;
  late final VitalsApiService _vitalsApiService;
  AuthApiService? _authApiService;
  ApiClient? _ownedClient;

  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  BedFilterOption _selectedFilter = BedFilterOption.all;

  bool _isLoading = true;
  ApiException? _error;
  List<ApiPatient> _rawPatients = const [];
  Map<int, ApiVitalReading> _restLatestVitalsByPatientId = const {};
  List<BedPatientItem> _beds = const [];
  int _activeAlertCount = 0;
  AlarmController? _alarmController;
  Map<int, ApiVitalReading> _lastAppliedLiveVitals = const {};
  int? _lastObservedAlertCount;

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

    _loadBedsData();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachAlarmController(
      widget.alarmController ?? AlarmScope.maybeOf(context),
    );
  }

  @override
  void didUpdateWidget(covariant PatientsBedsScreen oldWidget) {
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

  void _onAlarmControllerChanged() {
    if (!mounted) return;
    final didRebuild = _applyLiveVitalsIfNeeded();
    final controller = _alarmController;
    final int? nextBadgeCount =
        (controller != null && controller.hasSyncedInitialAlerts)
            ? controller.unhandledActiveCount
            : null;
    if (!didRebuild && nextBadgeCount != _lastObservedAlertCount) {
      setState(() {
        _lastObservedAlertCount = nextBadgeCount;
      });
    }
  }

  bool _applyLiveVitalsIfNeeded() {
    final controller = _alarmController;
    if (controller == null ||
        _rawPatients.isEmpty ||
        _isLoading ||
        _error != null) {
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
    final mapped = BedPatientItem.buildBedListFromPatients(
      _rawPatients,
      latestVitalsByPatientId: merged,
      knownBedNumbers: widget.knownBedNumbers,
      now: now,
    );
    final criticalCount = mapped
        .where(
          (item) =>
              item.isOccupied && item.severity == BedPatientSeverity.critical,
        )
        .length;

    setState(() {
      _lastObservedAlertCount = controller.hasSyncedInitialAlerts
          ? controller.unhandledActiveCount
          : null;
      _beds = mapped;
      _activeAlertCount = criticalCount;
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
    _searchController.dispose();
    _ownedClient?.close();
    super.dispose();
  }

  Future<void> _loadBedsData() async {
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
      final mapped = BedPatientItem.buildBedListFromPatients(
        allPatients,
        latestVitalsByPatientId: mergedVitals,
        knownBedNumbers: widget.knownBedNumbers,
        now: now,
      );

      final criticalCount = mapped
          .where(
            (item) =>
                item.isOccupied &&
                item.severity == BedPatientSeverity.critical,
          )
          .length;

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = null;
        _rawPatients = allPatients;
        _restLatestVitalsByPatientId = latestByPatientId;
        _lastAppliedLiveVitals = Map<int, ApiVitalReading>.from(liveVitals);
        _beds = mapped;
        _activeAlertCount = criticalCount;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = err;
        _beds = const [];
        _activeAlertCount = 0;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = const ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unable to load patients and beds from the monitoring server.',
        );
        _beds = const [];
        _activeAlertCount = 0;
      });
    }
  }

  String _mapErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Your session has expired or is unauthorized. Please sign in again.';
      case ApiErrorKind.forbidden:
        return 'Your account does not have permission to view patients and beds.';
      case ApiErrorKind.notFound:
        return 'Patients and beds endpoint or resource was not found.';
      case ApiErrorKind.network:
        return 'Unable to reach the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Request timed out while loading patients and beds.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
      case ApiErrorKind.conflict:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to load patients and beds right now. Please try again.';
    }
  }

  List<BedPatientItem> get _filteredBeds {
    final normalizedQuery = _searchQuery.trim().toLowerCase();

    return _beds.where((item) {
      final bool matchesFilter;
      switch (_selectedFilter) {
        case BedFilterOption.all:
          matchesFilter = true;
        case BedFilterOption.occupied:
          matchesFilter = item.isOccupied;
        case BedFilterOption.available:
          matchesFilter = item.isAvailable;
        case BedFilterOption.critical:
          matchesFilter =
              item.isOccupied && item.severity == BedPatientSeverity.critical;
        case BedFilterOption.attention:
          matchesFilter =
              item.isOccupied && item.severity == BedPatientSeverity.attention;
        case BedFilterOption.noSignal:
          matchesFilter = item.isOccupied &&
              (item.freshness == BedTelemetryFreshness.noRecentSignal ||
                  item.severity == BedPatientSeverity.noSignal);
      }

      if (!matchesFilter) return false;
      if (normalizedQuery.isEmpty) return true;

      final nameMatch =
          (item.patientName ?? '').toLowerCase().contains(normalizedQuery);
      final idMatch =
          (item.patientId ?? '').toLowerCase().contains(normalizedQuery);
      final bedMatch = item.bedNumber.toLowerCase().contains(normalizedQuery);
      final wardMatch =
          (item.ward ?? '').toLowerCase().contains(normalizedQuery);

      return nameMatch || idMatch || bedMatch || wardMatch;
    }).toList();
  }

  void _handleTabSelected(SentinelNavTab tab) {
    switch (tab) {
      case SentinelNavTab.liveWard:
        Navigator.of(context).pushReplacementNamed(AppRoutes.liveWard);
      case SentinelNavTab.patientsBeds:
        return;
      case SentinelNavTab.alerts:
        Navigator.of(context).pushReplacementNamed(AppRoutes.alerts);
      case SentinelNavTab.patientHistory:
        Navigator.of(context).pushReplacementNamed(AppRoutes.patientHistory);
      case SentinelNavTab.nurseActivity:
        Navigator.of(context).pushReplacementNamed(AppRoutes.nurseActivity);
    }
  }

  void _openPatientDetail(BedPatientItem item) {
    if (!item.isOccupied) return;
    Navigator.of(context).pushNamed(
      AppRoutes.patientDetail,
      arguments: item,
    );
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedFilter = BedFilterOption.all;
    });
  }

  Key _cardKeyForItem(
    BedPatientItem item,
    int index,
    Map<String, int> bedCounts,
  ) {
    final count = bedCounts[item.bedNumber] ?? 0;
    if (count <= 1) {
      return ValueKey<String>('bed_card_${item.bedNumber}');
    }
    return ValueKey<String>(
      'bed_card_${item.bedNumber}_${item.backendPatientId ?? item.patientId ?? index}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final alarmController =
        _alarmController ?? AlarmScope.maybeOf(context);
    final int effectiveAlertCount =
        (alarmController != null && alarmController.hasSyncedInitialAlerts)
            ? alarmController.unhandledActiveCount
            : _activeAlertCount;

    final filteredBeds = _filteredBeds;
    final bedCounts = <String, int>{};
    for (final bed in filteredBeds) {
      bedCounts[bed.bedNumber] = (bedCounts[bed.bedNumber] ?? 0) + 1;
    }

    return Scaffold(
      backgroundColor: AppColors.navyPrimary,
      appBar: SentinelAppBar(
        title: 'SENTINEL-Ward',
        subtitle: 'Wireless Patient Vitals Monitoring',
        showBrandAccent: false,
        leading: IconButton(
          tooltip: 'Return to Live Ward',
          constraints: const BoxConstraints(
            minWidth: AppSpacing.minTouchTarget,
            minHeight: AppSpacing.minTouchTarget,
          ),
          icon: const Icon(Icons.menu_rounded, color: AppColors.textOnNavy),
          onPressed: () =>
              Navigator.of(context).pushReplacementNamed(AppRoutes.liveWard),
        ),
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
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PatientsHeaderSection(
              searchController: _searchController,
              searchQuery: _searchQuery,
              selectedFilter: _selectedFilter,
              onSearchChanged: (value) => setState(() => _searchQuery = value),
              onClearSearch: () {
                _searchController.clear();
                setState(() => _searchQuery = '');
              },
              onFilterSelected: (filter) =>
                  setState(() => _selectedFilter = filter),
            ),
            Expanded(
              child: _buildBodyContent(filteredBeds, bedCounts),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SentinelBottomNav(
        currentTab: SentinelNavTab.patientsBeds,
        activeAlertCount: effectiveAlertCount,
        onTabSelected: _handleTabSelected,
      ),
    );
  }

  Widget _buildBodyContent(
    List<BedPatientItem> filteredBeds,
    Map<String, int> bedCounts,
  ) {
    if (_isLoading) {
      return const _BedsLoadingState();
    }

    if (_error != null) {
      return _BedsErrorState(
        message: _mapErrorMessage(_error!),
        isUnauthorized: _error!.isUnauthorized,
        onRetry: _loadBedsData,
        onSignInAgain: () =>
            Navigator.of(context).pushReplacementNamed(AppRoutes.login),
      );
    }

    if (_beds.isEmpty) {
      return _BedsEmptyState(onRefresh: _loadBedsData);
    }

    if (filteredBeds.isEmpty) {
      return _EmptyBedFilterState(onReset: _resetFilters);
    }

    return ListView.separated(
      key: const Key('patients_bed_list'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenHorizontal,
        AppSpacing.xs,
        AppSpacing.screenHorizontal,
        AppSpacing.lg,
      ),
      itemCount: filteredBeds.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final item = filteredBeds[index];
        return BedPatientCard(
          key: _cardKeyForItem(item, index, bedCounts),
          item: item,
          onViewPatient:
              item.isOccupied ? () => _openPatientDetail(item) : null,
        );
      },
    );
  }
}

class _PatientsHeaderSection extends StatelessWidget {
  const _PatientsHeaderSection({
    required this.searchController,
    required this.searchQuery,
    required this.selectedFilter,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.onFilterSelected,
  });

  final TextEditingController searchController;
  final String searchQuery;
  final BedFilterOption selectedFilter;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final ValueChanged<BedFilterOption> onFilterSelected;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        const Positioned(
          top: 0,
          right: 0,
          width: 170,
          height: 58,
          child: IgnorePointer(
            child: CustomPaint(painter: _HeaderRightArcPainter()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenHorizontal,
            AppSpacing.sm,
            AppSpacing.screenHorizontal,
            AppSpacing.xs,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.bed_outlined,
                    size: 26,
                    color: AppColors.mustard,
                  ),
                  const SizedBox(width: AppSpacing.xs + 2),
                  Expanded(
                    child: Text(
                      'Patients & Beds',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.displayTitle.copyWith(
                        color: AppColors.surfaceWhite,
                        fontSize: 22,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                key: const Key('patients_search_field'),
                controller: searchController,
                onChanged: onSearchChanged,
                textInputAction: TextInputAction.search,
                style: AppTypography.body.copyWith(color: AppColors.textCharcoal),
                decoration: InputDecoration(
                  hintText: 'Search patient...',
                  hintStyle: AppTypography.body.copyWith(
                    color: AppColors.textMuted,
                  ),
                  filled: true,
                  fillColor: AppColors.creamBackground,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  constraints: const BoxConstraints(
                    minHeight: AppSpacing.inputHeight,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 22,
                    color: AppColors.textCharcoal,
                  ),
                  suffixIcon: searchQuery.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          constraints: const BoxConstraints(
                            minWidth: AppSpacing.minTouchTarget,
                            minHeight: AppSpacing.minTouchTarget,
                          ),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: AppColors.textSecondary,
                          ),
                          onPressed: onClearSearch,
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    borderSide: const BorderSide(
                      color: AppColors.mustard,
                      width: AppSpacing.borderFocus,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                height: AppSpacing.minTouchTarget,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < BedFilterOption.values.length; i++) ...[
                        _FilterPill(
                          option: BedFilterOption.values[i],
                          isSelected:
                              BedFilterOption.values[i] == selectedFilter,
                          onTap: () =>
                              onFilterSelected(BedFilterOption.values[i]),
                        ),
                        if (i < BedFilterOption.values.length - 1)
                          const SizedBox(width: AppSpacing.xs),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.option,
    required this.isSelected,
    required this.onTap,
  });

  final BedFilterOption option;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Filter by ${option.label}',
      child: Material(
        color: isSelected ? AppColors.mustard : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          side: BorderSide(
            color: isSelected
                ? AppColors.mustard
                : AppColors.creamBackground.withValues(alpha: 0.72),
            width: 1.2,
          ),
        ),
        child: InkWell(
          key: ValueKey<String>('bed_filter_${option.name}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 38),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm + 2,
                vertical: AppSpacing.xs,
              ),
              child: Center(
                child: Text(
                  option.label,
                  style: AppTypography.label.copyWith(
                    fontSize: 13,
                    color:
                        isSelected ? AppColors.navyDark : AppColors.surfaceWhite,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BedsLoadingState extends StatelessWidget {
  const _BedsLoadingState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patients_beds_loading_card'),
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
                'Loading patients & beds...',
                textAlign: TextAlign.center,
                style: AppTypography.cardTitle,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Fetching active ward patients and bed occupancy.',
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

class _BedsEmptyState extends StatelessWidget {
  const _BedsEmptyState({required this.onRefresh});

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patients_beds_empty_card'),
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
              const Icon(
                Icons.bed_outlined,
                size: 34,
                color: AppColors.navyPrimary,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No active patients or beds found',
                textAlign: TextAlign.center,
                style: AppTypography.cardTitle,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Active ward patients and assigned beds will appear here.',
                textAlign: TextAlign.center,
                style: AppTypography.caption,
              ),
              const SizedBox(height: AppSpacing.md),
              SentinelPrimaryButton(
                key: const Key('patients_beds_refresh_button'),
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                onPressed: onRefresh,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BedsErrorState extends StatelessWidget {
  const _BedsErrorState({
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.screenHorizontal),
        child: Container(
          key: const Key('patients_beds_error_card'),
          width: double.infinity,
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
                      'Unable to Load Patients & Beds',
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
                  key: const Key('patients_beds_signin_button'),
                  label: 'Sign In Again',
                  icon: Icons.login_rounded,
                  onPressed: onSignInAgain,
                )
              else
                SentinelPrimaryButton(
                  key: const Key('patients_beds_retry_button'),
                  label: 'Retry',
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBedFilterState extends StatelessWidget {
  const _EmptyBedFilterState({required this.onReset});

  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.bed_outlined,
              size: 36,
              color: AppColors.mustard,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'No beds match the selected filter.',
              textAlign: TextAlign.center,
              style: AppTypography.sectionTitle.copyWith(
                color: AppColors.surfaceWhite,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: onReset,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.mustard,
                side: const BorderSide(color: AppColors.mustard),
              ),
              child: const Text('Reset Filters'),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderRightArcPainter extends CustomPainter {
  const _HeaderRightArcPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.mustard
      ..style = PaintingStyle.fill;

    final path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height * 0.72)
      ..cubicTo(
        size.width * 0.65,
        size.height * 0.85,
        size.width * 0.30,
        size.height * 0.92,
        0,
        size.height * 0.94,
      )
      ..cubicTo(
        size.width * 0.38,
        size.height * 0.78,
        size.width * 0.75,
        size.height * 0.45,
        size.width,
        0,
      )
      ..close();

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
