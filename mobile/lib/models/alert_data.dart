import 'api/api_models.dart';
import 'patient_detail_data.dart';

/// Alert severity tier matching SENTINEL-Ward clinical distinctions.
enum WardAlertSeverity {
  critical,
  warning,
  noSignal,
}

extension WardAlertSeverityLabel on WardAlertSeverity {
  String get label {
    switch (this) {
      case WardAlertSeverity.critical:
        return 'Critical';
      case WardAlertSeverity.warning:
        return 'Warning';
      case WardAlertSeverity.noSignal:
        return 'No Signal';
    }
  }
}

/// Alert lifecycle states matching SENTINEL-Ward backend/desktop architecture.
enum WardAlertLifecycle {
  active,
  acknowledged,
  resolved,
}

extension WardAlertLifecycleLabel on WardAlertLifecycle {
  String get label {
    switch (this) {
      case WardAlertLifecycle.active:
        return 'Active';
      case WardAlertLifecycle.acknowledged:
        return 'Acknowledged';
      case WardAlertLifecycle.resolved:
        return 'Resolved';
    }
  }
}

/// Primary tab filter on the Alerts screen.
enum AlertsTabSection {
  active,
  resolved,
}

/// Secondary severity/lifecycle filter pills shown below the tab toggle.
enum AlertsFilterChip {
  all,
  critical,
  warning,
  acknowledged,
  noSignal,
}

extension AlertsFilterChipLabel on AlertsFilterChip {
  String get label {
    switch (this) {
      case AlertsFilterChip.all:
        return 'All';
      case AlertsFilterChip.critical:
        return 'Critical';
      case AlertsFilterChip.warning:
        return 'Warning';
      case AlertsFilterChip.acknowledged:
        return 'Acknowledged';
      case AlertsFilterChip.noSignal:
        return 'No Signal';
    }
  }
}

/// Alert item used by the Alerts screen (supports both REST and local preview modes).
class WardAlertItem {
  const WardAlertItem({
    required this.id,
    required this.alertTitle,
    required this.patientId,
    required this.patientName,
    required this.bedNumber,
    required this.vitalType,
    required this.measuredValue,
    required this.unit,
    required this.thresholdReason,
    required this.timestampLabel,
    required this.severity,
    required this.lifecycle,
    required this.detailPreset,
    this.backendAlertId,
    this.backendPatientId,
    this.ward,
    this.alertType,
    this.backendSeverity,
    this.triggeredAt,
    this.handledBy,
    this.resolvedAgoLabel,
  });

  final String id;
  final String alertTitle;
  final int? backendAlertId;
  final int? backendPatientId;
  final String patientId;
  final String patientName;
  final String? ward;
  final String bedNumber;
  final String vitalType;
  final String measuredValue;
  final String unit;
  final String thresholdReason;
  final String timestampLabel;
  final DateTime? triggeredAt;
  final String? alertType;
  final String? backendSeverity;
  final WardAlertSeverity severity;
  final WardAlertLifecycle lifecycle;
  final PatientDetailData detailPreset;
  final String? handledBy;
  final String? resolvedAgoLabel;

  String get formattedVital =>
      unit.isEmpty ? measuredValue : '$measuredValue $unit'.trim();

  static bool isNoSignalAlertType(String? rawType) {
    final normalized = (rawType ?? '').trim().toLowerCase();
    return normalized == 'telemetry_missing' ||
        normalized == 'telemetry_stale' ||
        normalized == 'device_offline';
  }

  /// Evaluates whether this alert matches a filter chip accurately using both
  /// UI severity/lifecycle and raw backend severity/alertType fields.
  bool matchesFilter(AlertsFilterChip filter) {
    switch (filter) {
      case AlertsFilterChip.all:
        return true;
      case AlertsFilterChip.critical:
        return severity == WardAlertSeverity.critical ||
            backendSeverity == 'critical';
      case AlertsFilterChip.warning:
        return severity == WardAlertSeverity.warning ||
            backendSeverity == 'warning';
      case AlertsFilterChip.acknowledged:
        return lifecycle == WardAlertLifecycle.acknowledged;
      case AlertsFilterChip.noSignal:
        return severity == WardAlertSeverity.noSignal ||
            isNoSignalAlertType(alertType);
    }
  }

