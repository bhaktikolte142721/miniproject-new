import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';

enum SentinelButtonVariant {
  mustard,
  navy,
  danger,
}

/// Reusable accessible action button enforcing >= 48dp touch height and crisp contrast.
class SentinelPrimaryButton extends StatelessWidget {
  const SentinelPrimaryButton({
    required this.label,
    required this.onPressed,
    super.key,
    this.variant = SentinelButtonVariant.mustard,
    this.isLoading = false,
    this.icon,
    this.trailingIcon,
    this.borderRadius,
    this.height,
    this.textStyle,
    this.fullWidth = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final SentinelButtonVariant variant;
  final bool isLoading;
  final IconData? icon;
  final IconData? trailingIcon;
  final double? borderRadius;
  final double? height;
  final TextStyle? textStyle;
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null && !isLoading;
    final double effectiveHeight = height ?? AppSpacing.buttonHeight;
    final double effectiveRadius = borderRadius ?? AppRadius.md;

    final Color backgroundColor;
    final Color foregroundColor;

    switch (variant) {
      case SentinelButtonVariant.mustard:
        backgroundColor = AppColors.mustard;
        foregroundColor = AppColors.navyDark;
      case SentinelButtonVariant.navy:
        backgroundColor = AppColors.navyPrimary;
        foregroundColor = AppColors.surfaceWhite;
      case SentinelButtonVariant.danger:
        backgroundColor = AppColors.statusCritical;
        foregroundColor = AppColors.surfaceWhite;
    }

    final Color effectiveTextColor =
        enabled ? foregroundColor : AppColors.textMuted;

    final Widget content = Row(
      mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (isLoading) ...[
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              valueColor: AlwaysStoppedAnimation<Color>(effectiveTextColor),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
        ] else if (icon != null) ...[
          Icon(icon, size: 18, color: effectiveTextColor),
          const SizedBox(width: AppSpacing.xs),
        ],
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: (textStyle ?? AppTypography.label.copyWith(fontSize: 15))
                .copyWith(color: effectiveTextColor),
          ),
        ),
        if (!isLoading && trailingIcon != null) ...[
          const SizedBox(width: AppSpacing.xs),
          Icon(trailingIcon, size: 20, color: effectiveTextColor),
        ],
      ],
    );

    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: fullWidth ? double.infinity : 0,
        minHeight: effectiveHeight,
      ),
      child: ElevatedButton(
        onPressed: enabled ? onPressed : null,
        style: ElevatedButton.styleFrom(
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          disabledBackgroundColor: AppColors.borderDefault,
          disabledForegroundColor: AppColors.textMuted,
          elevation: 0,
          minimumSize: Size(fullWidth ? double.infinity : 0, effectiveHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(effectiveRadius),
          ),
        ),
        child: content,
      ),
    );
  }
}
