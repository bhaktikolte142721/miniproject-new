import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../models/alert_data.dart';
import 'sentinel_status_indicator.dart';

/// Reusable clinical alert card supporting ACTIVE, ACKNOWLEDGED, and RESOLVED
/// lifecycles and Critical / Warning / No Signal severity treatments.
class AlertCard extends StatelessWidget {
  const AlertCard({
    required this.item,
    required this.onViewPatient,
    required this.onViewHistory,
    super.key,
    this.onAcknowledge,
    this.onResolve,
  });

  final WardAlertItem item;
  final VoidCallback onViewPatient;
  final VoidCallback onViewHistory;
  final VoidCallback? onAcknowledge;
  final VoidCallback? onResolve;

  @override
  Widget build(BuildContext context) {
    if (item.lifecycle == WardAlertLifecycle.resolved) {
      return _ResolvedAlertCard(
        item: item,
        onViewPatient: onViewPatient,
        onViewHistory: onViewHistory,
      );
    }

    final bool isActive = item.lifecycle == WardAlertLifecycle.active;
    final bool isAcknowledged =
        item.lifecycle == WardAlertLifecycle.acknowledged;
    final bool isCritical = item.severity == WardAlertSeverity.critical;
    final bool isWarning = item.severity == WardAlertSeverity.warning;

    final Color cardBg;
    final Color cardBorder;
    final Color stripeColor;
    if (isAcknowledged) {
      cardBg = AppColors.surfaceWhite;
      cardBorder = AppColors.borderDefault;
      stripeColor = AppColors.navyMid;
    } else if (isCritical) {
      cardBg = AppColors.statusCriticalSurface;
      cardBorder = AppColors.statusCriticalBorder;
      stripeColor = AppColors.statusCritical;
    } else if (isWarning) {
      cardBg = AppColors.statusWarningSurface;
      cardBorder = AppColors.statusWarningBorder;
      stripeColor = AppColors.statusWarning;
    } else {
      cardBg = AppColors.surfaceMuted;
      cardBorder = AppColors.statusNoSignalBorder;
      stripeColor = AppColors.statusNoSignal;
    }

    final ClinicalStatusLevel severityLevel;
    switch (item.severity) {
      case WardAlertSeverity.critical:
        severityLevel = ClinicalStatusLevel.critical;
      case WardAlertSeverity.warning:
        severityLevel = ClinicalStatusLevel.warning;
      case WardAlertSeverity.noSignal:
        severityLevel = ClinicalStatusLevel.noSignal;
    }

    final Color vitalAccent;
    switch (item.severity) {
      case WardAlertSeverity.critical:
        vitalAccent = AppColors.statusCritical;
      case WardAlertSeverity.warning:
        vitalAccent = AppColors.statusWarning;
      case WardAlertSeverity.noSignal:
        vitalAccent = AppColors.statusNoSignal;
    }

    return Semantics(
      label:
          '${item.severity.label} ${item.lifecycle.label} alert: ${item.alertTitle} for ${item.patientName}, ${item.bedNumber}, ${item.vitalType} ${item.formattedVital}, ${item.timestampLabel}',
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: cardBorder,
            width: isActive && isCritical ? 1.3 : AppSpacing.borderThin,
          ),
        ),
        child: Stack(
          children: [
            Positioned(
              left: AppSpacing.xs + 2,
              top: AppSpacing.sm + 2,
              bottom: AppSpacing.sm + 2,
              width: 4.5,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: stripeColor,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg + 4,
                AppSpacing.sm + 2,
                AppSpacing.md,
                AppSpacing.sm + 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xxs,
                    children: [
                      _SeverityPillBadge(
                        severity: item.severity,
                        prominent: isActive,
                      ),
                      Text(
                        item.alertTitle,
                        style: AppTypography.cardTitle.copyWith(
                          color: AppColors.textCharcoal,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final patientColumn = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.person_outline_rounded,
                                size: 16,
                                color: AppColors.navyPrimary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${item.patientName} • ${item.patientId}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.bodyStrong.copyWith(
                                    fontSize: 14.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(
                                Icons.bed_outlined,
                                size: 16,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  item.bedNumber,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.body.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      );

                      final vitalBlock = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                item.vitalType == 'Heart Rate'
                                    ? Icons.monitor_heart_outlined
                                    : (item.vitalType == 'Telemetry'
                                        ? Icons.portable_wifi_off_rounded
                                        : Icons.air_outlined),
                                size: 18,
                                color: vitalAccent,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  item.vitalType,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.caption.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.formattedVital,
                            style: AppTypography.screenTitle.copyWith(
                              fontSize: 20,
                              color: vitalAccent,
                            ),
                          ),
                          Text(
                            item.thresholdReason,
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      );

                      if (constraints.maxWidth < 280) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            patientColumn,
                            const SizedBox(height: AppSpacing.xs),
                            vitalBlock,
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(flex: 5, child: patientColumn),
                          Container(
                            width: 1,
                            height: 48,
                            margin: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs + 2,
                            ),
                            color: AppColors.borderDefault,
                          ),
                          Expanded(flex: 5, child: vitalBlock),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xxs,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.access_time_rounded,
                            size: 14,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              item.timestampLabel,
                              style: AppTypography.caption.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SentinelStatusIndicator(
                        level: isAcknowledged
                            ? ClinicalStatusLevel.normal
                            : severityLevel,
                        label: isAcknowledged
                            ? (item.handledBy != null
                                ? 'Acknowledged (${item.handledBy})'
                                : 'Acknowledged')
                            : 'Status: Active',
                        compact: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      if (isActive && onAcknowledge != null)
                        ElevatedButton(
                          key: ValueKey<String>('alert_ack_${item.id}'),
                          onPressed: onAcknowledge,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.mustard,
                            foregroundColor: AppColors.navyDark,
                            elevation: 0,
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: const Text('Acknowledge'),
                        ),
                      if (isAcknowledged && onResolve != null)
                        ElevatedButton(
                          key: ValueKey<String>('alert_resolve_${item.id}'),
                          onPressed: onResolve,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.navyPrimary,
                            foregroundColor: AppColors.surfaceWhite,
                            elevation: 0,
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: const Text('Resolve'),
                        ),
                      OutlinedButton(
                        key: ValueKey<String>('alert_view_patient_${item.id}'),
                        onPressed: onViewPatient,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.navyPrimary,
                          backgroundColor: AppColors.surfaceWhite,
                          side: const BorderSide(
                            color: AppColors.navyPrimary,
                          ),
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm + 2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.pill),
                          ),
                        ),
                        child: const Text('View Patient'),
                      ),
                      OutlinedButton(
                        key: ValueKey<String>('alert_view_history_${item.id}'),
                        onPressed: onViewHistory,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                          backgroundColor: AppColors.surfaceWhite,
                          side: const BorderSide(
                            color: AppColors.borderDefault,
                          ),
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm + 2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.pill),
                          ),
                        ),
                        child: const Text('View History'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolvedAlertCard extends StatelessWidget {
  const _ResolvedAlertCard({
    required this.item,
    required this.onViewPatient,
    required this.onViewHistory,
  });

  final WardAlertItem item;
  final VoidCallback onViewPatient;
  final VoidCallback onViewHistory;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: AppColors.borderSubtle,
          width: AppSpacing.borderThin,
        ),
      ),
      child: IntrinsicHeight(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xs + 2,
            AppSpacing.sm + 2,
            AppSpacing.md,
            AppSpacing.sm + 2,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 4.5,
                decoration: BoxDecoration(
                  color: AppColors.statusNormal,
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
                      runSpacing: AppSpacing.xxs,
                      children: [
                        const SentinelStatusIndicator(
                          level: ClinicalStatusLevel.normal,
                          label: 'Resolved',
                          compact: true,
                        ),
                        Text(
                          '${item.alertTitle} • ${item.formattedVital}',
                          style: AppTypography.bodyStrong.copyWith(
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs + 2),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xxs,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.person_outline_rounded,
                              size: 16,
                              color: AppColors.navyPrimary,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                '${item.patientName} • ${item.bedNumber}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.bodyStrong,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          item.resolvedAgoLabel ?? item.timestampLabel,
                          style: AppTypography.caption,
                        ),
                      ],
                    ),
                    if (item.handledBy != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Resolved by: ${item.handledBy}',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        OutlinedButton(
                          key: ValueKey<String>(
                            'resolved_view_patient_${item.id}',
                          ),
                          onPressed: onViewPatient,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.navyPrimary,
                            side: const BorderSide(
                              color: AppColors.borderDefault,
                            ),
                            minimumSize: const Size(0, 42),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: const Text('View Patient'),
                        ),
                        OutlinedButton(
                          key: ValueKey<String>(
                            'resolved_view_history_${item.id}',
                          ),
                          onPressed: onViewHistory,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textSecondary,
                            side: const BorderSide(
                              color: AppColors.borderDefault,
                            ),
                            minimumSize: const Size(0, 42),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: const Text('View History'),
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
    );
  }
}

class _SeverityPillBadge extends StatelessWidget {
  const _SeverityPillBadge({
    required this.severity,
    required this.prominent,
  });

  final WardAlertSeverity severity;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final IconData icon;
    final String text;

    switch (severity) {
      case WardAlertSeverity.critical:
        bg = prominent
            ? AppColors.statusCritical
            : AppColors.statusCriticalSurface;
        fg = prominent ? AppColors.surfaceWhite : AppColors.statusCritical;
        icon = Icons.warning_amber_rounded;
        text = 'CRITICAL';
      case WardAlertSeverity.warning:
        bg = prominent
            ? AppColors.mustard
            : AppColors.statusWarningSurface;
        fg = prominent ? AppColors.navyDark : AppColors.statusWarning;
        icon = Icons.warning_amber_rounded;
        text = 'WARNING';
      case WardAlertSeverity.noSignal:
        bg = AppColors.statusNoSignalSurface;
        fg = AppColors.statusNoSignal;
        icon = Icons.portable_wifi_off_rounded;
        text = 'NO SIGNAL';
    }

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 1,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: fg),
          const SizedBox(width: 5),
          Text(
            text,
            style: AppTypography.badge.copyWith(
              color: fg,
              fontWeight: FontWeight.w800,
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}
