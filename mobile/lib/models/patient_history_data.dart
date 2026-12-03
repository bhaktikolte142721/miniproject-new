import 'api/api_models.dart';
import 'bed_patient.dart';
import 'patient_detail_data.dart';
import 'ward_patient.dart';

/// Selectable historical date windows on the Patient History screen (fallback UI mode).
enum HistoricalDateRange {
  nov23To29,
  nov16To22,
  nov01To07Empty,
}

extension HistoricalDateRangeLabel on HistoricalDateRange {
  String get label {
    switch (this) {
      case HistoricalDateRange.nov23To29:
        return 'Nov 23 – Nov 29';
      case HistoricalDateRange.nov16To22:
        return 'Nov 16 – Nov 22';
      case HistoricalDateRange.nov01To07Empty:
        return 'Nov 01 – Nov 07';
    }
  }
}

/// Relative time-window filters for real REST backend history queries.
enum RestHistoryRange {
  last15Min,
  last1Hour,
  last24Hours,
  last7Days,
}

extension RestHistoryRangeLabel on RestHistoryRange {
  String get label {
    switch (this) {
      case RestHistoryRange.last15Min:
        return 'Last 15 min';
      case RestHistoryRange.last1Hour:
        return 'Last 1 hour';
      case RestHistoryRange.last24Hours:
        return 'Last 24 hours';
      case RestHistoryRange.last7Days:
        return 'Last 7 days';
    }
  }

  Duration get duration {
    switch (this) {
      case RestHistoryRange.last15Min:
        return const Duration(minutes: 15);
      case RestHistoryRange.last1Hour:
        return const Duration(hours: 1);
      case RestHistoryRange.last24Hours:
        return const Duration(hours: 24);
      case RestHistoryRange.last7Days:
        return const Duration(days: 7);
    }
  }
}

/// Vital filter options on the Patient History screen.
enum HistoricalVitalFilter {
  allVitals,
  heartRate,
  spo2,
}

extension HistoricalVitalFilterLabel on HistoricalVitalFilter {
  String get label {
    switch (this) {
      case HistoricalVitalFilter.allVitals:
        return 'All Vitals';
      case HistoricalVitalFilter.heartRate:
        return 'Heart Rate';
      case HistoricalVitalFilter.spo2:
        return 'SpO₂';
    }
  }
}

enum HistoricalAlertSeverity {
  critical,
  warning,
}

enum HistoricalAlertResolution {
  active,
  acknowledged,
  resolved,
}

/// Archived alert record shown in the Patient History Alert History section.
class HistoricalAlertEntry {
  const HistoricalAlertEntry({
    required this.alertType,
    required this.valueLabel,
    required this.timeLabel,
    required this.severity,
    required this.resolution,
    required this.isHeartRate,
  });

  final String alertType;
  final String valueLabel;
  final String timeLabel;
  final HistoricalAlertSeverity severity;
  final HistoricalAlertResolution resolution;
  final bool isHeartRate;
}

/// Complete historical monitoring dataset for one patient and date window.
class PatientHistoryData {
  const PatientHistoryData({
    required this.patientId,
    required this.patientName,
    required this.bedNumber,
    required this.averageHrBpm,
    required this.averageSpo2Percent,
    required this.hrPoints,
    required this.spo2Points,
    required this.readings,
    required this.alertHistory,
    this.backendPatientId,
    this.ward,
    this.isRestBacked = false,
  });

  final int? backendPatientId;
  final String patientId;
  final String patientName;
  final String? ward;
  final String bedNumber;
  final int? averageHrBpm;
  final int? averageSpo2Percent;
  final List<VitalTrendPoint> hrPoints;
  final List<VitalTrendPoint> spo2Points;
  final List<VitalReadingEntry> readings;
  final List<HistoricalAlertEntry> alertHistory;
  final bool isRestBacked;

  bool get isEmpty =>
      hrPoints.isEmpty &&
      spo2Points.isEmpty &&
      readings.isEmpty &&
      alertHistory.isEmpty;

