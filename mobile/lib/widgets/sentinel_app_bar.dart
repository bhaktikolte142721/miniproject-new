import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';

/// Reusable clinical AppBar for SENTINEL-Ward mobile screens.
/// Displays clear title + optional ward/device subtitle without visual clutter.
class SentinelAppBar extends StatelessWidget implements PreferredSizeWidget {
  const SentinelAppBar({
    required this.title,
    super.key,
    this.subtitle,
    this.leading,
    this.actions,
    this.showBrandAccent = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget>? actions;
  final bool showBrandAccent;

  @override
  Size get preferredSize => Size.fromHeight(subtitle != null ? 64.0 : kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      backgroundColor: AppColors.navyPrimary,
      foregroundColor: AppColors.textOnNavy,
      elevation: 0,
      scrolledUnderElevation: 0,
      leading: leading,
      titleSpacing: leading == null ? AppSpacing.md : AppSpacing.xxs,
      title: Row(
        children: [
          if (showBrandAccent) ...[
            Container(
              width: 4,
              height: subtitle != null ? 28 : 20,
              decoration: BoxDecoration(
                color: AppColors.mustard,
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.screenTitle.copyWith(
                    color: AppColors.textOnNavy,
                    fontSize: 18,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.caption.copyWith(
                      color: AppColors.textOnNavy.withValues(alpha: 0.78),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      actions: actions,
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(
          height: 1,
          thickness: 1,
          color: AppColors.navyMid,
        ),
      ),
    );
  }
}
