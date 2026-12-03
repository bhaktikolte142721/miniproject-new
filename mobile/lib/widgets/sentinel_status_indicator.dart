import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';

enum ClinicalStatusLevel {
  normal,
  warning,
  critical,
  noSignal,
}

class _StatusStyle {
  const _StatusStyle({
    required this.ink,
    required this.icon,
    required this.defaultLabel,
    required this.compactDecoration,
    required this.regularDecoration,
    required this.textStyle,
  });

  final Color ink;
  final IconData icon;
  final String defaultLabel;
  final BoxDecoration compactDecoration;
  final BoxDecoration regularDecoration;
  final TextStyle textStyle;
}

/// Reusable non-color-only clinical status indicator (icon + dot + clear text label).
class SentinelStatusIndicator extends StatelessWidget {
  const SentinelStatusIndicator({
    required this.level,
    super.key,
    this.label,
    this.compact = false,
  });

  final ClinicalStatusLevel level;
  final String? label;
  final bool compact;

  static const EdgeInsets _compactPadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.xs,
    vertical: AppSpacing.xxs,
  );
  static const EdgeInsets _regularPadding = EdgeInsets.symmetric(
    horizontal: AppSpacing.sm,
    vertical: AppSpacing.xxs + 2,
  );
  static const BorderRadius _badgeRadius =
      BorderRadius.all(Radius.circular(AppRadius.sm));

  static final _StatusStyle _normalStyle = _buildStyle(
    ink: AppColors.statusNormal,
    surface: AppColors.statusNormalSurface,
    border: AppColors.statusNormalBorder,
    icon: Icons.check_circle_outline_rounded,
    defaultLabel: 'Normal',
  );
  static final _StatusStyle _warningStyle = _buildStyle(
    ink: AppColors.statusWarning,
    surface: AppColors.statusWarningSurface,
    border: AppColors.statusWarningBorder,
    icon: Icons.warning_amber_rounded,
    defaultLabel: 'Warning / Stale',
  );
  static final _StatusStyle _criticalStyle = _buildStyle(
    ink: AppColors.statusCritical,
    surface: AppColors.statusCriticalSurface,
    border: AppColors.statusCriticalBorder,
    icon: Icons.error_outline_rounded,
    defaultLabel: 'Critical',
  );
  static final _StatusStyle _noSignalStyle = _buildStyle(
    ink: AppColors.statusNoSignal,
    surface: AppColors.statusNoSignalSurface,
    border: AppColors.statusNoSignalBorder,
    icon: Icons.portable_wifi_off_rounded,
    defaultLabel: 'No Signal',
  );

  static _StatusStyle _buildStyle({
    required Color ink,
    required Color surface,
    required Color border,
    required IconData icon,
    required String defaultLabel,
  }) {
    final decoration = BoxDecoration(
      color: surface,
      borderRadius: _badgeRadius,
      border: Border.all(color: border, width: AppSpacing.borderThin),
    );
    return _StatusStyle(
      ink: ink,
      icon: icon,
      defaultLabel: defaultLabel,
      compactDecoration: decoration,
      regularDecoration: decoration,
      textStyle: AppTypography.badge.copyWith(color: ink),
    );
  }

  @override
  Widget build(BuildContext context) {
    final _StatusStyle style;
    switch (level) {
      case ClinicalStatusLevel.normal:
        style = _normalStyle;
      case ClinicalStatusLevel.warning:
        style = _warningStyle;
      case ClinicalStatusLevel.critical:
        style = _criticalStyle;
      case ClinicalStatusLevel.noSignal:
        style = _noSignalStyle;
    }

    return Container(
      padding: compact ? _compactPadding : _regularPadding,
      decoration: compact ? style.compactDecoration : style.regularDecoration,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: compact ? 14 : 16, color: style.ink),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label ?? style.defaultLabel,
              overflow: TextOverflow.ellipsis,
              style: style.textStyle,
            ),
          ),
        ],
      ),
    );
  }
}
