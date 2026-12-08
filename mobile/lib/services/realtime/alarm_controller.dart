import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/api/api_models.dart';
import '../../models/realtime/realtime_event.dart';
import '../api/alerts_api_service.dart';
import '../api/api_exception.dart';
import 'alarm_audio_service.dart';
import 'realtime_client.dart';

typedef AlarmFeedbackCallback = Future<void> Function(ApiAlert alert);

/// Centralized real-time alarm & live telemetry coordinator matching SENTINEL-Ward's
/// backend WebSocket contract and REST alert lifecycle (`active` -> `acknowledged` -> `resolved`).
class AlarmController extends ChangeNotifier {
  AlarmController({
    required this.alertsApiService,
    required this.realtimeClient,
    AlarmAudioService? audioService,
    this.onNewAlarmFeedback,
    bool initialSoundEnabled = true,
    this.feedbackCooldown = const Duration(milliseconds: 1500),
  })  : _audioService = audioService ?? AlarmAudioService(),
        _ownedAudioService = audioService == null,
        _soundEnabled = initialSoundEnabled;

  final AlertsApiService alertsApiService;
  final RealtimeClient realtimeClient;
  final AlarmAudioService _audioService;
  final bool _ownedAudioService;
  final AlarmFeedbackCallback? onNewAlarmFeedback;
  final Duration feedbackCooldown;

  StreamSubscription<RealtimeEvent>? _eventsSub;
  Timer? _fallbackSyncTimer;
  bool _listeningStatus = false;
  bool _disposed = false;
  bool _sessionActive = false;
  bool _hasSyncedInitialAlerts = false;
  bool _hasEverConnectedStream = false;
  bool _syncInFlight = false;
  bool _syncRequestedAfterCurrent = false;
  int _sessionGeneration = 0;
  bool _soundEnabled;
  bool _warningMinimized = false;
  int? _acknowledgingAlertId;
  int? _resolvingAlertId;
  String? _actionError;
  DateTime? _lastFeedbackAt;
  bool _lastFeedbackWasCritical = false;
  RealtimeConnectionStatus _previousConnectionStatus =
      RealtimeConnectionStatus.disconnected;

  List<ApiAlert> _alerts = const [];
  final Map<int, ApiVitalReading> _latestVitalsByPatientId = {};
  final Map<int, ApiAssignedDevice> _devicesById = {};

  bool get isSessionActive => _sessionActive;
  bool get hasSyncedInitialAlerts => _hasSyncedInitialAlerts;
  bool get hasEverConnectedStream => _hasEverConnectedStream;
  bool get soundEnabled => _soundEnabled;
  bool get warningMinimized => _warningMinimized;
  int? get acknowledgingAlertId => _acknowledgingAlertId;
  int? get resolvingAlertId => _resolvingAlertId;
  String? get actionError => _actionError;
  AlarmAudioMode get currentAudioMode => _audioService.currentMode;
  RealtimeConnectionStatus get connectionStatus =>
      realtimeClient.status.value;

  List<ApiAlert> get allAlerts => _alerts;

  Map<int, ApiVitalReading> get latestVitalsByPatientId =>
      Map<int, ApiVitalReading>.unmodifiable(_latestVitalsByPatientId);

  Map<int, ApiAssignedDevice> get devicesById =>
      Map<int, ApiAssignedDevice>.unmodifiable(_devicesById);

  /// Active unhandled alarms sorted by clinical priority (critical first, then newest).
  List<ApiAlert> get activeAlarms {
    final active = _alerts
        .where((a) => a.status.trim().toLowerCase() == 'active')
        .toList();
    active.sort((a, b) {
      final aRank = a.severity.trim().toLowerCase() == 'critical' ? 0 : 1;
      final bRank = b.severity.trim().toLowerCase() == 'critical' ? 0 : 1;
      if (aRank != bRank) return aRank.compareTo(bRank);
      final aTs = (a.triggeredAt ?? a.createdAt)?.toUtc();
      final bTs = (b.triggeredAt ?? b.createdAt)?.toUtc();
      if (aTs != null && bTs != null) {
        final cmp = bTs.compareTo(aTs);
        if (cmp != 0) return cmp;
      } else if (aTs == null && bTs != null) {
        return 1;
      } else if (aTs != null && bTs == null) {
        return -1;
      }
      return b.id.compareTo(a.id);
    });
    return active;
  }

  List<ApiAlert> get activeCriticalAlarms => activeAlarms
      .where((a) => a.severity.trim().toLowerCase() == 'critical')
      .toList();