  /// Resolves patient identity context passed via route arguments (if any).
  static ({
    int? backendPatientId,
    String id,
    String name,
    String bed,
    String? ward,
  }) resolvePatientIdentity(
    Object? args,
  ) {
    if (args is PatientDetailData) {
      return (
        backendPatientId: args.backendPatientId,
        id: args.patientId,
        name: args.patientName,
        bed: args.bedNumber,
        ward: args.ward,
      );
    }
    if (args is WardPatient) {
      return (
        backendPatientId: args.backendId,
        id: args.id,
        name: args.name,
        bed: args.bedNumber,
        ward: args.ward,
      );
    }
    if (args is BedPatientItem) {
      return (
        backendPatientId: args.backendPatientId,
        id: args.patientId ??
            (args.backendPatientId != null
                ? 'PT-${args.backendPatientId}'
                : 'PT-102'),
        name: args.patientName ?? 'Assigned Patient',
        bed: args.bedNumber,
        ward: args.ward,
      );
    }
    if (args is PatientHistoryData) {
      return (
        backendPatientId: args.backendPatientId,
        id: args.patientId,
        name: args.patientName,
        bed: args.bedNumber,
        ward: args.ward,
      );
    }
    if (args is int) {
      return (
        backendPatientId: args,
        id: 'PT-$args',
        name: 'Patient #$args',
        bed: 'Unassigned',
        ward: null,
      );
    }
    if (args is String) {
      final parsedId = int.tryParse(args.trim());
      if (parsedId != null) {
        return (
          backendPatientId: parsedId,
          id: 'PT-$parsedId',
          name: 'Patient #$parsedId',
          bed: 'Unassigned',
          ward: null,
        );
      }
    }
    return (
      backendPatientId: null,
      id: 'PT-102',
      name: 'R. Patil',
      bed: 'Bed 02',
      ward: null,
    );
  }

