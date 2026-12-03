import 'api/api_models.dart';
import 'ward_patient.dart';

/// Bed occupancy classification on the Patients & Beds screen.
enum BedOccupancyStatus {
  occupied,
  available,
}

extension BedOccupancyLabel on BedOccupancyStatus {
  String get label {
    switch (this) {
      case BedOccupancyStatus.occupied:
        return 'OCCUPIED';
      case BedOccupancyStatus.available:
        return 'AVAILABLE';
    }
  }
}

/// Patient clinical severity state for an occupied bed.
enum BedPatientSeverity {
  normal,
  attention,
  critical,
  noSignal,
}

extension BedPatientSeverityLabel on BedPatientSeverity {
  String get label {
    switch (this) {
      case BedPatientSeverity.normal:
        return 'Normal';
      case BedPatientSeverity.attention:
        return 'Attention';
      case BedPatientSeverity.critical:
        return 'Critical';
      case BedPatientSeverity.noSignal:
        return 'No Recent Signal';
    }
  }
}

/// Telemetry freshness classification shown on occupied patient beds.
enum BedTelemetryFreshness {
  live,
  stale,
  noRecentSignal,
}

extension BedTelemetryFreshnessLabel on BedTelemetryFreshness {
  String get label {
    switch (this) {
      case BedTelemetryFreshness.live:
        return 'LIVE';
      case BedTelemetryFreshness.stale:
        return 'STALE';
      case BedTelemetryFreshness.noRecentSignal:
        return 'NO RECENT SIGNAL';
    }
  }
}

/// Filter options shown in the Patients & Beds filter bar.
enum BedFilterOption {
  all,
  occupied,
  available,
  critical,
  attention,
  noSignal,
}

extension BedFilterOptionLabel on BedFilterOption {
  String get label {
    switch (this) {
      case BedFilterOption.all:
        return 'All';
      case BedFilterOption.occupied:
        return 'Occupied';
      case BedFilterOption.available:
        return 'Available';
      case BedFilterOption.critical:
        return 'Critical';
      case BedFilterOption.attention:
        return 'Attention';
      case BedFilterOption.noSignal:
        return 'No Signal';
    }
  }
}

/// Read-only model representing a hospital bed and optional assigned patient.
class BedPatientItem {
  const BedPatientItem({
    required this.bedNumber,
    required this.occupancyStatus,
    this.backendPatientId,
    this.patientId,
    this.patientName,
    this.ward,
    this.heartRateBpm,
    this.spo2Percent,
    this.severity,
    this.freshness,
    this.lastSignalLabel,
  });

  /// Maps an authenticated REST [ApiPatient] (with optional [fallbackVital])
  /// into an occupied [BedPatientItem] obeying the shared clinical & freshness rules.
  factory BedPatientItem.fromApiPatient(
    ApiPatient patient, {
    ApiVitalReading? fallbackVital,
    DateTime? now,
    int staleAfterSeconds = WardPatient.defaultStaleAfterSeconds,
  }) {
    final assessment = WardPatient.assessTelemetry(
      patient,
      fallbackVital: fallbackVital,
      now: now,
      staleAfterSeconds: staleAfterSeconds,
    );

    final BedTelemetryFreshness freshness = switch (assessment.freshness) {
      TelemetryFreshness.live => BedTelemetryFreshness.live,
      TelemetryFreshness.stale => BedTelemetryFreshness.stale,
      TelemetryFreshness.noRecentSignal =>
        BedTelemetryFreshness.noRecentSignal,
    };

    final BedPatientSeverity severity = switch (assessment.severity) {
      PatientSeverity.normal => BedPatientSeverity.normal,
      PatientSeverity.warning => BedPatientSeverity.attention,
      PatientSeverity.critical => BedPatientSeverity.critical,
      PatientSeverity.noSignal => BedPatientSeverity.noSignal,
    };

    final String lastSignalLabel = switch (freshness) {
      BedTelemetryFreshness.noRecentSignal =>
        assessment.lastSignalDurationLabel != null
            ? 'Last signal: ${assessment.lastSignalDurationLabel} ago'
            : 'No recent signal',
      BedTelemetryFreshness.stale =>
        assessment.lastSignalDurationLabel != null
            ? 'Latest recorded (not live): ${assessment.lastSignalDurationLabel} ago'
            : 'Latest recorded (not live)',
      BedTelemetryFreshness.live => assessment.lastSignalDurationLabel != null
          ? 'Last update: ${assessment.lastSignalDurationLabel} ago'
          : 'Last update: Just now',
    };

    return BedPatientItem(
      bedNumber: assessment.bedLabel,
      occupancyStatus: BedOccupancyStatus.occupied,
      backendPatientId: patient.id,
      patientId: patient.patientCode,
      patientName: patient.fullName,
      ward: patient.ward.trim().isEmpty ? null : patient.ward.trim(),
      heartRateBpm: assessment.heartRateBpm,
      spo2Percent: assessment.spo2Percent,
      severity: severity,
      freshness: freshness,
      lastSignalLabel: lastSignalLabel,
    );
  }