  List<ApiAlert> get activeWarningAlarms => activeAlarms
      .where((a) => a.severity.trim().toLowerCase() != 'critical')
      .toList();

  int get unhandledActiveCount => activeAlarms.length;

  /// Count of open (`active` + `acknowledged`) alerts for a specific patient.
  int openAlertCountForPatient(int patientId) {
    return _alerts
        .where(
          (a) =>
              a.patientId == patientId &&
              (a.status.trim().toLowerCase() == 'active' ||
                  a.status.trim().toLowerCase() == 'acknowledged'),
        )
        .length;
  }

  /// Starts authenticated real-time monitoring: syncs REST alerts and opens
  /// the shared `/ws` connection.
  Future<void> startSession() async {
    if (_disposed) return;
    if (!_sessionActive) {
      _sessionGeneration += 1;
    }
    _sessionActive = true;
    _bindRealtime();
    notifyListeners();

    await Future.wait([
      realtimeClient.connect(),
      syncInitialAlerts(),
    ]);
    _updateFallbackSyncTimer();
  }

  /// Ensures the shared `/ws` connection is open when returning to foreground.
  Future<void> ensureRealtimeConnected() async {
    if (_disposed || !_sessionActive) return;
    _bindRealtime();
    await realtimeClient.connect();
  }

  /// Fetches current alert snapshot from `GET /api/alerts` cleanly.
  Future<void> syncInitialAlerts() async {
    if (_disposed || !_sessionActive) return;
    if (_syncInFlight) {
      _syncRequestedAfterCurrent = true;
      return;
    }
    _syncInFlight = true;
    final syncGeneration = _sessionGeneration;
    try {
      final results = await Future.wait<AlertsPage?>([
        alertsApiService.listAlerts(limit: 200),
        alertsApiService
            .listAlerts(status: 'active', limit: 200)
            .then<AlertsPage?>((p) => p)
            .catchError((_) => null),
      ]);
      if (_disposed ||
          !_sessionActive ||
          syncGeneration != _sessionGeneration) {
        return;
      }

      final recentPage = results[0]!;
      final activePage = results[1];

      final mergedById = <int, ApiAlert>{
        for (final fetched in recentPage.alerts) fetched.id: fetched,
      };
      if (activePage != null) {
        for (final active in activePage.alerts) {
          final existingFetched = mergedById[active.id];
          if (existingFetched == null ||
              _isFresherAlert(active, existingFetched)) {
            mergedById[active.id] = active;
          }
        }
      }
      // Preserve any fresher real-time updates received while REST sync was in flight.
      for (final existing in _alerts) {
        final fetched = mergedById[existing.id];
        if (fetched == null) {
          mergedById[existing.id] = existing;
        } else if (_isFresherAlert(existing, fetched)) {
          mergedById[existing.id] = existing;
        }
      }

      _alerts = mergedById.values.toList();
      _hasSyncedInitialAlerts = true;
      _syncAudioState();
      notifyListeners();
    } catch (_) {
      // Keep running so WebSocket events still surface even if initial sync failed.
    } finally {
      _syncInFlight = false;
      final shouldSyncAgain =
          _syncRequestedAfterCurrent && !_disposed && _sessionActive;
      _syncRequestedAfterCurrent = false;
      if (shouldSyncAgain) {
        unawaited(syncInitialAlerts());
      }
    }
  }

  /// Stops real-time monitoring cleanly on logout or session expiry.
  Future<void> stopSession() async {
    if (_disposed) return;
    _sessionActive = false;
    _sessionGeneration += 1;
    _fallbackSyncTimer?.cancel();
    _fallbackSyncTimer = null;
    _hasSyncedInitialAlerts = false;
    _hasEverConnectedStream = false;
    _acknowledgingAlertId = null;
    _resolvingAlertId = null;
    _actionError = null;
    _warningMinimized = false;
    _lastFeedbackAt = null;
    _lastFeedbackWasCritical = false;
    _alerts = const [];
    _latestVitalsByPatientId.clear();
    _devicesById.clear();

    final sub = _eventsSub;
    _eventsSub = null;
    if (_listeningStatus) {
      realtimeClient.status.removeListener(_onStatusChanged);
      _listeningStatus = false;
    }

    final disconnectFuture = realtimeClient.disconnect();
    final stopAudioFuture = _audioService.stopAll();
    notifyListeners();

    await Future.wait([
      if (sub != null) sub.cancel(),
      disconnectFuture,
      stopAudioFuture,
    ]);
  }

