import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../models/ward_patient.dart';
import 'sentinel_status_indicator.dart';

/// Reusable clinical patient monitoring card for the SENTINEL-Ward Live Ward feed.
///
/// Communicates bed assignment, patient identity, HR/SpO₂ vitals, clinical severity,
/// and telemetry freshness (`LIVE`, `STALE`, `NO RECENT SIGNAL`) without relying on color alone.
class PatientMonitoringCard extends StatelessWidget {
  const PatientMonitoringCard({
    required this.patient,
    required this.onTap,
    super.key,
  });

  final WardPatient patient;
  final VoidCallback onTap;

  static const BorderRadius _cardBorderRadius =
      BorderRadius.all(Radius.circular(AppRadius.lg));
  static const RoundedRectangleBorder _criticalCardShape = RoundedRectangleBorder(
    borderRadius: _cardBorderRadius,
    side: BorderSide(color: AppColors.statusCriticalBorder, width: 1.4),
  );
  static const RoundedRectangleBorder _noSignalCardShape = RoundedRectangleBorder(
    borderRadius: _cardBorderRadius,
    side: BorderSide(
      color: AppColors.statusNoSignalBorder,
      width: AppSpacing.borderThin,
    ),
  );
  static const RoundedRectangleBorder _warningCardShape = RoundedRectangleBorder(
    borderRadius: _cardBorderRadius,
    side: BorderSide(color: AppColors.statusWarningBorder, width: 1.2),
  );
  static const RoundedRectangleBorder _normalCardShape = RoundedRectangleBorder(
    borderRadius: _cardBorderRadius,
    side: BorderSide(
      color: AppColors.borderSubtle,
      width: AppSpacing.borderThin,
    ),
  );

  // Opaque equivalent of surfaceWhite at 0.85 alpha over statusCriticalSurface
  // to avoid per-card translucent blending during list scrolling.
  static const Color _criticalTileBackground = Color(0xFFFFFCFC);
  static const BoxDecoration _criticalTileDecoration = BoxDecoration(
    color: _criticalTileBackground,
    borderRadius: BorderRadius.all(Radius.circular(AppRadius.md)),
    border: Border.fromBorderSide(
      BorderSide(
        color: AppColors.statusCriticalBorder,
        width: AppSpacing.borderThin,
      ),
    ),
  );
  static const BoxDecoration _defaultTileDecoration = BoxDecoration(
    color: AppColors.surfaceMuted,
    borderRadius: BorderRadius.all(Radius.circular(AppRadius.md)),
    border: Border.fromBorderSide(
      BorderSide(
        color: AppColors.borderSubtle,
        width: AppSpacing.borderThin,
      ),
    ),
  );

  static const BoxDecoration _staleNoticeDecoration = BoxDecoration(
    color: AppColors.statusWarningSurface,
    borderRadius: BorderRadius.all(Radius.circular(AppRadius.sm)),
    border: Border.fromBorderSide(
      BorderSide(
        color: AppColors.statusWarningBorder,
        width: AppSpacing.borderThin,
      ),
    ),
  );
  static const BoxDecoration _noSignalNoticeDecoration = BoxDecoration(
    color: AppColors.statusNoSignalSurface,
    borderRadius: BorderRadius.all(Radius.circular(AppRadius.sm)),
    border: Border.fromBorderSide(
      BorderSide(
        color: AppColors.statusNoSignalBorder,
        width: AppSpacing.borderThin,
      ),
    ),
  );