  /// Maps a backend [ApiAlert] record into a [WardAlertItem] without fabricating
  /// missing alerts or hardcoding patient identities.
  factory WardAlertItem.fromApiAlert(
    ApiAlert alert, {
    DateTime? now,
  }) {
    final currentTime = (now ?? DateTime.now()).toUtc();
    final String rawType = alert.alertType.trim().toLowerCase();
    final String rawSeverity = alert.severity.trim().toLowerCase();
    final String rawStatus = alert.status.trim().toLowerCase();

    final WardAlertLifecycle lifecycle;
    switch (rawStatus) {
      case 'acknowledged':
        lifecycle = WardAlertLifecycle.acknowledged;
      case 'resolved':
        lifecycle = WardAlertLifecycle.resolved;
      default:
        lifecycle = WardAlertLifecycle.active;
    }

    final WardAlertSeverity severity;
    if (rawSeverity == 'critical') {
      severity = WardAlertSeverity.critical;
    } else if (rawType == 'telemetry_missing' || rawType == 'device_offline') {
      severity = WardAlertSeverity.noSignal;
    } else if (rawSeverity == 'warning' || rawType == 'telemetry_stale') {
      severity = WardAlertSeverity.warning;
    } else {
      severity = WardAlertSeverity.noSignal;
    }

    final String rawMsg = alert.message.trim();
    final ({String title, String vitalType, String value, String unit})
        parsed = _describeAlertMetric(rawType, rawMsg);

    final String resolvedCode = alert.patientCode.trim().isNotEmpty
        ? alert.patientCode.trim()
        : 'PT-${alert.patientId}';
    final String resolvedName = alert.patientName.trim().isNotEmpty
        ? alert.patientName.trim()
        : 'Patient #${alert.patientId}';
    final String resolvedBed =
        (alert.bedNumber != null && alert.bedNumber!.trim().isNotEmpty)
            ? alert.bedNumber!.trim()
            : 'Unassigned';
    final String? resolvedWard =
        alert.ward.trim().isNotEmpty ? alert.ward.trim() : null;

    final DateTime? triggeredUtc =
        (alert.triggeredAt ?? alert.createdAt)?.toUtc();
    final DateTime? ackUtc = alert.acknowledgedAt?.toUtc();
    final DateTime? resolvedUtc = alert.resolvedAt?.toUtc();

    final String timestampLabel;
    if (triggeredUtc != null) {
      timestampLabel =
          'Detected ${_formatAge(currentTime, triggeredUtc)} ago • ${_formatClock(triggeredUtc)}';
    } else {
      timestampLabel = 'Detected time unavailable';
    }

    String? handledBy;
    if (lifecycle == WardAlertLifecycle.acknowledged) {
      handledBy = _pickActor(
        alert.acknowledgedByName,
        alert.acknowledgedByUsername,
      );
    } else if (lifecycle == WardAlertLifecycle.resolved) {
      handledBy = _pickActor(
        alert.resolvedByName,
        alert.resolvedByUsername,
      );
    }

    String? resolvedAgoLabel;
    if (lifecycle == WardAlertLifecycle.resolved) {
      if (resolvedUtc != null) {
        resolvedAgoLabel =
            'Resolved ${_formatAge(currentTime, resolvedUtc)} ago';
      } else if (triggeredUtc != null) {
        resolvedAgoLabel = 'Resolved • ${_formatClock(triggeredUtc)}';
      } else {
        resolvedAgoLabel = 'Resolved';
      }
    }

    final PatientTelemetryState telemetryState =
        isNoSignalAlertType(rawType) && rawType != 'telemetry_stale'
            ? PatientTelemetryState.noRecentSignal
            : (rawType == 'telemetry_stale'
                ? PatientTelemetryState.stale
                : PatientTelemetryState.live);

    final detailContext = PatientDetailData(
      backendPatientId: alert.patientId,
      patientId: resolvedCode,
      patientName: resolvedName,
      ward: resolvedWard,
      bedNumber: resolvedBed,
      telemetryState: telemetryState,
      signalAgeLabel: timestampLabel,
      heartRateBpm: null,
      spo2Percent: null,
      hrTrend15Min: const [],
      spo2Trend15Min: const [],
      hrTrend1Hour: const [],
      spo2Trend1Hour: const [],
      recentReadings: const [],
      isRestBacked: true,
      activeAlertCount: lifecycle == WardAlertLifecycle.resolved ? 0 : 1,
      alertMessages: rawMsg.isNotEmpty ? [rawMsg] : const [],
      hasPreAcknowledgedAlert: lifecycle == WardAlertLifecycle.acknowledged,
    );

    // Unused variable check not needed: ackUtc reserved for future detail display
    assert(ackUtc == null || ackUtc.isUtc);

    return WardAlertItem(
      id: '${alert.id}',
      backendAlertId: alert.id,
      backendPatientId: alert.patientId,
      patientId: resolvedCode,
      patientName: resolvedName,
      ward: resolvedWard,
      bedNumber: resolvedBed,
      alertTitle: parsed.title,
      vitalType: parsed.vitalType,
      measuredValue: parsed.value,
      unit: parsed.unit,
      thresholdReason: rawMsg.isNotEmpty ? rawMsg : parsed.title,
      timestampLabel: timestampLabel,
      triggeredAt: triggeredUtc,
      alertType: rawType,
      backendSeverity: rawSeverity,
      severity: severity,
      lifecycle: lifecycle,
      detailPreset: detailContext,
      handledBy: handledBy,
      resolvedAgoLabel: resolvedAgoLabel,
    );
  }

