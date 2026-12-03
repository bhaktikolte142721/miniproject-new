import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../models/nurse_activity_data.dart';

/// Single chronological activity entry rendered along a vertical Navy/Mustard timeline rail.
class NurseActivityTimelineItem extends StatelessWidget {
  const NurseActivityTimelineItem({
    required this.item,
    required this.isFirst,
    required this.isLast,
    super.key,
  });

  final NurseActivityItem item;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final ({
      Color pillBg,
      Color pillFg,
      Color pillBorder,
      Color nodeColor,
      IconData icon,
    }) style = _resolveStyle(item);

    final String semanticText =
        '${item.timestampLabel}, ${item.userName}, ${item.actionTitle}'
        '${item.hasPatientContext ? ', ${item.patientName}, ${item.bedNumber}' : ''}.';

    return Semantics(
      label: semanticText,
      child: Stack(
        children: [
          if (!(isFirst && isLast))
            Positioned(
              left: 11,
              top: isFirst ? 22 : 0,
              bottom: isLast ? null : 0,
              height: isLast ? 22 : null,
              width: 2,
              child: const ColoredBox(color: AppColors.navyPrimary),
            ),
          Positioned(
            left: 5,
            top: 15,
            width: 14,
            height: 14,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.surfaceWhite,
                shape: BoxShape.circle,
                border: Border.all(color: style.nodeColor, width: 2.8),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
              left: 26,
              bottom: isLast ? 0 : AppSpacing.sm,
            ),
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm + 2),
              decoration: BoxDecoration(
                color: AppColors.surfaceWhite,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: Border.all(
                  color: AppColors.borderSubtle,
                  width: AppSpacing.borderThin,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xxs,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs + 2,
                          vertical: AppSpacing.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.creamBackground,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                        ),
                        child: Text(
                          item.timestampLabel,
                          style: AppTypography.badge.copyWith(
                            color: AppColors.textCharcoal,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.person_outline_rounded,
                            size: 16,
                            color: AppColors.navyPrimary,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              item.userName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: style.pillBg,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(
                        color: style.pillBorder,
                        width: AppSpacing.borderThin,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(style.icon, size: 17, color: style.pillFg),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.actionTitle,
                            style: AppTypography.bodyStrong.copyWith(
                              color: AppColors.textCharcoal,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (item.hasPatientContext || item.description != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Row(
                      children: [
                        Icon(
                          item.hasPatientContext
                              ? Icons.bed_outlined
                              : Icons.info_outline_rounded,
                          size: 15,
                          color: AppColors.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.hasPatientContext
                                ? '${item.patientName} • ${item.bedNumber}'
                                    '${item.patientId != null ? ' • ${item.patientId}' : ''}'
                                : item.description!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  ({
    Color pillBg,
    Color pillFg,
    Color pillBorder,
    Color nodeColor,
    IconData icon,
  }) _resolveStyle(NurseActivityItem item) {
    final IconData icon;
    switch (item.activityType) {
      case NurseActivityType.alertTriggered:
        icon = Icons.warning_amber_rounded;
      case NurseActivityType.alertAcknowledged:
        icon = Icons.notifications_active_outlined;
      case NurseActivityType.alertResolved:
        icon = Icons.check_circle_outline_rounded;
      case NurseActivityType.patientViewed:
        icon = Icons.visibility_outlined;
      case NurseActivityType.patientHistoryViewed:
        icon = Icons.description_outlined;
      case NurseActivityType.notesUpdated:
        icon = Icons.edit_note_rounded;
      case NurseActivityType.vitalsReviewed:
        icon = Icons.monitor_heart_outlined;
      case NurseActivityType.alertsViewed:
        icon = Icons.notifications_outlined;
      case NurseActivityType.nurseLoggedIn:
        icon = Icons.login_rounded;
    }

    switch (item.status) {
      case NurseActivityStatus.criticalAction:
        return (
          pillBg: AppColors.statusCriticalSurface,
          pillFg: AppColors.statusCritical,
          pillBorder: AppColors.statusCriticalBorder,
          nodeColor: AppColors.statusCritical,
          icon: icon,
        );
      case NurseActivityStatus.resolvedSuccess:
        return (
          pillBg: AppColors.statusNormalSurface,
          pillFg: AppColors.statusNormal,
          pillBorder: AppColors.statusNormalBorder,
          nodeColor: AppColors.statusNormal,
          icon: icon,
        );
      case NurseActivityStatus.informational:
        return (
          pillBg: AppColors.statusNoSignalSurface,
          pillFg: AppColors.navyMid,
          pillBorder: AppColors.statusNoSignalBorder,
          nodeColor: AppColors.mustard,
          icon: icon,
        );
    }
  }
}
