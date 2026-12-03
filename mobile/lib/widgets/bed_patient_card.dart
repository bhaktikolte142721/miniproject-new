import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../models/bed_patient.dart';
import 'sentinel_status_indicator.dart';

/// Reusable clinical bed & patient monitoring card for the Patients & Beds screen.
///
/// Renders occupied beds with a left severity accent bar, bed badge, patient identity,
/// HR/SpO₂ vital pills, freshness/severity badges, and a `View Patient` action.
/// Renders available beds as a clean compact occupancy row without patient navigation.
class BedPatientCard extends StatelessWidget {
  const BedPatientCard({
    required this.item,
    super.key,
    this.onViewPatient,
  });

  final BedPatientItem item;
  final VoidCallback? onViewPatient;

  @override
  Widget build(BuildContext context) {
    if (item.isAvailable) {
      return _AvailableBedCard(item: item);
    }
    return _OccupiedBedCard(
      item: item,
      onViewPatient: onViewPatient,
    );
  }
}

class _OccupiedBedCard extends StatelessWidget {
  const _OccupiedBedCard({
    required this.item,
    required this.onViewPatient,
  });

  final BedPatientItem item;
  final VoidCallback? onViewPatient;

  @override
  Widget build(BuildContext context) {
    final BedPatientSeverity severity =
        item.severity ?? BedPatientSeverity.normal;
    final BedTelemetryFreshness freshness =
        item.freshness ?? BedTelemetryFreshness.live;
    final bool isNoSignal = freshness == BedTelemetryFreshness.noRecentSignal ||
        severity == BedPatientSeverity.noSignal;
    final bool isStale = freshness == BedTelemetryFreshness.stale;
    final bool isCritical = severity == BedPatientSeverity.critical;

    final Color stripeColor;
    if (isNoSignal) {
      stripeColor = AppColors.statusNoSignal;
    } else {
      switch (severity) {
        case BedPatientSeverity.normal:
          stripeColor = AppColors.statusNormal;
        case BedPatientSeverity.attention:
          stripeColor = AppColors.statusWarning;
        case BedPatientSeverity.critical:
          stripeColor = AppColors.statusCritical;
        case BedPatientSeverity.noSignal:
          stripeColor = AppColors.statusNoSignal;
      }
    }

    final ClinicalStatusLevel statusLevel;
    final String statusLabel;
    if (isNoSignal) {
      // NO RECENT SIGNAL must never appear as Normal.
      statusLevel = ClinicalStatusLevel.noSignal;
      statusLabel = 'No Recent Signal';
    } else {
      switch (severity) {
        case BedPatientSeverity.normal:
          statusLevel = ClinicalStatusLevel.normal;
          statusLabel = 'Normal';
        case BedPatientSeverity.attention:
          statusLevel = ClinicalStatusLevel.warning;
          statusLabel = 'Attention';
        case BedPatientSeverity.critical:
          statusLevel = ClinicalStatusLevel.critical;
          statusLabel = 'Critical';
        case BedPatientSeverity.noSignal:
          statusLevel = ClinicalStatusLevel.noSignal;
          statusLabel = 'No Recent Signal';
      }
    }

    final Color vitalValueColor;
    if (isNoSignal) {
      vitalValueColor = AppColors.textMuted;
    } else if (isCritical) {
      vitalValueColor = AppColors.statusCritical;
    } else if (isStale || severity == BedPatientSeverity.attention) {
      vitalValueColor = AppColors.statusWarning;
    } else {
      vitalValueColor = AppColors.statusNormal;
    }

    final String patientName = item.patientName ?? 'Unassigned Patient';
    final String patientId = item.patientId ?? '';
    final String semanticText =
        '${item.bedNumber}, Occupied by $patientName'
        '${patientId.isNotEmpty ? ', ID $patientId' : ''}, '
        'Status $statusLabel, Telemetry ${freshness.label}, '
        'Heart rate ${item.heartRateBpm != null ? '${item.heartRateBpm} bpm' : 'unavailable'}, '
        'SpO2 ${item.spo2Percent != null ? '${item.spo2Percent}%' : 'unavailable'}.';

    return Semantics(
      button: true,
      label: semanticText,
      child: Material(
        color: AppColors.creamBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          side: BorderSide(
            color: isCritical
                ? AppColors.statusCriticalBorder
                : AppColors.borderSubtle,
            width: isCritical ? 1.2 : AppSpacing.borderThin,
          ),
        ),
        child: InkWell(
          onTap: onViewPatient,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          child: IntrinsicHeight(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs + 2,
                AppSpacing.sm,
                AppSpacing.sm + 2,
                AppSpacing.sm,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 5,
                    decoration: BoxDecoration(
                      color: stripeColor,
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            _BedBadge(bedNumber: item.bedNumber),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (!isNoSignal)
                                  SentinelStatusIndicator(
                                    level: isStale
                                        ? ClinicalStatusLevel.warning
                                        : ClinicalStatusLevel.normal,
                                    label: freshness.label,
                                    compact: true,
                                  ),
                                SentinelStatusIndicator(
                                  level: statusLevel,
                                  label: statusLabel,
                                  compact: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs + 2),
                        Row(
                          children: [
                            const Icon(
                              Icons.account_circle_outlined,
                              size: 22,
                              color: AppColors.textCharcoal,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      patientName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.sectionTitle.copyWith(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  if (patientId.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      '• $patientId',
                                      style: AppTypography.caption,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (isStale) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs + 2,
                              vertical: AppSpacing.xxs + 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.statusWarningSurface,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              border: Border.all(
                                color: AppColors.statusWarningBorder,
                                width: AppSpacing.borderThin,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.history_toggle_off_rounded,
                                  size: 14,
                                  color: AppColors.statusWarning,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Latest recorded values (stale — not live telemetry)',
                                    style: AppTypography.caption.copyWith(
                                      color: AppColors.statusWarning,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xs + 2),
                        Row(
                          children: [
                            Expanded(
                              child: _BedVitalPill(
                                icon: Icons.favorite_outline_rounded,
                                label: 'HR',
                                value: item.heartRateBpm != null
                                    ? '${item.heartRateBpm} bpm'
                                    : '--',
                                valueColor: vitalValueColor,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: _BedVitalPill(
                                icon: Icons.air_outlined,
                                label: 'SpO₂',
                                value: item.spo2Percent != null
                                    ? '${item.spo2Percent}%'
                                    : '--',
                                valueColor: vitalValueColor,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xs + 2),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.access_time_rounded,
                                  size: 14,
                                  color: AppColors.textMuted,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    item.lastSignalLabel ?? 'Signal unavailable',
                                    style: AppTypography.caption.copyWith(
                                      color: isStale
                                          ? AppColors.statusWarning
                                          : AppColors.textSecondary,
                                      fontWeight: isStale
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                                vertical: AppSpacing.xxs + 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.navyPrimary,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.pill),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'View Patient',
                                    style: AppTypography.badge.copyWith(
                                      color: AppColors.surfaceWhite,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    size: 16,
                                    color: AppColors.surfaceWhite,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AvailableBedCard extends StatelessWidget {
  const _AvailableBedCard({required this.item});

  final BedPatientItem item;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '${item.bedNumber}, Available bed, no patient assigned',
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: AppColors.creamBackground,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: AppColors.borderSubtle,
            width: AppSpacing.borderThin,
          ),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            _BedBadge(bedNumber: item.bedNumber),
            const SentinelStatusIndicator(
              level: ClinicalStatusLevel.normal,
              label: 'Available',
              compact: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _BedBadge extends StatelessWidget {
  const _BedBadge({required this.bedNumber});

  final String bedNumber;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm - 2,
        vertical: AppSpacing.xxs + 1,
      ),
      decoration: BoxDecoration(
        color: AppColors.mustard,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.bed_outlined,
            size: 15,
            color: AppColors.navyDark,
          ),
          const SizedBox(width: 5),
          Text(
            bedNumber,
            style: AppTypography.badge.copyWith(
              color: AppColors.navyDark,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _BedVitalPill extends StatelessWidget {
  const _BedVitalPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.textCharcoal),
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTypography.caption.copyWith(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.cardTitle.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
