import 'api/api_models.dart';

/// Action categories recorded in the SENTINEL-Ward nurse audit timeline.
enum NurseActivityType {
  alertTriggered,
  alertAcknowledged,
  alertResolved,
  patientViewed,
  patientHistoryViewed,
  notesUpdated,
  vitalsReviewed,
  alertsViewed,
  nurseLoggedIn,
}

extension NurseActivityTypeMeta on NurseActivityType {
  String get filterGroup {
    switch (this) {
      case NurseActivityType.alertTriggered:
      case NurseActivityType.alertAcknowledged:
      case NurseActivityType.alertResolved:
      case NurseActivityType.alertsViewed:
        return 'Alerts';
      case NurseActivityType.patientViewed:
      case NurseActivityType.patientHistoryViewed:
      case NurseActivityType.vitalsReviewed:
        return 'Patients';
      case NurseActivityType.notesUpdated:
        return 'Notes';
      case NurseActivityType.nurseLoggedIn:
        return 'System';
    }
  }
}

/// Visual status emphasis for an activity record.
enum NurseActivityStatus {
  criticalAction,
  resolvedSuccess,
  informational,
}

/// Local UI date filter values for Nurse Activity.
enum ActivityDateFilter {
  allDates,
  today,
  yesterday,
  emptyRange,
}

extension ActivityDateFilterLabel on ActivityDateFilter {
  String get label {
    switch (this) {
      case ActivityDateFilter.allDates:
        return 'All Dates';
      case ActivityDateFilter.today:
        return 'Today';
      case ActivityDateFilter.yesterday:
        return 'Yesterday';
      case ActivityDateFilter.emptyRange:
        return 'No Data';
    }
  }
}

/// Local UI action category filter values for Nurse Activity.
enum ActivityActionFilter {
  allActions,
  alerts,
  patients,
  notes,
  system,
}

extension ActivityActionFilterLabel on ActivityActionFilter {
  String get label {
    switch (this) {
      case ActivityActionFilter.allActions:
        return 'All Actions';
      case ActivityActionFilter.alerts:
        return 'Alerts';
      case ActivityActionFilter.patients:
        return 'Patients';
      case ActivityActionFilter.notes:
        return 'Notes';
      case ActivityActionFilter.system:
        return 'System';
    }
  }
}

/// Read-only model representing a single nurse audit trail record.
class NurseActivityItem {
  const NurseActivityItem({
    required this.id,
    required this.activityType,
    required this.actionTitle,
    required this.userName,
    required this.timestampLabel,
    required this.dateGroup,
    required this.status,
    this.backendId,
    this.occurredAt,
    this.patientId,
    this.patientName,
    this.bedNumber,
    this.description,
  });

  final String id;
  final int? backendId;
  final DateTime? occurredAt;
  final NurseActivityType activityType;
  final String actionTitle;
  final String userName;
  final String timestampLabel;
  final ActivityDateFilter dateGroup;
  final NurseActivityStatus status;
  final String? patientId;
  final String? patientName;
  final String? bedNumber;
  final String? description;

  bool get hasPatientContext => patientName != null && bedNumber != null;

  /// Label used in the Patient filter dropdown (works even if backend omits patientName).
  String? get patientFilterLabel => patientName ?? patientId;

