import 'api/api_models.dart';

/// Clinical severity tier for a monitored ward patient.
enum PatientSeverity {
  normal,
  warning,
  critical,
  noSignal,
}

/// Telemetry freshness classification for a patient monitoring channel.
enum TelemetryFreshness {
  live,
  stale,
  noRecentSignal,
}

extension TelemetryFreshnessLabel on TelemetryFreshness {
  String get label {
    switch (this) {
      case TelemetryFreshness.live:
        return 'LIVE';
      case TelemetryFreshness.stale:
        return 'STALE';
      case TelemetryFreshness.noRecentSignal:
        return 'NO RECENT SIGNAL';
    }
  }

  bool get isLive => this == TelemetryFreshness.live;
  bool get isStale => this == TelemetryFreshness.stale;
  bool get hasNoRecentSignal => this == TelemetryFreshness.noRecentSignal;
}

/// UI summary metrics for the Live Ward overview header.
class WardSummary {
  const WardSummary({
    required this.wardName,
    required this.totalPatients,
    required this.criticalCount,
    required this.attentionCount,
    required this.connectionLabel,
  });

  /// Computes Live Ward summary counts directly from loaded REST patients.
  factory WardSummary.fromPatients(
    List<WardPatient> patients, {
    String connectionLabel = 'REST Connected',
  }) {
    final wards = patients
        .map((p) => p.ward?.trim() ?? '')
        .where((w) => w.isNotEmpty)
        .toSet();

    final String wardName;
    if (wards.length == 1) {
      wardName = wards.first;
    } else if (wards.isEmpty) {
      wardName = 'Ward Monitoring';
    } else {
      wardName = 'All Wards';
    }

    final criticalCount =
        patients.where((p) => p.severity == PatientSeverity.critical).length;

    final attentionCount = patients
        .where(
          (p) =>
              p.severity == PatientSeverity.warning ||
              p.severity == PatientSeverity.noSignal ||
              (p.freshness != TelemetryFreshness.live &&
                  p.severity != PatientSeverity.critical),
        )
        .length;

    return WardSummary(
      wardName: wardName,
      totalPatients: patients.length,
      criticalCount: criticalCount,
      attentionCount: attentionCount,
      connectionLabel: connectionLabel,
    );
  }

  final String wardName;
  final int totalPatients;
  final int criticalCount;
  final int attentionCount;
  final String connectionLabel;
}

/// Shared clinical and telemetry assessment derived from a backend patient and latest vital reading.
class PatientTelemetryAssessment {
  const PatientTelemetryAssessment({
    required this.bedLabel,
    required this.freshness,
    required this.severity,
    required this.isCritical,
    required this.signalAgeLabel,
    required this.recordedAt,
    this.heartRateBpm,
    this.spo2Percent,
    this.lastSignalDurationLabel,
  });

  final String bedLabel;
  final TelemetryFreshness freshness;
  final PatientSeverity severity;
  final bool isCritical;
  final String signalAgeLabel;
  final DateTime? recordedAt;
  final int? heartRateBpm;
  final int? spo2Percent;
  final String? lastSignalDurationLabel;
}

/// View model representing a patient monitoring card on Live Ward.
class WardPatient {
  const WardPatient({
    required this.id,
    required this.name,
    required this.bedNumber,
    required this.severity,
    required this.freshness,
    required this.signalAgeLabel,
    this.backendId,
    this.ward,
    this.heartRateBpm,
    this.spo2Percent,
  });

