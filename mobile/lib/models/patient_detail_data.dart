import 'api/api_models.dart';
import 'bed_patient.dart';
import 'ward_patient.dart';

/// Freshness state displayed on Patient Detail telemetry.
enum PatientTelemetryState {
  live,
  stale,
  noRecentSignal,
}

extension PatientTelemetryStateLabel on PatientTelemetryState {
  String get label {
    switch (this) {
      case PatientTelemetryState.live:
        return 'LIVE';
      case PatientTelemetryState.stale:
        return 'STALE';
      case PatientTelemetryState.noRecentSignal:
        return 'NO RECENT SIGNAL';
    }
  }
}

/// Overall clinical severity tier derived from vitals & telemetry state.
enum PatientDetailSeverity {
  normal,
  warning,
  critical,
  noSignal,
}

extension PatientDetailSeverityLabel on PatientDetailSeverity {
  String get label {
    switch (this) {
      case PatientDetailSeverity.normal:
        return 'Normal';
      case PatientDetailSeverity.warning:
        return 'Warning';
      case PatientDetailSeverity.critical:
        return 'Critical';
      case PatientDetailSeverity.noSignal:
        return 'No Signal';
    }
  }
}

/// Single point on a Heart Rate or SpO₂ trend chart.
class VitalTrendPoint {
  const VitalTrendPoint({
    required this.timeLabel,
    required this.value,
    this.isCritical = false,
  });

  final String timeLabel;
  final double value;
  final bool isCritical;
}

/// Single timestamped reading row shown in the Recent Readings card.
class VitalReadingEntry {
  const VitalReadingEntry({
    required this.timeLabel,
    required this.heartRateBpm,
    required this.spo2Percent,
    required this.severity,
  });

  final String timeLabel;
  final int? heartRateBpm;
  final int? spo2Percent;
  final PatientDetailSeverity severity;
}

/// Complete local view model for the Patient Detail screen.
class PatientDetailData {
  const PatientDetailData({
    required this.patientId,
    required this.patientName,
    required this.bedNumber,
    required this.telemetryState,
    required this.signalAgeLabel,
    required this.heartRateBpm,
    required this.spo2Percent,
    required this.hrTrend15Min,
    required this.spo2Trend15Min,
    required this.hrTrend1Hour,
    required this.spo2Trend1Hour,
    required this.recentReadings,
    this.backendPatientId,
    this.ward,
    this.isRestBacked = false,
    this.activeAlertCount,
    this.alertMessages = const [],
    this.hasPreAcknowledgedAlert = false,
  });

  final int? backendPatientId;
  final String patientId;
  final String patientName;
  final String? ward;
  final String bedNumber;
  final PatientTelemetryState telemetryState;
  final String signalAgeLabel;
  final int? heartRateBpm;
  final int? spo2Percent;
  final List<VitalTrendPoint> hrTrend15Min;
  final List<VitalTrendPoint> spo2Trend15Min;
  final List<VitalTrendPoint> hrTrend1Hour;
  final List<VitalTrendPoint> spo2Trend1Hour;
  final List<VitalReadingEntry> recentReadings;
  final bool isRestBacked;
  final int? activeAlertCount;
  final List<String> alertMessages;
  final bool hasPreAcknowledgedAlert;

  // Established SENTINEL-Ward clinical thresholds:
  // HR < 50 or HR > 100 -> Critical; SpO2 < 92% -> Critical.
  bool get isHeartRateCritical =>
      telemetryState != PatientTelemetryState.noRecentSignal &&
      heartRateBpm != null &&
      (heartRateBpm! < 50 || heartRateBpm! > 100);

  bool get isSpo2Critical =>
      telemetryState != PatientTelemetryState.noRecentSignal &&
      spo2Percent != null &&
      spo2Percent! < 92;

  bool get hasBackendActiveAlert =>
      !isRestBacked ? severity == PatientDetailSeverity.critical : (activeAlertCount ?? 0) > 0;

  PatientDetailSeverity get severity {
    if (telemetryState == PatientTelemetryState.noRecentSignal) {
      return PatientDetailSeverity.noSignal;
    }
    if (isHeartRateCritical || isSpo2Critical) {
      return PatientDetailSeverity.critical;
    }
    if (telemetryState == PatientTelemetryState.stale) {
      return PatientDetailSeverity.warning;
    }
    return PatientDetailSeverity.normal;
  }