  /// Maps an authenticated REST [ApiActivityLog] record into [NurseActivityItem].
  factory NurseActivityItem.fromApiActivityLog(
    ApiActivityLog log, {
    DateTime? now,
  }) {
    final currentTime = (now ?? DateTime.now()).toUtc();
    final DateTime? occurredUtc = log.occurredAt?.toUtc();
    final Map<String, dynamic> meta = log.metadata ?? const <String, dynamic>{};

    final String rawAction = log.action.trim().toLowerCase();
    final String rawEntity = (log.entityType ?? '').trim().toLowerCase();

    final String userName = (log.userFullName != null &&
            log.userFullName!.trim().isNotEmpty)
        ? log.userFullName!.trim()
        : ((log.username != null && log.username!.trim().isNotEmpty)
            ? log.username!.trim()
            : 'System');

    final String? patientCode = (log.patientCode != null &&
            log.patientCode!.trim().isNotEmpty)
        ? log.patientCode!.trim()
        : (_metaString(meta, 'patientCode') ??
            (log.patientId != null ? 'PT-${log.patientId}' : null));
    final String? patientName = _metaString(meta, 'patientName') ??
        _metaString(meta, 'fullName');
    final String? bedNumber = _metaString(meta, 'bedNumber');

    final ({
      NurseActivityType type,
      String title,
      NurseActivityStatus status,
    }) actionInfo = _mapAction(rawAction, rawEntity, meta);

    final String? description = _buildDescription(
      log: log,
      meta: meta,
      patientName: patientName,
      patientCode: patientCode,
      bedNumber: bedNumber,
    );

    final ({ActivityDateFilter group, String label}) timing =
        _formatTiming(currentTime, occurredUtc);

    return NurseActivityItem(
      id: '${log.id}',
      backendId: log.id,
      occurredAt: occurredUtc,
      activityType: actionInfo.type,
      actionTitle: actionInfo.title,
      userName: userName,
      patientId: patientCode,
      patientName: patientName,
      bedNumber: bedNumber,
      timestampLabel: timing.label,
      dateGroup: timing.group,
      status: actionInfo.status,
      description: description,
    );
  }

  /// Sorts activity items newest-first (matching audit timeline convention),
  /// safely placing missing timestamps last and breaking ties by ID.
  static List<NurseActivityItem> sortNewestFirst(List<NurseActivityItem> items) {
    final copy = List<NurseActivityItem>.from(items);
    copy.sort((a, b) {
      final aTs = a.occurredAt;
      final bTs = b.occurredAt;
      if (aTs != null && bTs != null) {
        final cmp = bTs.compareTo(aTs);
        if (cmp != 0) return cmp;
      } else if (aTs == null && bTs != null) {
        return 1;
      } else if (aTs != null && bTs == null) {
        return -1;
      }
      final aId = a.backendId ?? 0;
      final bId = b.backendId ?? 0;
      if (aId != bId) return bId.compareTo(aId);
      return b.id.compareTo(a.id);
    });
    return copy;
  }

  static ({NurseActivityType type, String title, NurseActivityStatus status})
      _mapAction(
    String rawAction,
    String rawEntity,
    Map<String, dynamic> meta,
  ) {
    final String? metaSeverity = _metaString(meta, 'severity')?.toLowerCase();
    final bool isCritical = metaSeverity == 'critical';

    switch (rawAction) {
      case 'alert_acknowledged':
        return (
          type: NurseActivityType.alertAcknowledged,
          title: isCritical
              ? 'Acknowledged Critical Alert'
              : 'Acknowledged Alert',
          status: NurseActivityStatus.criticalAction,
        );
      case 'alert_resolved':
        return (
          type: NurseActivityType.alertResolved,
          title: 'Resolved Alert',
          status: NurseActivityStatus.resolvedSuccess,
        );
      case 'telemetry_alert_triggered':
        return (
          type: NurseActivityType.alertTriggered,
          title: isCritical ? 'Critical Alert Triggered' : 'Alert Triggered',
          status: isCritical
              ? NurseActivityStatus.criticalAction
              : NurseActivityStatus.informational,
        );
      case 'patient_viewed':
        return (
          type: NurseActivityType.patientViewed,
          title: 'Viewed Patient',
          status: NurseActivityStatus.informational,
        );
      case 'patient_history_viewed':
        return (
          type: NurseActivityType.patientHistoryViewed,
          title: 'Viewed Patient History',
          status: NurseActivityStatus.informational,
        );
      case 'vitals_reviewed':
        return (
          type: NurseActivityType.vitalsReviewed,
          title: 'Checked Patient Vitals',
          status: NurseActivityStatus.informational,
        );
      case 'notes_updated':
        return (
          type: NurseActivityType.notesUpdated,
          title: 'Updated Patient Notes',
          status: NurseActivityStatus.informational,
        );
      case 'patient_created':
        return (
          type: NurseActivityType.patientViewed,
          title: 'Admitted Patient',
          status: NurseActivityStatus.resolvedSuccess,
        );
      case 'patient_updated':
        final updatedFields = meta['updatedFields'];
        final hasNotes = updatedFields is List && updatedFields.contains('notes');
        return (
          type: hasNotes
              ? NurseActivityType.notesUpdated
              : NurseActivityType.patientViewed,
          title: hasNotes ? 'Updated Patient Notes' : 'Updated Patient Record',
          status: NurseActivityStatus.informational,
        );
      case 'patient_status_changed':
        return (
          type: NurseActivityType.patientViewed,
          title: 'Updated Patient Status',
          status: NurseActivityStatus.informational,
        );
      case 'alerts_viewed':
        return (
          type: NurseActivityType.alertsViewed,
          title: 'Viewed Alerts',
          status: NurseActivityStatus.informational,
        );
      case 'login':
        return (
          type: NurseActivityType.nurseLoggedIn,
          title: 'Signed In to Shift',
          status: NurseActivityStatus.resolvedSuccess,
        );
      case 'logout':
        return (
          type: NurseActivityType.nurseLoggedIn,
          title: 'Signed Out',
          status: NurseActivityStatus.informational,
        );
      case 'user_created':
        return (
          type: NurseActivityType.nurseLoggedIn,
          title: 'Created Staff Account',
          status: NurseActivityStatus.informational,
        );
      case 'device_registered':
        return (
          type: NurseActivityType.nurseLoggedIn,
          title: 'Registered Monitoring Device',
          status: NurseActivityStatus.resolvedSuccess,
        );
      case 'device_updated':
        return (
          type: NurseActivityType.nurseLoggedIn,
          title: 'Updated Device Status',
          status: NurseActivityStatus.informational,
        );
      default:
        final formatted = rawAction
            .split('_')
            .where((p) => p.isNotEmpty)
            .map((p) => '${p[0].toUpperCase()}${p.substring(1)}')
            .join(' ');
        final NurseActivityType fallbackType;
        if (rawEntity == 'alert') {
          fallbackType = NurseActivityType.alertsViewed;
        } else if (rawEntity == 'patient') {
          fallbackType = NurseActivityType.patientViewed;
        } else {
          fallbackType = NurseActivityType.nurseLoggedIn;
        }
        return (
          type: fallbackType,
          title: formatted.isNotEmpty ? formatted : 'System Activity',
          status: NurseActivityStatus.informational,
        );
    }
  }