  /// Derives the combined list of occupied beds from active patients plus any
  /// explicitly known unoccupied bed identifiers without inventing fake patients.
  static List<BedPatientItem> buildBedListFromPatients(
    List<ApiPatient> patients, {
    Map<int, ApiVitalReading> latestVitalsByPatientId = const {},
    List<String> knownBedNumbers = const <String>[],
    DateTime? now,
    int staleAfterSeconds = WardPatient.defaultStaleAfterSeconds,
  }) {
    final items = <BedPatientItem>[
      for (final patient in patients)
        BedPatientItem.fromApiPatient(
          patient,
          fallbackVital: latestVitalsByPatientId[patient.id],
          now: now,
          staleAfterSeconds: staleAfterSeconds,
        ),
    ];

    if (knownBedNumbers.isNotEmpty) {
      final occupiedNormalized = items
          .map((item) => item.bedNumber.trim().toLowerCase())
          .toSet();
      for (final bedNumber in knownBedNumbers) {
        final trimmed = bedNumber.trim();
        if (trimmed.isEmpty) continue;
        if (!occupiedNormalized.contains(trimmed.toLowerCase())) {
          items.add(
            BedPatientItem(
              bedNumber: trimmed,
              occupancyStatus: BedOccupancyStatus.available,
            ),
          );
          occupiedNormalized.add(trimmed.toLowerCase());
        }
      }
    }

    return items;
  }

  final String bedNumber;
  final BedOccupancyStatus occupancyStatus;
  final int? backendPatientId;
  final String? patientId;
  final String? patientName;
  final String? ward;
  final int? heartRateBpm;
  final int? spo2Percent;
  final BedPatientSeverity? severity;
  final BedTelemetryFreshness? freshness;
  final String? lastSignalLabel;

  bool get isOccupied => occupancyStatus == BedOccupancyStatus.occupied;
  bool get isAvailable => occupancyStatus == BedOccupancyStatus.available;
}

/// Local UI-only mock bed & patient dataset (not live clinical data).
abstract final class MockBedPatientsData {
  static const int activeCriticalAlertCount = 2;

  static const List<BedPatientItem> beds = [
    BedPatientItem(
      bedNumber: 'Bed 01',
      occupancyStatus: BedOccupancyStatus.occupied,
      patientId: 'PT-101',
      patientName: 'A. Sharma',
      heartRateBpm: 78,
      spo2Percent: 97,
      severity: BedPatientSeverity.normal,
      freshness: BedTelemetryFreshness.live,
      lastSignalLabel: 'Last update: 8 sec ago',
    ),
    BedPatientItem(
      bedNumber: 'Bed 02',
      occupancyStatus: BedOccupancyStatus.occupied,
      patientId: 'PT-102',
      patientName: 'R. Patil',
      heartRateBpm: 124,
      spo2Percent: 88,
      severity: BedPatientSeverity.critical,
      freshness: BedTelemetryFreshness.live,
      lastSignalLabel: 'Last update: 3 sec ago',
    ),
    BedPatientItem(
      bedNumber: 'Bed 03',
      occupancyStatus: BedOccupancyStatus.occupied,
      patientId: 'PT-103',
      patientName: 'S. Joshi',
      heartRateBpm: 76,
      spo2Percent: 96,
      severity: BedPatientSeverity.normal,
      freshness: BedTelemetryFreshness.live,
      lastSignalLabel: 'Last update: 5 sec ago',
    ),
    BedPatientItem(
      bedNumber: 'Bed 04',
      occupancyStatus: BedOccupancyStatus.occupied,
      patientId: 'PT-104',
      patientName: 'M. Shah',
      severity: BedPatientSeverity.noSignal,
      freshness: BedTelemetryFreshness.noRecentSignal,
      lastSignalLabel: 'Last signal: 4 min ago',
    ),
    BedPatientItem(
      bedNumber: 'Bed 05',
      occupancyStatus: BedOccupancyStatus.available,
    ),
    BedPatientItem(
      bedNumber: 'Bed 06',
      occupancyStatus: BedOccupancyStatus.occupied,
      patientId: 'PT-106',
      patientName: 'K. Verma',
      heartRateBpm: 106,
      spo2Percent: 92,
      severity: BedPatientSeverity.attention,
      freshness: BedTelemetryFreshness.stale,
      lastSignalLabel: 'Latest recorded (not live): 16 min ago',
    ),
    BedPatientItem(
      bedNumber: 'Bed 07',
      occupancyStatus: BedOccupancyStatus.occupied,
      patientId: 'PT-107',
      patientName: 'P. Nair',
      heartRateBpm: 43,
      spo2Percent: 89,
      severity: BedPatientSeverity.critical,
      freshness: BedTelemetryFreshness.live,
      lastSignalLabel: 'Last update: 6 sec ago',
    ),
    BedPatientItem(
      bedNumber: 'Bed 08',
      occupancyStatus: BedOccupancyStatus.available,
    ),
  ];
}