  List<String> get alertReasons {
    if (isRestBacked && alertMessages.isNotEmpty) {
      final combined = <String>[...alertMessages];
      if (telemetryState == PatientTelemetryState.stale) {
        combined.add('Telemetry is stale — values reflect latest recorded reading');
      }
      return combined;
    }
    final reasons = <String>[];
    if (telemetryState != PatientTelemetryState.noRecentSignal) {
      if (heartRateBpm != null) {
        if (heartRateBpm! > 100) {
          reasons.add('Heart rate above normal range');
        } else if (heartRateBpm! < 50) {
          reasons.add('Heart rate below normal range');
        }
      }
      if (spo2Percent != null && spo2Percent! < 92) {
        reasons.add('SpO₂ below safe range');
      }
    }
    if (telemetryState == PatientTelemetryState.stale) {
      reasons.add('Telemetry is stale — values reflect latest recorded reading');
    } else if (telemetryState == PatientTelemetryState.noRecentSignal) {
      reasons.add('No recent signal received from bedside monitoring node');
    }
    return reasons;
  }

  bool get showAlertBanner {
    if (isRestBacked) {
      return telemetryState != PatientTelemetryState.live ||
          (activeAlertCount ?? 0) > 0;
    }
    return severity == PatientDetailSeverity.critical ||
        telemetryState != PatientTelemetryState.live;
  }