  static String? _buildDescription({
    required ApiActivityLog log,
    required Map<String, dynamic> meta,
    required String? patientName,
    required String? patientCode,
    required String? bedNumber,
  }) {
    final parts = <String>[];

    if (patientName == null && patientCode != null) {
      parts.add(
        bedNumber != null ? '$patientCode • $bedNumber' : 'Patient: $patientCode',
      );
    }

    final note = _metaString(meta, 'note');
    if (note != null) parts.add(note);

    final alertType = _metaString(meta, 'alertType');
    if (alertType != null) {
      parts.add(alertType.replaceAll('_', ' '));
    }

    final newStatus = _metaString(meta, 'newStatus');
    if (newStatus != null) {
      parts.add('Status: $newStatus');
    }

    if (log.deviceUid != null && log.deviceUid!.trim().isNotEmpty) {
      parts.add('Device ${log.deviceUid!.trim()}');
    }

    if (parts.isEmpty) return null;
    return parts.join(' • ');
  }

  static String? _metaString(Map<String, dynamic> meta, String key) {
    final val = meta[key];
    if (val == null) return null;
    final text = val.toString().trim();
    return text.isEmpty ? null : text;
  }

  static ({ActivityDateFilter group, String label}) _formatTiming(
    DateTime utcNow,
    DateTime? utcTimestamp,
  ) {
    if (utcTimestamp == null) {
      return (group: ActivityDateFilter.allDates, label: 'Time unavailable');
    }
    final localNow = utcNow.toLocal();
    final localTs = utcTimestamp.toLocal();
    final todayDate = DateTime(localNow.year, localNow.month, localNow.day);
    final yesterdayDate = todayDate.subtract(const Duration(days: 1));
    final tsDate = DateTime(localTs.year, localTs.month, localTs.day);

    final period = localTs.hour >= 12 ? 'PM' : 'AM';
    final hour12 = localTs.hour % 12 == 0 ? 12 : localTs.hour % 12;
    final hh = hour12.toString().padLeft(2, '0');
    final mm = localTs.minute.toString().padLeft(2, '0');
    final clock = '$hh:$mm $period';

    if (tsDate == todayDate) {
      return (group: ActivityDateFilter.today, label: clock);
    }
    if (tsDate == yesterdayDate) {
      return (
        group: ActivityDateFilter.yesterday,
        label: 'Yesterday • $clock',
      );
    }

    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final mon = months[localTs.month - 1];
    return (
      group: ActivityDateFilter.allDates,
      label: '$mon ${localTs.day} • $clock',
    );
  }
}