  void toggleSound() {
    _soundEnabled = !_soundEnabled;
    _syncAudioState();
    notifyListeners();
  }

  void setWarningMinimized(bool minimized) {
    if (minimized && activeCriticalAlarms.isNotEmpty) {
      return;
    }
    if (_warningMinimized != minimized) {
      _warningMinimized = minimized;
      notifyListeners();
    }
  }

  void clearActionError() {
    if (_actionError != null) {
      _actionError = null;
      notifyListeners();
    }
  }

  /// Calls `POST /api/alerts/:id/acknowledge` and updates local alarm state.
  Future<ApiAlert?> acknowledgeAlert(int alertId, {String? note}) async {
    if (_disposed) return null;
    _actionError = null;
    _acknowledgingAlertId = alertId;
    notifyListeners();

    try {
      final updated =
          await alertsApiService.acknowledgeAlert(alertId, note: note);
      if (_disposed) return null;
      _upsertAlert(updated);
      _hasSyncedInitialAlerts = true;
      _syncAudioState();
      return updated;
    } on ApiException catch (err) {
      if (!_disposed) {
        _actionError = err.message;
      }
      return null;
    } catch (_) {
      if (!_disposed) {
        _actionError = 'Unable to acknowledge alert. Please try again.';
      }
      return null;
    } finally {
      if (!_disposed) {
        _acknowledgingAlertId = null;
        notifyListeners();
      }
    }
  }

  /// Calls `POST /api/alerts/:id/resolve` and updates local alarm state.
  Future<ApiAlert?> resolveAlert(int alertId, {String? note}) async {
    if (_disposed) return null;
    _actionError = null;
    _resolvingAlertId = alertId;
    notifyListeners();

    try {
      final updated =
          await alertsApiService.resolveAlert(alertId, note: note);
      if (_disposed) return null;
      _upsertAlert(updated);
      _hasSyncedInitialAlerts = true;
      _syncAudioState();
      return updated;
    } on ApiException catch (err) {
      if (!_disposed) {
        _actionError = err.message;
      }
      return null;
    } catch (_) {
      if (!_disposed) {
        _actionError = 'Unable to resolve alert. Please try again.';
      }
      return null;
    } finally {
      if (!_disposed) {
        _resolvingAlertId = null;
        notifyListeners();
      }
    }
  }

  /// Processes an incoming WebSocket [RealtimeEvent] identically to desktop `useAlarms`.
  @visibleForTesting
  void handleRealtimeEvent(RealtimeEvent event) {
    if (_disposed) return;

    switch (event.type) {
      case RealtimeEventType.criticalAlarm:
        final incoming = event.alert;
        if (incoming == null) return;

        final existing = _findAlertById(incoming.id);
        final bool wasAlreadyActive = existing != null &&
            existing.status.trim().toLowerCase() == 'active';

        _alerts = [
          incoming,
          ..._alerts.where((a) => a.id != incoming.id),
        ];
        _hasSyncedInitialAlerts = true;

        if (incoming.severity.trim().toLowerCase() == 'critical') {
          _warningMinimized = false;
        }
        if (!wasAlreadyActive &&
            incoming.status.trim().toLowerCase() == 'active') {
          _triggerFeedbackIfEnabled(incoming);
        }
        _syncAudioState();
        notifyListeners();

      case RealtimeEventType.alarmAcknowledged:
      case RealtimeEventType.alarmResolved:
        final updated = event.alert;
        if (updated == null) return;
        _upsertAlert(updated);
        _hasSyncedInitialAlerts = true;
        if (activeCriticalAlarms.isEmpty && activeAlarms.isEmpty) {
          _warningMinimized = false;
        }
        _syncAudioState();
        notifyListeners();

      case RealtimeEventType.vitalsUpdate:
        final vital = event.vital;
        if (vital == null) return;
        final existing = _latestVitalsByPatientId[vital.patientId];
        if (existing == null || _isNewerVital(vital, existing)) {
          _latestVitalsByPatientId[vital.patientId] = vital;
          notifyListeners();
        }

      case RealtimeEventType.deviceStatus:
        final device = event.device;
        if (device == null) return;
        _devicesById[device.id] = device;
        notifyListeners();

      case RealtimeEventType.connectionAck:
      case RealtimeEventType.unknown:
        return;
    }
  }