  /// Builds real REST-backed [PatientDetailData] from `GET /api/patients/:id`
  /// and `GET /api/patients/:id/vitals`, reusing [WardPatient.assessTelemetry].
  factory PatientDetailData.fromApiResponse({
    required ApiPatient patient,
    required List<ApiVitalReading> vitalsHistory,
    List<ApiAlert> activeAlerts = const [],
    DateTime? now,
    int staleAfterSeconds = WardPatient.defaultStaleAfterSeconds,
  }) {
    final currentTime = (now ?? DateTime.now()).toUtc();

    final sortedDesc = List<ApiVitalReading>.from(vitalsHistory)
      ..sort((a, b) {
        final aTime = a.recordedAt?.toUtc();
        final bTime = b.recordedAt?.toUtc();
        if (aTime == null && bTime == null) return b.id.compareTo(a.id);
        if (aTime == null) return 1;
        if (bTime == null) return -1;
        final cmp = bTime.compareTo(aTime);
        return cmp != 0 ? cmp : b.id.compareTo(a.id);
      });

    final ApiVitalReading? newestFromHistory =
        sortedDesc.isNotEmpty ? sortedDesc.first : null;

    final assessment = WardPatient.assessTelemetry(
      patient,
      fallbackVital: newestFromHistory,
      now: currentTime,
      staleAfterSeconds: staleAfterSeconds,
    );

    final PatientTelemetryState telemetryState = switch (assessment.freshness) {
      TelemetryFreshness.live => PatientTelemetryState.live,
      TelemetryFreshness.stale => PatientTelemetryState.stale,
      TelemetryFreshness.noRecentSignal =>
        PatientTelemetryState.noRecentSignal,
    };

    final String signalAgeLabel = switch (telemetryState) {
      PatientTelemetryState.live => assessment.lastSignalDurationLabel != null
          ? 'Last update: ${assessment.lastSignalDurationLabel} ago'
          : 'Last update: Just now',
      PatientTelemetryState.stale => assessment.lastSignalDurationLabel != null
          ? 'Latest recorded: ${assessment.lastSignalDurationLabel} ago'
          : 'Latest recorded (stale)',
      PatientTelemetryState.noRecentSignal =>
        assessment.lastSignalDurationLabel != null
            ? 'Last signal: ${assessment.lastSignalDurationLabel} ago'
            : 'No recent signal',
    };

    // Build chronological trend data only from real backend readings with timestamps.
    final readingsForSeries = <ApiVitalReading>[
      ...sortedDesc,
      if (sortedDesc.isEmpty &&
          patient.latestVital != null &&
          patient.latestVital!.recordedAt != null &&
          telemetryState != PatientTelemetryState.noRecentSignal)
        ApiVitalReading(
          id: patient.latestVital!.id,
          patientId: patient.id,
          patientCode: patient.patientCode,
          patientName: patient.fullName,
          ward: patient.ward,
          bedNumber: patient.bedNumber,
          heartRate: patient.latestVital!.heartRate,
          spo2: patient.latestVital!.spo2,
          telemetryStatus: patient.latestVital!.telemetryStatus,
          clinicalStatus: patient.latestVital!.clinicalStatus,
          recordedAt: patient.latestVital!.recordedAt,
        ),
    ];

    final chronological = readingsForSeries.reversed.toList();
    final cutoff15Min = currentTime.subtract(const Duration(minutes: 15));
    final cutoff1Hour = currentTime.subtract(const Duration(hours: 1));

    List<VitalTrendPoint> buildHrSeries(DateTime cutoff) {
      final pts = <VitalTrendPoint>[];
      for (final r in chronological) {
        final ts = r.recordedAt?.toUtc();
        final tStatus = r.telemetryStatus.trim().toLowerCase();
        if (ts == null ||
            ts.isBefore(cutoff) ||
            tStatus == 'missing' ||
            tStatus == 'sensor_error' ||
            r.heartRate == null) {
          continue;
        }
        final hr = r.heartRate!;
        pts.add(
          VitalTrendPoint(
            timeLabel: _formatShortTime(ts),
            value: hr.toDouble(),
            isCritical: hr < 50 || hr > 100,
          ),
        );
      }
      return pts.length > 10 ? pts.sublist(pts.length - 10) : pts;
    }

    List<VitalTrendPoint> buildSpo2Series(DateTime cutoff) {
      final pts = <VitalTrendPoint>[];
      for (final r in chronological) {
        final ts = r.recordedAt?.toUtc();
        final tStatus = r.telemetryStatus.trim().toLowerCase();
        if (ts == null ||
            ts.isBefore(cutoff) ||
            tStatus == 'missing' ||
            tStatus == 'sensor_error' ||
            r.spo2 == null) {
          continue;
        }
        final spo2 = r.spo2!;
        pts.add(
          VitalTrendPoint(
            timeLabel: _formatShortTime(ts),
            value: spo2.toDouble(),
            isCritical: spo2 < 92,
          ),
        );
      }
      return pts.length > 10 ? pts.sublist(pts.length - 10) : pts;
    }

    final recentEntries = readingsForSeries.take(10).map((r) {
      final tStatus = r.telemetryStatus.trim().toLowerCase();
      final cStatus = r.clinicalStatus.trim().toLowerCase();
      final isMissing = tStatus == 'missing' ||
          tStatus == 'sensor_error' ||
          (r.heartRate == null && r.spo2 == null);
      final isReadingCritical = !isMissing &&
          ((r.heartRate != null &&
                  (r.heartRate! < 50 || r.heartRate! > 100)) ||
              (r.spo2 != null && r.spo2! < 92) ||
              cStatus == 'abnormal');

      final PatientDetailSeverity rowSeverity;
      if (isMissing) {
        rowSeverity = PatientDetailSeverity.noSignal;
      } else if (isReadingCritical) {
        rowSeverity = PatientDetailSeverity.critical;
      } else if (tStatus == 'stale' ||
          tStatus == 'partial' ||
          cStatus == 'unknown') {
        rowSeverity = PatientDetailSeverity.warning;
      } else {
        rowSeverity = PatientDetailSeverity.normal;
      }

      return VitalReadingEntry(
        timeLabel: r.recordedAt != null
            ? _formatReadingTimestamp(r.recordedAt!.toUtc())
            : 'Timestamp unavailable',
        heartRateBpm: isMissing ? null : r.heartRate,
        spo2Percent: isMissing ? null : r.spo2,
        severity: rowSeverity,
      );
    }).toList();

    final relevantAlerts = activeAlerts
        .where((a) => a.status == 'active' || a.status == 'acknowledged')
        .toList();
    final int resolvedAlertCount = relevantAlerts.isNotEmpty
        ? relevantAlerts.length
        : patient.activeAlertCount;
    final bool preAck = relevantAlerts.isNotEmpty &&
        relevantAlerts.every((a) => a.status == 'acknowledged');

    return PatientDetailData(
      backendPatientId: patient.id,
      patientId: patient.patientCode,
      patientName: patient.fullName,
      ward: patient.ward.trim().isEmpty ? null : patient.ward.trim(),
      bedNumber: assessment.bedLabel,
      telemetryState: telemetryState,
      signalAgeLabel: signalAgeLabel,
      heartRateBpm: assessment.heartRateBpm,
      spo2Percent: assessment.spo2Percent,
      hrTrend15Min: buildHrSeries(cutoff15Min),
      spo2Trend15Min: buildSpo2Series(cutoff15Min),
      hrTrend1Hour: buildHrSeries(cutoff1Hour),
      spo2Trend1Hour: buildSpo2Series(cutoff1Hour),
      recentReadings: recentEntries,
      isRestBacked: true,
      activeAlertCount: resolvedAlertCount,
      alertMessages: relevantAlerts
          .map((a) => a.message.trim())
          .where((m) => m.isNotEmpty)
          .toList(),
      hasPreAcknowledgedAlert: preAck,
    );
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

  /// Resolves a route argument from Live Ward or Patients & Beds into [PatientDetailData].
  factory PatientDetailData.fromRouteArgs(Object? args) {
    if (args is PatientDetailData) return args;

    if (args is WardPatient) {
      final state = switch (args.freshness) {
        TelemetryFreshness.live => PatientTelemetryState.live,
        TelemetryFreshness.stale => PatientTelemetryState.stale,
        TelemetryFreshness.noRecentSignal =>
          PatientTelemetryState.noRecentSignal,
      };
      return _presetForPatient(
        backendPatientId: args.backendId,
        id: args.id,
        name: args.name,
        bed: args.bedNumber,
        state: state,
        signalAgeLabel: args.signalAgeLabel,
        hr: args.heartRateBpm,
        spo2: args.spo2Percent,
      );
    }

    if (args is BedPatientItem && args.isOccupied) {
      final state = switch (args.freshness) {
        BedTelemetryFreshness.stale => PatientTelemetryState.stale,
        BedTelemetryFreshness.noRecentSignal =>
          PatientTelemetryState.noRecentSignal,
        BedTelemetryFreshness.live || null => PatientTelemetryState.live,
      };
      final String resolvedId = args.patientId ??
          (args.backendPatientId != null
              ? 'PT-${args.backendPatientId}'
              : 'PT-102');
      final String resolvedName = args.patientName ??
          (args.backendPatientId != null ? 'Assigned Patient' : 'R. Patil');
      return _presetForPatient(
        backendPatientId: args.backendPatientId,
        id: resolvedId,
        name: resolvedName,
        bed: args.bedNumber,
        state: state,
        signalAgeLabel: args.lastSignalLabel ??
            (args.backendPatientId != null
                ? 'Last update unavailable'
                : 'Last update: 3 sec ago'),
        hr: args.heartRateBpm,
        spo2: args.spo2Percent,
      );
    }

    return MockPatientDetails.criticalPatil;
  }

  static PatientDetailData _presetForPatient({
    required String id,
    required String name,
    required String bed,
    required PatientTelemetryState state,
    required String signalAgeLabel,
    required int? hr,
    required int? spo2,
    int? backendPatientId,
  }) {
    if (backendPatientId == null && id == 'PT-102' && hr == 124 && spo2 == 88) {
      return MockPatientDetails.criticalPatil;
    }
    if (state == PatientTelemetryState.noRecentSignal) {
      return PatientDetailData(
        backendPatientId: backendPatientId,
        patientId: id,
        patientName: name,
        bedNumber: bed,
        telemetryState: PatientTelemetryState.noRecentSignal,
        signalAgeLabel: signalAgeLabel,
        heartRateBpm: null,
        spo2Percent: null,
        hrTrend15Min: const [],
        spo2Trend15Min: const [],
        hrTrend1Hour: const [],
        spo2Trend1Hour: const [],
        recentReadings: const [
          VitalReadingEntry(
            timeLabel: '10:00 AM',
            heartRateBpm: 79,
            spo2Percent: 96,
            severity: PatientDetailSeverity.normal,
          ),
        ],
      );
    }
    if (state == PatientTelemetryState.stale) {
      final double hrVal = (hr ?? 96).toDouble();
      final double spo2Val = (spo2 ?? 92).toDouble();
      return PatientDetailData(
        backendPatientId: backendPatientId,
        patientId: id,
        patientName: name,
        bedNumber: bed,
        telemetryState: PatientTelemetryState.stale,
        signalAgeLabel: signalAgeLabel,
        heartRateBpm: hr,
        spo2Percent: spo2,
        hrTrend15Min: [
          VitalTrendPoint(timeLabel: '10:12', value: hrVal - 6),
          VitalTrendPoint(timeLabel: '10:16', value: hrVal - 4),
          VitalTrendPoint(timeLabel: '10:20', value: hrVal - 2),
          VitalTrendPoint(timeLabel: '10:24', value: hrVal),
        ],
        spo2Trend15Min: [
          VitalTrendPoint(timeLabel: '10:12', value: spo2Val + 2),
          VitalTrendPoint(timeLabel: '10:16', value: spo2Val + 1),
          VitalTrendPoint(timeLabel: '10:20', value: spo2Val),
          VitalTrendPoint(timeLabel: '10:24', value: spo2Val),
        ],
        hrTrend1Hour: [
          VitalTrendPoint(timeLabel: '09:30', value: hrVal - 10),
          VitalTrendPoint(timeLabel: '09:50', value: hrVal - 6),
          VitalTrendPoint(timeLabel: '10:10', value: hrVal - 2),
          VitalTrendPoint(timeLabel: '10:24', value: hrVal),
        ],
        spo2Trend1Hour: [
          VitalTrendPoint(timeLabel: '09:30', value: spo2Val + 3),
          VitalTrendPoint(timeLabel: '09:50', value: spo2Val + 2),
          VitalTrendPoint(timeLabel: '10:10', value: spo2Val + 1),
          VitalTrendPoint(timeLabel: '10:24', value: spo2Val),
        ],
        recentReadings: [
          VitalReadingEntry(
            timeLabel: '10:24 AM',
            heartRateBpm: hr,
            spo2Percent: spo2,
            severity: (hr != null && (hr > 100 || hr < 50)) ||
                    (spo2 != null && spo2 < 92)
                ? PatientDetailSeverity.critical
                : PatientDetailSeverity.warning,
          ),
          VitalReadingEntry(
            timeLabel: '10:18 AM',
            heartRateBpm: (hr ?? 94) - 4,
            spo2Percent: (spo2 ?? 92) + 1,
            severity: PatientDetailSeverity.normal,
          ),
        ],
      );
    }

    final int effectiveHr = hr ?? 78;
    final int effectiveSpo2 = spo2 ?? 97;
    final bool criticalHr = effectiveHr < 50 || effectiveHr > 100;
    final bool criticalSpo2 = effectiveSpo2 < 92;

    return PatientDetailData(
      backendPatientId: backendPatientId,
      patientId: id,
      patientName: name,
      bedNumber: bed,
      telemetryState: PatientTelemetryState.live,
      signalAgeLabel: signalAgeLabel,
      heartRateBpm: effectiveHr,
      spo2Percent: effectiveSpo2,
      hrTrend15Min: [
        VitalTrendPoint(timeLabel: '10:30', value: (effectiveHr - 8).toDouble()),
        VitalTrendPoint(timeLabel: '10:34', value: (effectiveHr - 5).toDouble()),
        VitalTrendPoint(timeLabel: '10:38', value: (effectiveHr - 2).toDouble()),
        VitalTrendPoint(
          timeLabel: '10:42',
          value: effectiveHr.toDouble(),
          isCritical: criticalHr,
        ),
      ],
      spo2Trend15Min: [
        VitalTrendPoint(timeLabel: '10:30', value: (effectiveSpo2 + 2).clamp(80, 100).toDouble()),
        VitalTrendPoint(timeLabel: '10:34', value: (effectiveSpo2 + 1).clamp(80, 100).toDouble()),
        VitalTrendPoint(timeLabel: '10:38', value: effectiveSpo2.toDouble()),
        VitalTrendPoint(
          timeLabel: '10:42',
          value: effectiveSpo2.toDouble(),
          isCritical: criticalSpo2,
        ),
      ],
      hrTrend1Hour: [
        VitalTrendPoint(timeLabel: '09:45', value: (effectiveHr - 10).toDouble()),
        VitalTrendPoint(timeLabel: '10:05', value: (effectiveHr - 6).toDouble()),
        VitalTrendPoint(timeLabel: '10:25', value: (effectiveHr - 3).toDouble()),
        VitalTrendPoint(
          timeLabel: '10:42',
          value: effectiveHr.toDouble(),
          isCritical: criticalHr,
        ),
      ],
      spo2Trend1Hour: [
        VitalTrendPoint(timeLabel: '09:45', value: (effectiveSpo2 + 3).clamp(80, 100).toDouble()),
        VitalTrendPoint(timeLabel: '10:05', value: (effectiveSpo2 + 2).clamp(80, 100).toDouble()),
        VitalTrendPoint(timeLabel: '10:25', value: (effectiveSpo2 + 1).clamp(80, 100).toDouble()),
        VitalTrendPoint(
          timeLabel: '10:42',
          value: effectiveSpo2.toDouble(),
          isCritical: criticalSpo2,
        ),
      ],
      recentReadings: [
        VitalReadingEntry(
          timeLabel: '10:42 AM',
          heartRateBpm: effectiveHr,
          spo2Percent: effectiveSpo2,
          severity: criticalHr || criticalSpo2
              ? PatientDetailSeverity.critical
              : PatientDetailSeverity.normal,
        ),
        VitalReadingEntry(
          timeLabel: '10:38 AM',
          heartRateBpm: effectiveHr - 3,
          spo2Percent: (effectiveSpo2 + 1).clamp(80, 100),
          severity: PatientDetailSeverity.normal,
        ),
      ],
    );
  }
}

/// Mock presets matching the approved mobile reference and test scenarios.
abstract final class MockPatientDetails {
  static const PatientDetailData criticalPatil = PatientDetailData(
    patientId: 'PT-102',
    patientName: 'R. Patil',
    bedNumber: 'Bed 02',
    telemetryState: PatientTelemetryState.live,
    signalAgeLabel: 'Last update: 3 sec ago',
    heartRateBpm: 124,
    spo2Percent: 88,
    hrTrend15Min: [
      VitalTrendPoint(timeLabel: '10:30', value: 96),
      VitalTrendPoint(timeLabel: '10:34', value: 105),
      VitalTrendPoint(timeLabel: '10:38', value: 118),
      VitalTrendPoint(timeLabel: '10:42', value: 124, isCritical: true),
    ],
    spo2Trend15Min: [
      VitalTrendPoint(timeLabel: '10:30', value: 94),
      VitalTrendPoint(timeLabel: '10:34', value: 92),
      VitalTrendPoint(timeLabel: '10:38', value: 90),
      VitalTrendPoint(timeLabel: '10:42', value: 88, isCritical: true),
    ],
    hrTrend1Hour: [
      VitalTrendPoint(timeLabel: '09:45', value: 84),
      VitalTrendPoint(timeLabel: '10:05', value: 92),
      VitalTrendPoint(timeLabel: '10:25', value: 104),
      VitalTrendPoint(timeLabel: '10:42', value: 124, isCritical: true),
    ],
    spo2Trend1Hour: [
      VitalTrendPoint(timeLabel: '09:45', value: 96),
      VitalTrendPoint(timeLabel: '10:05', value: 95),
      VitalTrendPoint(timeLabel: '10:25', value: 92),
      VitalTrendPoint(timeLabel: '10:42', value: 88, isCritical: true),
    ],
    recentReadings: [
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
  );

  static const PatientDetailData normalSharma = PatientDetailData(
    patientId: 'PT-101',
    patientName: 'A. Sharma',
    bedNumber: 'Bed 01',
    telemetryState: PatientTelemetryState.live,
    signalAgeLabel: 'Last update: 8 sec ago',
    heartRateBpm: 78,
    spo2Percent: 97,
    hrTrend15Min: [
      VitalTrendPoint(timeLabel: '10:30', value: 75),
      VitalTrendPoint(timeLabel: '10:34', value: 76),
      VitalTrendPoint(timeLabel: '10:38', value: 79),
      VitalTrendPoint(timeLabel: '10:42', value: 78),
    ],
    spo2Trend15Min: [
      VitalTrendPoint(timeLabel: '10:30', value: 97),
      VitalTrendPoint(timeLabel: '10:34', value: 98),
      VitalTrendPoint(timeLabel: '10:38', value: 97),
      VitalTrendPoint(timeLabel: '10:42', value: 97),
    ],
    hrTrend1Hour: [
      VitalTrendPoint(timeLabel: '09:45', value: 74),
      VitalTrendPoint(timeLabel: '10:05', value: 76),
      VitalTrendPoint(timeLabel: '10:25', value: 77),
      VitalTrendPoint(timeLabel: '10:42', value: 78),
    ],
    spo2Trend1Hour: [
      VitalTrendPoint(timeLabel: '09:45', value: 98),
      VitalTrendPoint(timeLabel: '10:05', value: 97),
      VitalTrendPoint(timeLabel: '10:25', value: 97),
      VitalTrendPoint(timeLabel: '10:42', value: 97),
    ],
    recentReadings: [
      VitalReadingEntry(
        timeLabel: '10:42 AM',
        heartRateBpm: 78,
        spo2Percent: 97,
        severity: PatientDetailSeverity.normal,
      ),
      VitalReadingEntry(
        timeLabel: '10:38 AM',
        heartRateBpm: 79,
        spo2Percent: 97,
        severity: PatientDetailSeverity.normal,
      ),
    ],
  );

  static const PatientDetailData staleJoshi = PatientDetailData(
    patientId: 'PT-103',
    patientName: 'S. Joshi',
    bedNumber: 'Bed 03',
    telemetryState: PatientTelemetryState.stale,
    signalAgeLabel: 'Latest recorded: 18 min ago',
    heartRateBpm: 92,
    spo2Percent: 94,
    hrTrend15Min: [
      VitalTrendPoint(timeLabel: '10:12', value: 88),
      VitalTrendPoint(timeLabel: '10:16', value: 90),
      VitalTrendPoint(timeLabel: '10:20', value: 91),
      VitalTrendPoint(timeLabel: '10:24', value: 92),
    ],
    spo2Trend15Min: [
      VitalTrendPoint(timeLabel: '10:12', value: 95),
      VitalTrendPoint(timeLabel: '10:16', value: 95),
      VitalTrendPoint(timeLabel: '10:20', value: 94),
      VitalTrendPoint(timeLabel: '10:24', value: 94),
    ],
    hrTrend1Hour: [
      VitalTrendPoint(timeLabel: '09:30', value: 86),
      VitalTrendPoint(timeLabel: '09:50', value: 89),
      VitalTrendPoint(timeLabel: '10:10', value: 91),
      VitalTrendPoint(timeLabel: '10:24', value: 92),
    ],
    spo2Trend1Hour: [
      VitalTrendPoint(timeLabel: '09:30', value: 96),
      VitalTrendPoint(timeLabel: '09:50', value: 95),
      VitalTrendPoint(timeLabel: '10:10', value: 94),
      VitalTrendPoint(timeLabel: '10:24', value: 94),
    ],
    recentReadings: [
      VitalReadingEntry(
        timeLabel: '10:24 AM',
        heartRateBpm: 92,
        spo2Percent: 94,
        severity: PatientDetailSeverity.warning,
      ),
    ],
  );

  static const PatientDetailData noSignalShah = PatientDetailData(
    patientId: 'PT-104',
    patientName: 'M. Shah',
    bedNumber: 'Bed 04',
    telemetryState: PatientTelemetryState.noRecentSignal,
    signalAgeLabel: 'Last signal: 42 min ago',
    heartRateBpm: null,
    spo2Percent: null,
    hrTrend15Min: [],
    spo2Trend15Min: [],
    hrTrend1Hour: [],
    spo2Trend1Hour: [],
    recentReadings: [
      VitalReadingEntry(
        timeLabel: '10:00 AM',
        heartRateBpm: 80,
        spo2Percent: 96,
        severity: PatientDetailSeverity.normal,
      ),
    ],
  );
}