  /// Maps real authenticated backend vitals and alerts into [PatientHistoryData]
  /// filtered deterministically by [range] relative to [now].
  factory PatientHistoryData.fromApiResponse({
    required ApiPatient patient,
    required List<ApiVitalReading> vitals,
    required RestHistoryRange range,
    List<ApiAlert> alerts = const [],
    DateTime? now,
  }) {
    final currentTime = (now ?? DateTime.now()).toUtc();
    final cutoff = currentTime.subtract(range.duration);

    // Deduplicate by reading ID and filter strictly to readings within [cutoff, currentTime].
    final Map<int, ApiVitalReading> uniqueVitals = {};
    for (final reading in vitals) {
      final ts = reading.recordedAt?.toUtc();
      if (ts == null) continue;
      if (ts.isBefore(cutoff) || ts.isAfter(currentTime)) continue;
      uniqueVitals[reading.id] = reading;
    }

    final filteredList = uniqueVitals.values.toList();

    // Chronological order (oldest -> newest) for charts.
    final chronological = List<ApiVitalReading>.from(filteredList)
      ..sort((a, b) {
        final cmp = a.recordedAt!.toUtc().compareTo(b.recordedAt!.toUtc());
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });

    // Reverse chronological order (newest -> oldest) for historical readings list.
    final newestFirst = chronological.reversed.toList();

    final hrPoints = <VitalTrendPoint>[];
    final spo2Points = <VitalTrendPoint>[];
    int hrSum = 0;
    int spo2Sum = 0;

    for (final r in chronological) {
      final tStatus = r.telemetryStatus.trim().toLowerCase();
      if (tStatus == 'missing' || tStatus == 'sensor_error') continue;
      final label = _formatShortTime(r.recordedAt!.toUtc());

      if (r.heartRate != null) {
        final hr = r.heartRate!;
        hrSum += hr;
        hrPoints.add(
          VitalTrendPoint(
            timeLabel: label,
            value: hr.toDouble(),
            isCritical: hr < 50 || hr > 100,
          ),
        );
      }
      if (r.spo2 != null) {
        final spo2 = r.spo2!;
        spo2Sum += spo2;
        spo2Points.add(
          VitalTrendPoint(
            timeLabel: label,
            value: spo2.toDouble(),
            isCritical: spo2 < 92,
          ),
        );
      }
    }

    final int? avgHr =
        hrPoints.isNotEmpty ? (hrSum / hrPoints.length).round() : null;
    final int? avgSpo2 =
        spo2Points.isNotEmpty ? (spo2Sum / spo2Points.length).round() : null;

    final readingEntries = newestFirst.map((r) {
      final tStatus = r.telemetryStatus.trim().toLowerCase();
      final cStatus = r.clinicalStatus.trim().toLowerCase();
      final isMissing = tStatus == 'missing' ||
          tStatus == 'sensor_error' ||
          (r.heartRate == null && r.spo2 == null);
      final bool isHrCritical =
          r.heartRate != null && (r.heartRate! < 50 || r.heartRate! > 100);
      final bool isSpo2Critical = r.spo2 != null && r.spo2! < 92;

      // Historical records are evaluated strictly on clinical thresholds, not live-age staleness.
      final PatientDetailSeverity rowSeverity;
      if (isMissing) {
        rowSeverity = PatientDetailSeverity.noSignal;
      } else if (isHrCritical || isSpo2Critical || cStatus == 'abnormal') {
        rowSeverity = PatientDetailSeverity.critical;
      } else if (tStatus == 'stale' ||
          tStatus == 'partial' ||
          cStatus == 'unknown') {
        rowSeverity = PatientDetailSeverity.warning;
      } else {
        rowSeverity = PatientDetailSeverity.normal;
      }

      return VitalReadingEntry(
        timeLabel: _formatReadingTimestamp(r.recordedAt!.toUtc()),
        heartRateBpm: isMissing ? null : r.heartRate,
        spo2Percent: isMissing ? null : r.spo2,
        severity: rowSeverity,
      );
    }).toList();

    final Map<int, ApiAlert> uniqueAlerts = {};
    for (final alert in alerts) {
      final ts = (alert.triggeredAt ??
              alert.createdAt ??
              alert.resolvedAt ??
              alert.acknowledgedAt)
          ?.toUtc();
      if (ts != null && (ts.isBefore(cutoff) || ts.isAfter(currentTime))) {
        continue;
      }
      uniqueAlerts[alert.id] = alert;
    }

    final sortedAlerts = uniqueAlerts.values.toList()
      ..sort((a, b) {
        final aTs =
            (a.triggeredAt ?? a.createdAt ?? a.resolvedAt ?? a.acknowledgedAt)
                ?.toUtc();
        final bTs =
            (b.triggeredAt ?? b.createdAt ?? b.resolvedAt ?? b.acknowledgedAt)
                ?.toUtc();
        if (aTs == null && bTs == null) return b.id.compareTo(a.id);
        if (aTs == null) return 1;
        if (bTs == null) return -1;
        final cmp = bTs.compareTo(aTs);
        return cmp != 0 ? cmp : b.id.compareTo(a.id);
      });

    final alertEntries = sortedAlerts.map((a) {
      final typeLower = a.alertType.trim().toLowerCase();
      final msgLower = a.message.trim().toLowerCase();
      final bool isHrAlert = typeLower.contains('hr') ||
          typeLower.contains('heart') ||
          msgLower.contains('heart') ||
          msgLower.contains('bpm');

      final HistoricalAlertResolution resolution;
      switch (a.status.trim().toLowerCase()) {
        case 'resolved':
          resolution = HistoricalAlertResolution.resolved;
        case 'acknowledged':
          resolution = HistoricalAlertResolution.acknowledged;
        default:
          resolution = HistoricalAlertResolution.active;
      }

      final ts = (a.triggeredAt ??
              a.createdAt ??
              a.resolvedAt ??
              a.acknowledgedAt)
          ?.toUtc();

      return HistoricalAlertEntry(
        alertType: _formatAlertTypeLabel(a.alertType),
        valueLabel: a.message.trim().isNotEmpty ? a.message.trim() : a.alertType,
        timeLabel: ts != null ? _formatReadingTimestamp(ts) : 'Recorded alert',
        severity: a.severity.trim().toLowerCase() == 'critical'
            ? HistoricalAlertSeverity.critical
            : HistoricalAlertSeverity.warning,
        resolution: resolution,
        isHeartRate: isHrAlert,
      );
    }).toList();

    final String bedLabel =
        (patient.bedNumber != null && patient.bedNumber!.trim().isNotEmpty)
            ? patient.bedNumber!.trim()
            : 'Unassigned';

    return PatientHistoryData(
      backendPatientId: patient.id,
      patientId: patient.patientCode,
      patientName: patient.fullName,
      ward: patient.ward.trim().isEmpty ? null : patient.ward.trim(),
      bedNumber: bedLabel,
      averageHrBpm: avgHr,
      averageSpo2Percent: avgSpo2,
      hrPoints: hrPoints,
      spo2Points: spo2Points,
      readings: readingEntries,
      alertHistory: alertEntries,
      isRestBacked: true,
    );
  }