  /// Shared clinical and telemetry threshold evaluation for REST patients:
  /// - HR < 50 or HR > 100 -> Critical
  /// - SpO2 < 92% -> Critical
  /// - Telemetry age > 30s or `telemetryStatus` is `stale`/`partial` -> STALE (never LIVE/Normal)
  /// - Missing / sensor_error / both HR & SpO2 null -> NO RECENT SIGNAL (never Normal)
  static PatientTelemetryAssessment assessTelemetry(
    ApiPatient patient, {
    ApiVitalReading? fallbackVital,
    DateTime? now,
    int staleAfterSeconds = defaultStaleAfterSeconds,
  }) {
    final currentTime = (now ?? DateTime.now()).toUtc();
    final ApiLatestVital? latest = _pickLatestVital(
      patient.latestVital,
      fallbackVital,
    );

    final int? hr = latest?.heartRate;
    final int? spo2 = latest?.spo2;
    final String telemetryStatus =
        (latest?.telemetryStatus ?? '').trim().toLowerCase();
    final String clinicalStatus =
        (latest?.clinicalStatus ?? '').trim().toLowerCase();
    final DateTime? recordedAt = latest?.recordedAt?.toUtc();

    final bool isMissingTelemetry = latest == null ||
        telemetryStatus == 'missing' ||
        telemetryStatus == 'sensor_error' ||
        (hr == null && spo2 == null);

    bool isStale = false;
    if (!isMissingTelemetry) {
      if (telemetryStatus == 'stale' || telemetryStatus == 'partial') {
        isStale = true;
      } else if (recordedAt != null) {
        final ageSeconds = currentTime.difference(recordedAt).inSeconds;
        if (ageSeconds > staleAfterSeconds) {
          isStale = true;
        }
      }
    }

    final bool isHrCritical = hr != null && (hr < 50 || hr > 100);
    final bool isSpo2Critical = spo2 != null && spo2 < 92;
    final bool isCritical = !isMissingTelemetry &&
        (isHrCritical || isSpo2Critical || clinicalStatus == 'abnormal');

    final TelemetryFreshness freshness;
    final PatientSeverity severity;
    final String signalAgeLabel;
    final int? displayedHr;
    final int? displayedSpo2;
    final String? ageDuration =
        recordedAt != null ? _formatAge(currentTime, recordedAt) : null;

    if (isMissingTelemetry) {
      freshness = TelemetryFreshness.noRecentSignal;
      severity = PatientSeverity.noSignal;
      displayedHr = null;
      displayedSpo2 = null;
      signalAgeLabel = ageDuration != null
          ? 'Last signal: $ageDuration ago'
          : 'No recent signal';
    } else if (isStale) {
      freshness = TelemetryFreshness.stale;
      severity =
          isCritical ? PatientSeverity.critical : PatientSeverity.warning;
      displayedHr = hr;
      displayedSpo2 = spo2;
      signalAgeLabel = ageDuration != null
          ? 'Latest recorded: $ageDuration ago'
          : 'Latest recorded (stale)';
    } else {
      freshness = TelemetryFreshness.live;
      if (isCritical) {
        severity = PatientSeverity.critical;
      } else if (clinicalStatus == 'unknown') {
        severity = PatientSeverity.warning;
      } else {
        severity = PatientSeverity.normal;
      }
      displayedHr = hr;
      displayedSpo2 = spo2;
      signalAgeLabel = ageDuration != null
          ? 'Updated: $ageDuration ago'
          : 'Updated: Just now';
    }

    final String bedLabel =
        (patient.bedNumber != null && patient.bedNumber!.trim().isNotEmpty)
            ? patient.bedNumber!.trim()
            : 'Unassigned';

    return PatientTelemetryAssessment(
      bedLabel: bedLabel,
      freshness: freshness,
      severity: severity,
      isCritical: isCritical,
      signalAgeLabel: signalAgeLabel,
      recordedAt: recordedAt,
      heartRateBpm: displayedHr,
      spo2Percent: displayedSpo2,
      lastSignalDurationLabel: ageDuration,
    );
  }

  /// Maps a backend [ApiPatient] (and optional fresher [ApiVitalReading]) into
  /// a [WardPatient] obeying SENTINEL-Ward clinical & stale/no-signal thresholds.
  factory WardPatient.fromApiPatient(
    ApiPatient patient, {
    ApiVitalReading? fallbackVital,
    DateTime? now,
    int staleAfterSeconds = defaultStaleAfterSeconds,
  }) {
    final assessment = assessTelemetry(
      patient,
      fallbackVital: fallbackVital,
      now: now,
      staleAfterSeconds: staleAfterSeconds,
    );

    return WardPatient(
      backendId: patient.id,
      id: patient.patientCode,
      name: patient.fullName,
      ward: patient.ward,
      bedNumber: assessment.bedLabel,
      heartRateBpm: assessment.heartRateBpm,
      spo2Percent: assessment.spo2Percent,
      severity: assessment.severity,
      freshness: assessment.freshness,
      signalAgeLabel: assessment.signalAgeLabel,
    );
  }

  static const int defaultStaleAfterSeconds = 30;

