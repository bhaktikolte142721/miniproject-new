import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../core/routing/app_routes.dart';
import '../services/api/auth_api_service.dart';
import '../services/api/token_storage.dart';

/// Prompts the user to confirm logout, calls [AuthApiService.logout], clears
/// local auth state even on server/network errors, and returns to `/login`.
Future<bool> confirmAndPerformLogout({
  required BuildContext context,
  AuthApiService? authApiService,
  TokenStorage? fallbackTokenStorage,
  VoidCallback? onLoggedOut,
}) async {
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: AppColors.surfaceWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        title: Text(
          'Log out?',
          style: AppTypography.sectionTitle.copyWith(
            color: AppColors.navyPrimary,
          ),
        ),
        content: Text(
          'Are you sure you want to log out of SENTINEL-Ward?',
          style: AppTypography.body.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            key: const Key('logout_cancel_button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.navyPrimary,
              minimumSize: const Size(72, 44),
            ),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const Key('logout_confirm_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.mustard,
              foregroundColor: AppColors.navyDark,
              minimumSize: const Size(96, 44),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
            child: const Text('Log Out'),
          ),
        ],
      );
    },
  );

  if (confirmed != true) {
    return false;
  }

  try {
    if (authApiService != null) {
      await authApiService.logout();
    } else if (fallbackTokenStorage != null) {
      await fallbackTokenStorage.clearToken();
    }
  } catch (_) {
    // Intentionally swallow network, timeout, and server errors after logout
    // confirmation: AuthApiService.logout clears local token storage in its
    // finally block, and the nurse must always be signed out locally.
  } finally {
    onLoggedOut?.call();
  }

  if (!context.mounted) return true;
  await Navigator.of(context).pushNamedAndRemoveUntil(
    AppRoutes.login,
    (route) => false,
  );
  return true;
}

/// Compact AppBar logout trigger supporting either a logout icon or Nurse
/// Activity's circular profile avatar.
class SentinelLogoutButton extends StatefulWidget {
  const SentinelLogoutButton({
    super.key,
    this.authApiService,
    this.fallbackTokenStorage,
    this.onLoggedOut,
    this.useProfileAvatar = false,
  });

  final AuthApiService? authApiService;
  final TokenStorage? fallbackTokenStorage;
  final VoidCallback? onLoggedOut;
  final bool useProfileAvatar;

  @override
  State<SentinelLogoutButton> createState() => _SentinelLogoutButtonState();
}

class _SentinelLogoutButtonState extends State<SentinelLogoutButton> {
  bool _isLoggingOut = false;

  Future<void> _handleTap() async {
    if (_isLoggingOut) return;
    setState(() => _isLoggingOut = true);
    try {
      await confirmAndPerformLogout(
        context: context,
        authApiService: widget.authApiService,
        fallbackTokenStorage: widget.fallbackTokenStorage,
        onLoggedOut: widget.onLoggedOut,
      );
    } finally {
      if (mounted) {
        setState(() => _isLoggingOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: Key(
        widget.useProfileAvatar
            ? 'nurse_activity_profile_logout_button'
            : 'app_bar_logout_button',
      ),
      tooltip: 'Log out',
      constraints: const BoxConstraints(
        minWidth: AppSpacing.minTouchTarget,
        minHeight: AppSpacing.minTouchTarget,
      ),
      onPressed: _isLoggingOut ? null : _handleTap,
      icon: widget.useProfileAvatar
          ? const CircleAvatar(
              radius: 15,
              backgroundColor: AppColors.creamBackground,
              child: Icon(
                Icons.person_outline_rounded,
                size: 18,
                color: AppColors.navyPrimary,
              ),
            )
          : const Icon(
              Icons.logout_rounded,
              color: AppColors.textOnNavy,
            ),
    );
  }
}
