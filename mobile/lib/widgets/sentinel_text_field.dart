import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';

/// Reusable clinical form field with external label, accessible touch height, and clean border states.
class SentinelTextField extends StatelessWidget {
  const SentinelTextField({
    required this.label,
    super.key,
    this.controller,
    this.focusNode,
    this.hintText,
    this.errorText,
    this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.enabled = true,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.autofillHints,
    this.keyboardType,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.labelIcon,
    this.labelIconColor,
    this.labelStyle,
    this.fillColor,
    this.prefixIconColor,
    this.borderRadius,
    this.enabledBorderColor,
    this.focusedBorderColor,
    this.errorColor,
  });

  final String label;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? hintText;
  final String? errorText;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final bool enabled;
  final bool autocorrect;
  final bool enableSuggestions;
  final Iterable<String>? autofillHints;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final IconData? labelIcon;
  final Color? labelIconColor;
  final TextStyle? labelStyle;
  final Color? fillColor;
  final Color? prefixIconColor;
  final double? borderRadius;
  final Color? enabledBorderColor;
  final Color? focusedBorderColor;
  final Color? errorColor;

  OutlineInputBorder? _buildBorder(Color? color, double width) {
    if (color == null) return null;
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(borderRadius ?? AppRadius.md),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveLabelStyle = labelStyle ?? AppTypography.label;
    final effectiveRadius = borderRadius ?? AppRadius.md;
    final defaultBorder = borderRadius != null || enabledBorderColor != null
        ? OutlineInputBorder(
            borderRadius: BorderRadius.circular(effectiveRadius),
            borderSide: BorderSide(
              color: enabledBorderColor ?? AppColors.borderDefault,
              width: AppSpacing.borderThin,
            ),
          )
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (labelIcon != null) ...[
              Icon(
                labelIcon,
                size: 18,
                color: labelIconColor ?? effectiveLabelStyle.color,
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            Flexible(
              child: Text(label, style: effectiveLabelStyle),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        TextField(
          controller: controller,
          focusNode: focusNode,
          obscureText: obscureText,
          enabled: enabled,
          autocorrect: autocorrect,
          enableSuggestions: enableSuggestions,
          autofillHints: autofillHints,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: AppTypography.body.copyWith(color: AppColors.textCharcoal),
          decoration: InputDecoration(
            hintText: hintText,
            errorText: errorText,
            filled: fillColor != null ? true : null,
            fillColor: fillColor,
            errorStyle: errorColor != null
                ? AppTypography.caption.copyWith(
                    color: errorColor,
                    fontWeight: FontWeight.w600,
                  )
                : null,
            border: defaultBorder,
            enabledBorder: defaultBorder,
            disabledBorder: defaultBorder,
            focusedBorder: _buildBorder(
              focusedBorderColor,
              AppSpacing.borderFocus,
            ),
            errorBorder: _buildBorder(errorColor, AppSpacing.borderThin),
            focusedErrorBorder: _buildBorder(errorColor, AppSpacing.borderFocus),
            prefixIcon: prefixIcon != null
                ? Icon(
                    prefixIcon,
                    size: 20,
                    color: prefixIconColor ?? AppColors.textMuted,
                  )
                : null,
            suffixIcon: suffixIcon,
            constraints: const BoxConstraints(minHeight: AppSpacing.inputHeight),
          ),
        ),
      ],
    );
  }
}