  static final TextStyle _bedCriticalStyle =
      AppTypography.label.copyWith(color: AppColors.statusCritical);
  static final TextStyle _bedDefaultStyle =
      AppTypography.label.copyWith(color: AppColors.textCharcoal);
  static final TextStyle _patientNameStyle =
      AppTypography.screenTitle.copyWith(fontSize: 18);
  static final TextStyle _vitalCriticalStyle =
      AppTypography.sectionTitle.copyWith(
    fontSize: 16,
    color: AppColors.statusCritical,
  );
  static final TextStyle _vitalNoSignalStyle =
      AppTypography.sectionTitle.copyWith(
    fontSize: 16,
    color: AppColors.textMuted,
  );
  static final TextStyle _vitalStaleStyle = AppTypography.sectionTitle.copyWith(
    fontSize: 16,
    color: AppColors.textSecondary,
  );
  static final TextStyle _vitalNormalStyle =
      AppTypography.sectionTitle.copyWith(
    fontSize: 16,
    color: AppColors.textCharcoal,
  );
  static final TextStyle _ageStaleStyle = AppTypography.caption.copyWith(
    color: AppColors.statusWarning,
    fontWeight: FontWeight.w600,
  );
  static final TextStyle _ageDefaultStyle = AppTypography.caption.copyWith(
    color: AppColors.textMuted,
    fontWeight: FontWeight.w500,
  );
  static final TextStyle _noticeStaleStyle = AppTypography.caption.copyWith(
    color: AppColors.statusWarning,
    fontWeight: FontWeight.w600,
  );
  static final TextStyle _noticeNoSignalStyle = AppTypography.caption.copyWith(
    color: AppColors.statusNoSignal,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    final bool isCritical = patient.severity == PatientSeverity.critical;
    final bool isNoSignal =
        patient.freshness == TelemetryFreshness.noRecentSignal ||
        patient.severity == PatientSeverity.noSignal;
    final bool isStale = patient.freshness == TelemetryFreshness.stale;

    final Color cardBackground;
    final RoundedRectangleBorder cardShape;

    if (isCritical) {
      cardBackground = AppColors.statusCriticalSurface;
      cardShape = _criticalCardShape;
    } else if (isNoSignal) {
      cardBackground = AppColors.surfaceMuted;
      cardShape = _noSignalCardShape;
    } else if (isStale || patient.severity == PatientSeverity.warning) {
      cardBackground = AppColors.surfaceWhite;
      cardShape = _warningCardShape;
    } else {
      cardBackground = AppColors.surfaceWhite;
      cardShape = _normalCardShape;
    }

    final ClinicalStatusLevel freshnessLevel;
    switch (patient.freshness) {
      case TelemetryFreshness.live:
        freshnessLevel = ClinicalStatusLevel.normal;
      case TelemetryFreshness.stale:
        freshnessLevel = ClinicalStatusLevel.warning;
      case TelemetryFreshness.noRecentSignal:
        freshnessLevel = ClinicalStatusLevel.noSignal;
    }

    // Ensure NO RECENT SIGNAL never displays a Normal clinical status.
    final ClinicalStatusLevel severityLevel;
    final String severityLabel;
    if (isNoSignal) {
      severityLevel = ClinicalStatusLevel.noSignal;
      severityLabel = 'No Signal';
    } else {
      switch (patient.severity) {
        case PatientSeverity.critical:
          severityLevel = ClinicalStatusLevel.critical;
          severityLabel = 'Critical';
        case PatientSeverity.warning:
          severityLevel = ClinicalStatusLevel.warning;
          severityLabel = 'Warning';
        case PatientSeverity.normal:
          severityLevel = ClinicalStatusLevel.normal;
          severityLabel = 'Normal';
        case PatientSeverity.noSignal:
          severityLevel = ClinicalStatusLevel.noSignal;
          severityLabel = 'No Signal';
      }
    }

    final TextStyle vitalValueStyle;
    if (isCritical) {
      vitalValueStyle = _vitalCriticalStyle;
    } else if (isNoSignal) {
      vitalValueStyle = _vitalNoSignalStyle;
    } else if (isStale) {
      vitalValueStyle = _vitalStaleStyle;
    } else {
      vitalValueStyle = _vitalNormalStyle;
    }

    final BoxDecoration tileDecoration =
        isCritical ? _criticalTileDecoration : _defaultTileDecoration;

    final String semanticSummary =
        '${patient.name}, ${patient.bedNumber}, ID ${patient.id}, '
        'Status $severityLabel, Telemetry ${patient.freshness.label}, '
        'Heart rate ${patient.heartRateBpm != null ? '${patient.heartRateBpm} beats per minute' : 'unavailable'}, '
        'Oxygen saturation ${patient.spo2Percent != null ? '${patient.spo2Percent} percent' : 'unavailable'}. '
        '${patient.signalAgeLabel}';

    return Semantics(
      button: true,
      label: semanticSummary,
      child: Material(
        color: cardBackground,
        shape: cardShape,
        child: InkWell(
          onTap: onTap,
          borderRadius: _cardBorderRadius,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bed_outlined,
                          size: 16,
                          color: isCritical
                              ? AppColors.statusCritical
                              : AppColors.navyPrimary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          patient.bedNumber,
                          style: isCritical
                              ? _bedCriticalStyle
                              : _bedDefaultStyle,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '• ${patient.id}',
                          style: AppTypography.caption,
                        ),
                      ],
                    ),
                    SentinelStatusIndicator(
                      level: freshnessLevel,
                      label: patient.freshness.label,
                      compact: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        patient.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _patientNameStyle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                  ],
                ),
                if (isStale) ...[
                  const SizedBox(height: AppSpacing.xs),
                  _TelemetryNoticeBanner(
                    icon: Icons.history_toggle_off_rounded,
                    message:
                        'Latest recorded vitals (stale — not current live values)',
                    foreground: AppColors.statusWarning,
                    decoration: _staleNoticeDecoration,
                    textStyle: _noticeStaleStyle,
                  ),
                ] else if (isNoSignal) ...[
                  const SizedBox(height: AppSpacing.xs),
                  _TelemetryNoticeBanner(
                    icon: Icons.portable_wifi_off_rounded,
                    message:
                        'No recent signal — check sensor or device connection',
                    foreground: AppColors.statusNoSignal,
                    decoration: _noSignalNoticeDecoration,
                    textStyle: _noticeNoSignalStyle,
                  ),
                ],
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    Expanded(
                      child: _VitalMetricTile(
                        icon: Icons.favorite_outline_rounded,
                        label: 'HR',
                        value: patient.heartRateBpm != null
                            ? '${patient.heartRateBpm} bpm'
                            : '-- bpm',
                        iconColor: isCritical
                            ? AppColors.statusCritical
                            : (isNoSignal
                                ? AppColors.statusNoSignal
                                : AppColors.navyPrimary),
                        valueStyle: vitalValueStyle,
                        decoration: tileDecoration,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: _VitalMetricTile(
                        icon: Icons.water_drop_outlined,
                        label: 'SpO₂',
                        value: patient.spo2Percent != null
                            ? '${patient.spo2Percent}%'
                            : '--',
                        iconColor: isCritical
                            ? AppColors.statusCritical
                            : (isNoSignal
                                ? AppColors.statusNoSignal
                                : AppColors.navyMid),
                        valueStyle: vitalValueStyle,
                        decoration: tileDecoration,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    SentinelStatusIndicator(
                      level: severityLevel,
                      label: severityLabel,
                      compact: true,
                    ),
                    Text(
                      patient.signalAgeLabel,
                      style: isStale ? _ageStaleStyle : _ageDefaultStyle,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VitalMetricTile extends StatelessWidget {
  const _VitalMetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.iconColor,
    required this.valueStyle,
    required this.decoration,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color iconColor;
  final TextStyle valueStyle;
  final BoxDecoration decoration;

  static const EdgeInsets _tilePadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.sm,
    vertical: AppSpacing.xs + 2,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: _tilePadding,
      decoration: decoration,
      child: Row(
        children: [
          Icon(icon, size: 17, color: iconColor),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppTypography.caption),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: valueStyle,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TelemetryNoticeBanner extends StatelessWidget {
  const _TelemetryNoticeBanner({
    required this.icon,
    required this.message,
    required this.foreground,
    required this.decoration,
    required this.textStyle,
  });

  final IconData icon;
  final String message;
  final Color foreground;
  final BoxDecoration decoration;
  final TextStyle textStyle;

  static const EdgeInsets _bannerPadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.xs + 2,
    vertical: AppSpacing.xxs + 2,
  );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: _bannerPadding,
      decoration: decoration,
      child: Row(
        children: [
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              message,
              style: textStyle,
            ),
          ),
        ],
      ),
    );
  }
}