  static String _formatAlertTypeLabel(String rawType) {
    final normalized = rawType.trim().toLowerCase();
    switch (normalized) {
      case 'high_hr':
      case 'abnormal_hr':
        return 'High Heart Rate';
      case 'low_hr':
        return 'Low Heart Rate';
      case 'low_spo2':
        return 'Low SpO₂';
      case 'telemetry_stale':
        return 'Stale Telemetry';
      case 'telemetry_missing':
        return 'Missing Telemetry';
      case 'device_offline':
        return 'Device Offline';
      default:
        return rawType
            .split('_')
            .where((part) => part.isNotEmpty)
            .map((part) => '${part[0].toUpperCase()}${part.substring(1)}')
            .join(' ');
    }
  }

  static String _formatShortTime(DateTime utcTime) {
    final local = utcTime.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static String _formatReadingTimestamp(DateTime utcTime) {
    final local = utcTime.toLocal();
    final period = local.hour >= 12 ? 'PM' : 'AM';
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hour12:$mm $period';
  }
}

/// Local mock historical records for UI verification (not live clinical data).
abstract final class MockPatientHistory {
  static PatientHistoryData forRange({
    required HistoricalDateRange range,
    required String patientId,
    required String patientName,
    required String bedNumber,
  }) {
    switch (range) {
      case HistoricalDateRange.nov01To07Empty:
        return PatientHistoryData(
          patientId: patientId,
          patientName: patientName,
          bedNumber: bedNumber,
          averageHrBpm: null,
          averageSpo2Percent: null,
          hrPoints: const [],
          spo2Points: const [],
          readings: const [],
          alertHistory: const [],
        );

      case HistoricalDateRange.nov16To22:
        return PatientHistoryData(
          patientId: patientId,
          patientName: patientName,
          bedNumber: bedNumber,
          averageHrBpm: 94,
          averageSpo2Percent: 95,
          hrPoints: const [
            VitalTrendPoint(timeLabel: '10:30', value: 90),
            VitalTrendPoint(timeLabel: '10:34', value: 92),
            VitalTrendPoint(timeLabel: '10:38', value: 98),
            VitalTrendPoint(timeLabel: '10:42', value: 95),
          ],
          spo2Points: const [
            VitalTrendPoint(timeLabel: '10:30', value: 96),
            VitalTrendPoint(timeLabel: '10:34', value: 95),
            VitalTrendPoint(timeLabel: '10:38', value: 94),
            VitalTrendPoint(timeLabel: '10:42', value: 95),
          ],
          readings: const [
            VitalReadingEntry(
              timeLabel: '10:42 AM',
              heartRateBpm: 95,
              spo2Percent: 95,
              severity: PatientDetailSeverity.normal,
            ),
            VitalReadingEntry(
              timeLabel: '10:38 AM',
              heartRateBpm: 98,
              spo2Percent: 94,
              severity: PatientDetailSeverity.warning,
            ),
            VitalReadingEntry(
              timeLabel: '10:34 AM',
              heartRateBpm: 92,
              spo2Percent: 95,
              severity: PatientDetailSeverity.normal,
            ),
          ],
          alertHistory: const [
            HistoricalAlertEntry(
              alertType: 'Elevated Heart Rate',
              valueLabel: 'HR 98 bpm',
              timeLabel: '10:38 AM',
              severity: HistoricalAlertSeverity.warning,
              resolution: HistoricalAlertResolution.resolved,
              isHeartRate: true,
            ),
          ],
        );

      case HistoricalDateRange.nov23To29:
        return PatientHistoryData(
          patientId: patientId,
          patientName: patientName,
          bedNumber: bedNumber,
          averageHrBpm: 108,
          averageSpo2Percent: 91,
          hrPoints: const [
            VitalTrendPoint(timeLabel: '10:30', value: 92),
            VitalTrendPoint(timeLabel: '10:34', value: 105),
            VitalTrendPoint(timeLabel: '10:38', value: 118),
            VitalTrendPoint(timeLabel: '10:42', value: 124, isCritical: true),
          ],
          spo2Points: const [
            VitalTrendPoint(timeLabel: '10:30', value: 94),
            VitalTrendPoint(timeLabel: '10:34', value: 92),
            VitalTrendPoint(timeLabel: '10:38', value: 90),
            VitalTrendPoint(timeLabel: '10:42', value: 88, isCritical: true),
          ],
          readings: const [
            VitalReadingEntry(
              timeLabel: '10:42 AM',
              heartRateBpm: 124,
              spo2Percent: 88,
              severity: PatientDetailSeverity.critical,
            ),
            VitalReadingEntry(
              timeLabel: '10:38 AM',
              heartRateBpm: 118,
              spo2Percent: 90,
              severity: PatientDetailSeverity.warning,
            ),
            VitalReadingEntry(
              timeLabel: '10:34 AM',
              heartRateBpm: 105,
              spo2Percent: 92,
              severity: PatientDetailSeverity.warning,
            ),
            VitalReadingEntry(
              timeLabel: '10:30 AM',
              heartRateBpm: 96,
              spo2Percent: 94,
              severity: PatientDetailSeverity.normal,
            ),
          ],
          alertHistory: const [
            HistoricalAlertEntry(
              alertType: 'High Heart Rate',
              valueLabel: 'HR 124 bpm',
              timeLabel: '10:42 AM',
              severity: HistoricalAlertSeverity.critical,
              resolution: HistoricalAlertResolution.acknowledged,
              isHeartRate: true,
            ),
            HistoricalAlertEntry(
              alertType: 'Low SpO₂',
              valueLabel: 'SpO₂ 88%',
              timeLabel: '10:42 AM',
              severity: HistoricalAlertSeverity.critical,
              resolution: HistoricalAlertResolution.resolved,
              isHeartRate: false,
            ),
            HistoricalAlertEntry(
              alertType: 'High Heart Rate',
              valueLabel: 'HR 118 bpm',
              timeLabel: '10:38 AM',
              severity: HistoricalAlertSeverity.warning,
              resolution: HistoricalAlertResolution.acknowledged,
              isHeartRate: true,
            ),
            HistoricalAlertEntry(
              alertType: 'Low SpO₂',
              valueLabel: 'SpO₂ 90%',
              timeLabel: '10:38 AM',
              severity: HistoricalAlertSeverity.warning,
              resolution: HistoricalAlertResolution.resolved,
              isHeartRate: false,
            ),
          ],
        );
    }
  }
}