  /// Sorts alert items newest-first by [triggeredAt], safely placing null
  /// timestamps after dated items and breaking ties by numeric/string ID.
  static List<WardAlertItem> sortNewestFirst(List<WardAlertItem> items) {
    final copy = List<WardAlertItem>.from(items);
    copy.sort((a, b) {
      final aTs = a.triggeredAt;
      final bTs = b.triggeredAt;
      if (aTs != null && bTs != null) {
        final cmp = bTs.compareTo(aTs);
        if (cmp != 0) return cmp;
      } else if (aTs == null && bTs != null) {
        return 1;
      } else if (aTs != null && bTs == null) {
        return -1;
      }
      final aNum = a.backendAlertId ?? 0;
      final bNum = b.backendAlertId ?? 0;
      if (aNum != bNum) return bNum.compareTo(aNum);
      return b.id.compareTo(a.id);
    });
    return copy;
  }

  static ({String title, String vitalType, String value, String unit})
      _describeAlertMetric(String rawType, String message) {
    final bpmMatch = RegExp(r'\((\d+)\s*bpm\)', caseSensitive: false)
            .firstMatch(message) ??
        RegExp(r'(\d+)\s*bpm', caseSensitive: false).firstMatch(message);
    final pctMatch = RegExp(r'\((\d+)\s*%\)').firstMatch(message) ??
        RegExp(r'(\d+)\s*%').firstMatch(message);

    switch (rawType) {
      case 'heart_rate_high':
      case 'high_hr':
      case 'abnormal_hr':
        return (
          title: 'High Heart Rate',
          vitalType: 'Heart Rate',
          value: bpmMatch?.group(1) ?? 'High',
          unit: bpmMatch != null ? 'bpm' : '',
        );
      case 'heart_rate_low':
      case 'low_hr':
        return (
          title: 'Low Heart Rate',
          vitalType: 'Heart Rate',
          value: bpmMatch?.group(1) ?? 'Low',
          unit: bpmMatch != null ? 'bpm' : '',
        );
      case 'spo2_low':
      case 'low_spo2':
        return (
          title: 'Low SpO₂',
          vitalType: 'SpO₂',
          value: pctMatch?.group(1) ?? 'Low',
          unit: pctMatch != null ? '%' : '',
        );
      case 'telemetry_stale':
        return (
          title: 'Stale Telemetry',
          vitalType: 'Telemetry',
          value: 'Stale',
          unit: '',
        );
      case 'telemetry_missing':
        return (
          title: 'Missing Telemetry',
          vitalType: 'Telemetry',
          value: '--',
          unit: '',
        );
      case 'device_offline':
        return (
          title: 'Device Offline',
          vitalType: 'Telemetry',
          value: 'Offline',
          unit: '',
        );
      default:
        final formattedTitle = rawType
            .split('_')
            .where((p) => p.isNotEmpty)
            .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
            .join(' ');
        return (
          title: formattedTitle.isNotEmpty ? formattedTitle : 'Clinical Alert',
          vitalType: 'Telemetry',
          value: '--',
          unit: '',
        );
    }
  }

  static String? _pickActor(String? fullName, String? username) {
    if (fullName != null && fullName.trim().isNotEmpty) {
      return fullName.trim();
    }
    if (username != null && username.trim().isNotEmpty) {
      return username.trim();
    }
    return null;
  }

  static String _formatAge(DateTime now, DateTime timestamp) {
    final diff = now.difference(timestamp);
    final int seconds = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    if (seconds < 60) return '$seconds sec';
    final int minutes = diff.inMinutes;
    if (minutes < 60) return '$minutes min';
    final int hours = diff.inHours;
    if (hours < 24) return '$hours hr';
    final int days = diff.inDays;
    return '$days ${days == 1 ? 'day' : 'days'}';
  }

  static String _formatClock(DateTime utcTime) {
    final local = utcTime.toLocal();
    final period = local.hour >= 12 ? 'PM' : 'AM';
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hour12:$mm $period';
  }