/// Local UI-only mock nurse activity dataset (not connected to SQLite/backend).
abstract final class MockNurseActivityData {
  static const int activeCriticalAlertCount = 2;

  static const List<NurseActivityItem> records = [
    NurseActivityItem(
      id: 'ACT-301',
      activityType: NurseActivityType.alertAcknowledged,
      actionTitle: 'Acknowledged Critical Alert',
      userName: 'Nurse Priya',
      patientId: 'PT-102',
      patientName: 'R. Patil',
      bedNumber: 'Bed 02',
      timestampLabel: '10:45 AM',
      dateGroup: ActivityDateFilter.today,
      status: NurseActivityStatus.criticalAction,
      description: 'High Heart Rate (124 bpm)',
    ),
    NurseActivityItem(
      id: 'ACT-302',
      activityType: NurseActivityType.patientHistoryViewed,
      actionTitle: 'Viewed Patient History',
      userName: 'Nurse Priya',
      patientId: 'PT-101',
      patientName: 'A. Sharma',
      bedNumber: 'Bed 01',
      timestampLabel: '10:21 AM',
      dateGroup: ActivityDateFilter.today,
      status: NurseActivityStatus.informational,
    ),
    NurseActivityItem(
      id: 'ACT-303',
      activityType: NurseActivityType.alertResolved,
      actionTitle: 'Resolved SpO₂ Alert',
      userName: 'Nurse Rahul',
      patientId: 'PT-106',
      patientName: 'M. Shah',
      bedNumber: 'Bed 06',
      timestampLabel: '09:58 AM',
      dateGroup: ActivityDateFilter.today,
      status: NurseActivityStatus.resolvedSuccess,
    ),
    NurseActivityItem(
      id: 'ACT-304',
      activityType: NurseActivityType.patientViewed,
      actionTitle: 'Viewed Patient',
      userName: 'Nurse Priya',
      patientId: 'PT-102',
      patientName: 'R. Patil',
      bedNumber: 'Bed 02',
      timestampLabel: '09:42 AM',
      dateGroup: ActivityDateFilter.today,
      status: NurseActivityStatus.informational,
    ),
    NurseActivityItem(
      id: 'ACT-305',
      activityType: NurseActivityType.notesUpdated,
      actionTitle: 'Updated Patient Notes',
      userName: 'Anita Deshmukh',
      patientId: 'PT-105',
      patientName: 'S. Kulkarni',
      bedNumber: 'Bed 05',
      timestampLabel: '09:28 AM',
      dateGroup: ActivityDateFilter.today,
      status: NurseActivityStatus.informational,
    ),
    NurseActivityItem(
      id: 'ACT-306',
      activityType: NurseActivityType.alertsViewed,
      actionTitle: 'Viewed Alerts',
      userName: 'Nurse Priya',
      timestampLabel: '09:20 AM',
      dateGroup: ActivityDateFilter.today,
      status: NurseActivityStatus.informational,
      description: 'Ward 2 Monitoring Station',
    ),
    NurseActivityItem(
      id: 'ACT-298',
      activityType: NurseActivityType.vitalsReviewed,
      actionTitle: 'Checked Patient Vitals',
      userName: 'Nurse Rahul',
      patientId: 'PT-107',
      patientName: 'A. Joshi',
      bedNumber: 'Bed 07',
      timestampLabel: 'Yesterday • 08:15 PM',
      dateGroup: ActivityDateFilter.yesterday,
      status: NurseActivityStatus.informational,
    ),
    NurseActivityItem(
      id: 'ACT-297',
      activityType: NurseActivityType.nurseLoggedIn,
      actionTitle: 'Signed In to Shift',
      userName: 'Anita Deshmukh',
      timestampLabel: 'Yesterday • 07:55 PM',
      dateGroup: ActivityDateFilter.yesterday,
      status: NurseActivityStatus.resolvedSuccess,
      description: 'Ward 2 Nurse Station Terminal',
    ),
  ];
}