  void _bindRealtime() {
    _eventsSub ??= realtimeClient.events.listen(handleRealtimeEvent);
    if (!_listeningStatus) {
      _previousConnectionStatus = realtimeClient.status.value;
      if (_previousConnectionStatus == RealtimeConnectionStatus.connected) {
        _hasEverConnectedStream = true;
      }
      realtimeClient.status.addListener(_onStatusChanged);
      _listeningStatus = true;
    }
  }

  void _onStatusChanged() {
    if (_disposed) return;
    final nextStatus = realtimeClient.status.value;
    final previousStatus = _previousConnectionStatus;
    _previousConnectionStatus = nextStatus;

    if (nextStatus == RealtimeConnectionStatus.connected) {
      _hasEverConnectedStream = true;
    }

    if (_sessionActive &&
        nextStatus == RealtimeConnectionStatus.connected &&
        (previousStatus == RealtimeConnectionStatus.reconnecting ||
            previousStatus == RealtimeConnectionStatus.disconnected)) {
      unawaited(syncInitialAlerts());
    }

    _updateFallbackSyncTimer();
    notifyListeners();
  }

  void _updateFallbackSyncTimer() {
    if (_disposed || !_sessionActive) {
      _fallbackSyncTimer?.cancel();
      _fallbackSyncTimer = null;
      return;
    }
    if (realtimeClient.status.value == RealtimeConnectionStatus.connected) {
      _fallbackSyncTimer?.cancel();
      _fallbackSyncTimer = null;
      return;
    }
    _fallbackSyncTimer ??= Timer.periodic(
      const Duration(seconds: 8),
      (_) {
        if (_disposed || !_sessionActive) {
          _fallbackSyncTimer?.cancel();
          _fallbackSyncTimer = null;
          return;
        }
        unawaited(syncInitialAlerts());
      },
    );
  }

  ApiAlert? _findAlertById(int id) {
    for (final alert in _alerts) {
      if (alert.id == id) return alert;
    }
    return null;
  }

  void _upsertAlert(ApiAlert updated) {
    final index = _alerts.indexWhere((a) => a.id == updated.id);
    if (index >= 0) {
      final copy = List<ApiAlert>.from(_alerts);
      copy[index] = updated;
      _alerts = copy;
    } else {
      _alerts = [updated, ..._alerts];
    }
  }

  void _syncAudioState() {
    if (_disposed) return;
    _audioService.syncAlarmState(
      sessionActive: _sessionActive,
      soundEnabled: _soundEnabled,
      hasCritical: activeCriticalAlarms.isNotEmpty,
      hasWarning: activeWarningAlarms.isNotEmpty,
    );
  }

  void _triggerFeedbackIfEnabled(ApiAlert alert) {
    final callback = onNewAlarmFeedback;
    if (!_soundEnabled || callback == null) return;
    final bool isCritical = alert.severity.trim().toLowerCase() == 'critical';
    final bool isEscalation = isCritical && !_lastFeedbackWasCritical;
    final now = DateTime.now();
    if (!isEscalation &&
        _lastFeedbackAt != null &&
        now.difference(_lastFeedbackAt!) < feedbackCooldown) {
      return;
    }
    _lastFeedbackAt = now;
    _lastFeedbackWasCritical = isCritical;
    callback(alert);
  }

  static bool _isFresherAlert(ApiAlert candidate, ApiAlert baseline) {
    final candidateTime = candidate.updatedAt?.toUtc();
    final baselineTime = baseline.updatedAt?.toUtc();
    if (candidateTime != null && baselineTime != null) {
      return candidateTime.isAfter(baselineTime);
    }
    int statusRank(String status) {
      switch (status.trim().toLowerCase()) {
        case 'resolved':
          return 3;
        case 'acknowledged':
          return 2;
        default:
          return 1;
      }
    }

    return statusRank(candidate.status) > statusRank(baseline.status);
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

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _fallbackSyncTimer?.cancel();
    _fallbackSyncTimer = null;
    _eventsSub?.cancel();
    _eventsSub = null;
    if (_listeningStatus) {
      realtimeClient.status.removeListener(_onStatusChanged);
      _listeningStatus = false;
    }
    if (_ownedAudioService) {
      _audioService.dispose();
    }
    super.dispose();
  }
}

/// Inherited coordinator exposing [AlarmController] cleanly across routes.
class AlarmScope extends InheritedNotifier<AlarmController> {
  const AlarmScope({
    required AlarmController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static AlarmController? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AlarmScope>()?.notifier;
  }
}