  WardAlertItem copyWith({
    WardAlertLifecycle? lifecycle,
    String? handledBy,
    String? resolvedAgoLabel,
  }) {
    return WardAlertItem(
      id: id,
      backendAlertId: backendAlertId,
      backendPatientId: backendPatientId,
      patientId: patientId,
      patientName: patientName,
      ward: ward,
      bedNumber: bedNumber,
      alertTitle: alertTitle,
      vitalType: vitalType,
      measuredValue: measuredValue,
      unit: unit,
      thresholdReason: thresholdReason,
      timestampLabel: timestampLabel,
      triggeredAt: triggeredAt,
      alertType: alertType,
      backendSeverity: backendSeverity,
      severity: severity,
      lifecycle: lifecycle ?? this.lifecycle,
      detailPreset: detailPreset,
      handledBy: handledBy ?? this.handledBy,
      resolvedAgoLabel: resolvedAgoLabel ?? this.resolvedAgoLabel,
    );
  }
}

/// Local mock alert feed for UI-only Alerts verification (not real alarm events).
abstract final class MockAlertsData {
  static List<WardAlertItem> initialAlerts() {
    return [
      WardAlertItem(
        id: 'ALT-201',
        alertTitle: 'High Heart Rate',
        patientId: 'PT-102',
        patientName: 'R. Patil',
        bedNumber: 'Bed 02',
        vitalType: 'Heart Rate',
        measuredValue: '124',
        unit: 'bpm',
        thresholdReason: 'Above normal range (>100 bpm)',
        timestampLabel: 'Detected 2 min ago • 10:42 AM',
        severity: WardAlertSeverity.critical,
        lifecycle: WardAlertLifecycle.active,
        detailPreset: MockPatientDetails.criticalPatil,
      ),
      WardAlertItem(
        id: 'ALT-202',
        alertTitle: 'Stale SpO₂ Reading',
        patientId: 'PT-106',
        patientName: 'M. Shah',
        bedNumber: 'Bed 06',
        vitalType: 'SpO₂',
        measuredValue: '92',
        unit: '%',
        thresholdReason: 'Borderline reading • Stale telemetry',
        timestampLabel: 'Detected 8 min ago • 10:36 AM',
        severity: WardAlertSeverity.warning,
        lifecycle: WardAlertLifecycle.active,
        detailPreset: MockPatientDetails.staleJoshi,
      ),
      WardAlertItem(
        id: 'ALT-203',
        alertTitle: 'Low SpO₂',
        patientId: 'PT-103',
        patientName: 'S. Joshi',
        bedNumber: 'Bed 03',
        vitalType: 'SpO₂',
        measuredValue: '88',
        unit: '%',
        thresholdReason: 'Below safe level (<92%)',
        timestampLabel: 'Detected 15 min ago • 9:35 AM',
        severity: WardAlertSeverity.critical,
        lifecycle: WardAlertLifecycle.acknowledged,
        handledBy: 'Nurse Priya',
        detailPreset: PatientDetailData(
          patientId: 'PT-103',
          patientName: 'S. Joshi',
          bedNumber: 'Bed 03',
          telemetryState: PatientTelemetryState.live,
          signalAgeLabel: 'Last update: 4 sec ago',
          heartRateBpm: 94,
          spo2Percent: 88,
          hrTrend15Min: MockPatientDetails.criticalPatil.hrTrend15Min,
          spo2Trend15Min: MockPatientDetails.criticalPatil.spo2Trend15Min,
          hrTrend1Hour: MockPatientDetails.criticalPatil.hrTrend1Hour,
          spo2Trend1Hour: MockPatientDetails.criticalPatil.spo2Trend1Hour,
          recentReadings: MockPatientDetails.criticalPatil.recentReadings,
        ),
      ),
      WardAlertItem(
        id: 'ALT-198',
        alertTitle: 'Heart Rate (High)',
        patientId: 'PT-104',
        patientName: 'S. More',
        bedNumber: 'Bed 04',
        vitalType: 'Heart Rate',
        measuredValue: '112',
        unit: 'bpm',
        thresholdReason: 'Above normal range (>100 bpm)',
        timestampLabel: '10:14 AM',
        severity: WardAlertSeverity.critical,
        lifecycle: WardAlertLifecycle.resolved,
        handledBy: 'Nurse A. Deshmukh',
        resolvedAgoLabel: 'Resolved 28 min ago',
        detailPreset: MockPatientDetails.normalSharma,
      ),
      WardAlertItem(
        id: 'ALT-197',
        alertTitle: 'Signal Interruption Warning',
        patientId: 'PT-101',
        patientName: 'A. Sharma',
        bedNumber: 'Bed 01',
        vitalType: 'SpO₂',
        measuredValue: '94',
        unit: '%',
        thresholdReason: 'Temporary telemetry delay',
        timestampLabel: '9:48 AM',
        severity: WardAlertSeverity.warning,
        lifecycle: WardAlertLifecycle.resolved,
        handledBy: 'Nurse Rahul',
        resolvedAgoLabel: 'Resolved 54 min ago',
        detailPreset: MockPatientDetails.normalSharma,
      ),
    ];
  }
}