  final int? backendId;
  final String id;
  final String name;
  final String? ward;
  final String bedNumber;
  final PatientSeverity severity;
  final TelemetryFreshness freshness;
  final String signalAgeLabel;
  final int? heartRateBpm;
  final int? spo2Percent;

  static ApiLatestVital? _pickLatestVital(
    ApiLatestVital? embedded,
    ApiVitalReading? fallback,
  ) {
    if (fallback == null) return embedded;
    final converted = ApiLatestVital(
      id: fallback.id,
      heartRate: fallback.heartRate,
      spo2: fallback.spo2,
      telemetryStatus: fallback.telemetryStatus,
      clinicalStatus: fallback.clinicalStatus,
      recordedAt: fallback.recordedAt,
    );
    if (embedded == null) return converted;
    final embeddedTime = embedded.recordedAt;
    final fallbackTime = converted.recordedAt;
    if (embeddedTime == null) return converted;
    if (fallbackTime == null) return embedded;
    return fallbackTime.isAfter(embeddedTime) ? converted : embedded;
  }

  static String _formatAge(DateTime now, DateTime recordedAt) {
    final diff = now.difference(recordedAt);
    final int seconds = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    if (seconds < 60) {
      return '$seconds sec';
    }
    final int minutes = diff.inMinutes;
    if (minutes < 60) {
      return '$minutes min';
    }
    final int hours = diff.inHours;
    if (hours < 24) {
      return '$hours hr';
    }
    final int days = diff.inDays;
    return '$days ${days == 1 ? 'day' : 'days'}';
  }
}

/// Legacy mock data kept untouched for reference/other unintegrated previews.
abstract final class MockWardData {
  static const WardSummary summary = WardSummary(
    wardName: 'Ward 2',
    totalPatients: 24,
    criticalCount: 2,
    attentionCount: 3,
    connectionLabel: 'WebSocket Connected',
  );

  static const List<WardPatient> patients = [
    WardPatient(
      id: 'PT-101',
      name: 'A. Sharma',
      bedNumber: 'Bed 01',
      heartRateBpm: 78,
      spo2Percent: 97,
      severity: PatientSeverity.normal,
      freshness: TelemetryFreshness.live,
      signalAgeLabel: 'Updated: 8 sec ago',
    ),
    WardPatient(
      id: 'PT-102',
      name: 'R. Patil',
      bedNumber: 'Bed 02',
      heartRateBpm: 124,
      spo2Percent: 88,
      severity: PatientSeverity.critical,
      freshness: TelemetryFreshness.live,
      signalAgeLabel: 'Updated: 3 sec ago',
    ),
    WardPatient(
      id: 'PT-103',
      name: 'S. Joshi',
      bedNumber: 'Bed 03',
      heartRateBpm: 108,
      spo2Percent: 92,
      severity: PatientSeverity.warning,
      freshness: TelemetryFreshness.stale,
      signalAgeLabel: 'Latest recorded: 18 min ago',
    ),
    WardPatient(
      id: 'PT-104',
      name: 'M. Shah',
      bedNumber: 'Bed 04',
      severity: PatientSeverity.noSignal,
      freshness: TelemetryFreshness.noRecentSignal,
      signalAgeLabel: 'Last signal: 42 min ago',
    ),
    WardPatient(
      id: 'PT-105',
      name: 'K. Verma',
      bedNumber: 'Bed 05',
      heartRateBpm: 42,
      spo2Percent: 89,
      severity: PatientSeverity.critical,
      freshness: TelemetryFreshness.live,
      signalAgeLabel: 'Updated: 5 sec ago',
    ),
    WardPatient(
      id: 'PT-106',
      name: 'P. Nair',
      bedNumber: 'Bed 06',
      heartRateBpm: 74,
      spo2Percent: 98,
      severity: PatientSeverity.normal,
      freshness: TelemetryFreshness.live,
      signalAgeLabel: 'Updated: 6 sec ago',
    ),
    WardPatient(
      id: 'PT-107',
      name: 'D. Kulkarni',
      bedNumber: 'Bed 07',
      heartRateBpm: 98,
      spo2Percent: 91,
      severity: PatientSeverity.warning,
      freshness: TelemetryFreshness.stale,
      signalAgeLabel: 'Latest recorded: 12 min ago',
    ),
  ];
}
