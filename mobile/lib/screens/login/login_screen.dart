import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/config/api_config.dart';
import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/constants/app_typography.dart';
import '../../core/routing/app_routes.dart';
import '../../models/api/api_models.dart';
import '../../services/api/api_client.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/auth_api_service.dart';
import '../../services/api/token_storage.dart';
import '../../widgets/sentinel_primary_button.dart';
import '../../widgets/sentinel_text_field.dart';

/// Nurse-facing mobile Login screen for SENTINEL-Ward.
///
/// Built to match the approved mobile visual reference on a Navy Blue canvas
/// with Mustard Yellow and Warm Cream accents, wired to [AuthApiService.login].
class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    this.authApiService,
    this.onAuthenticated,
  });

  final AuthApiService? authApiService;
  final ValueChanged<LoginResponse>? onAuthenticated;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final FocusNode _usernameFocusNode = FocusNode();
  final FocusNode _passwordFocusNode = FocusNode();

  late final AuthApiService _authApiService;
  ApiClient? _ownedClient;

  bool _obscurePassword = true;
  bool _rememberMe = false;
  bool _isLoading = false;
  String? _usernameError;
  String? _passwordError;
  String? _authError;

  bool get _hasValidationErrors =>
      _usernameError != null || _passwordError != null;

  bool get _isSubmitDisabled => _isLoading || _hasValidationErrors;

  @override
  void initState() {
    super.initState();
    if (widget.authApiService != null) {
      _authApiService = widget.authApiService!;
    } else {
      final tokenStorage = SecureTokenStorage();
      final client = ApiClient(
        config: ApiConfig.fromEnvironment(),
        tokenStorage: tokenStorage,
      );
      _ownedClient = client;
      _authApiService = AuthApiService(
        client: client,
        tokenStorage: tokenStorage,
      );
    }
  }

  @override
  void dispose() {
    _ownedClient?.close();
    _usernameController.dispose();
    _passwordController.dispose();
    _usernameFocusNode.dispose();
    _passwordFocusNode.dispose();
    super.dispose();
  }

  void _onUsernameChanged(String _) {
    if (_usernameError != null || _authError != null) {
      setState(() {
        _usernameError = null;
        _authError = null;
      });
    }
  }

  void _onPasswordChanged(String _) {
    if (_passwordError != null || _authError != null) {
      setState(() {
        _passwordError = null;
        _authError = null;
      });
    }
  }

  void _togglePasswordVisibility() {
    if (_isLoading) return;
    setState(() => _obscurePassword = !_obscurePassword);
  }

  void _toggleRememberMe() {
    if (_isLoading) return;
    setState(() => _rememberMe = !_rememberMe);
  }

  void _showForgotPasswordNotice() {
    if (_isLoading) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Contact your ward charge nurse or hospital IT support to reset your credentials.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  String _mapAuthErrorMessage(ApiException error) {
    switch (error.kind) {
      case ApiErrorKind.unauthorized:
        return 'Invalid username or password.';
      case ApiErrorKind.forbidden:
        return 'Account is inactive or does not have access permissions.';
      case ApiErrorKind.badRequest:
      case ApiErrorKind.validation:
        return 'Please enter a valid username and password.';
      case ApiErrorKind.conflict:
        return 'Unable to sign in due to an account state conflict.';
      case ApiErrorKind.network:
        return 'Unable to connect to the monitoring server. Check your network connection.';
      case ApiErrorKind.timeout:
        return 'Connection timed out while contacting the monitoring server.';
      case ApiErrorKind.serverError:
        return 'Monitoring server error occurred. Please try again shortly.';
      case ApiErrorKind.notFound:
      case ApiErrorKind.malformedResponse:
      case ApiErrorKind.unexpected:
        return 'Unable to verify credentials with the monitoring server. Please try again.';
    }
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;

    FocusScope.of(context).unfocus();

    final username = _usernameController.text.trim();
    final password = _passwordController.text;

    final nextUsernameError =
        username.isEmpty ? 'Username is required.' : null;
    final nextPasswordError =
        password.isEmpty ? 'Password is required.' : null;

    if (nextUsernameError != null || nextPasswordError != null) {
      setState(() {
        _usernameError = nextUsernameError;
        _passwordError = nextPasswordError;
        _authError = null;
      });
      return;
    }

    setState(() {
      _usernameError = null;
      _passwordError = null;
      _authError = null;
      _isLoading = true;
    });

    try {
      final response = await _authApiService.login(
        username: username,
        password: password,
      );

      if (!mounted) return;
      widget.onAuthenticated?.call(response);
      setState(() => _isLoading = false);
      await Navigator.of(context).pushReplacementNamed(AppRoutes.liveWard);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _authError = _mapAuthErrorMessage(err);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _authError = 'Unable to sign in right now. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.navyPrimary,
        body: Stack(
          children: [
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _LoginBackdropPainter()),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final bool isCompactWidth = constraints.maxWidth < 360;
                  final double horizontalPadding =
                      isCompactWidth ? AppSpacing.lg : AppSpacing.xl + 4;
                  final double topPadding =
                      constraints.maxHeight < 680 ? AppSpacing.md : AppSpacing.xl;
                  final double bottomClearance =
                      constraints.maxHeight < 680 ? 64.0 : 88.0;
                  final double minContentHeight = math.max(
                    0,
                    constraints.maxHeight - topPadding - bottomClearance,
                  );

                  return SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      topPadding,
                      horizontalPadding,
                      bottomClearance,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minContentHeight),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const _LoginBrandHeader(),
                              const SizedBox(height: AppSpacing.sm),
                              const SizedBox(
                                height: 34,
                                width: double.infinity,
                                child: CustomPaint(
                                  painter: _EcgDividerPainter(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.md),
                              const _WelcomeHeader(),
                              const SizedBox(height: AppSpacing.xl),
                              SentinelTextField(
                                key: const Key('login_username_field'),
                                label: 'Nurse ID / Email',
                                labelIcon: Icons.person_outline_rounded,
                                labelIconColor: AppColors.mustard,
                                labelStyle: AppTypography.label.copyWith(
                                  color: AppColors.surfaceWhite,
                                  fontSize: 13.5,
                                ),
                                controller: _usernameController,
                                focusNode: _usernameFocusNode,
                                hintText: 'Enter your Nurse ID / Email',
                                prefixIcon: Icons.mail_outline_rounded,
                                prefixIconColor: AppColors.navyPrimary,
                                fillColor: AppColors.creamBackground,
                                borderRadius: AppRadius.lg,
                                enabledBorderColor: Colors.transparent,
                                focusedBorderColor: AppColors.mustard,
                                errorColor: AppColors.statusCriticalBorder,
                                errorText: _usernameError,
                                enabled: !_isLoading,
                                autocorrect: false,
                                enableSuggestions: false,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.username],
                                textInputAction: TextInputAction.next,
                                onChanged: _onUsernameChanged,
                                onSubmitted: (_) =>
                                    _passwordFocusNode.requestFocus(),
                              ),
                              const SizedBox(height: AppSpacing.md + 2),
                              SentinelTextField(
                                key: const Key('login_password_field'),
                                label: 'Password',
                                labelIcon: Icons.lock_outline_rounded,
                                labelIconColor: AppColors.mustard,
                                labelStyle: AppTypography.label.copyWith(
                                  color: AppColors.surfaceWhite,
                                  fontSize: 13.5,
                                ),
                                controller: _passwordController,
                                focusNode: _passwordFocusNode,
                                hintText: 'Enter your password',
                                prefixIcon: Icons.lock_outline_rounded,
                                prefixIconColor: AppColors.navyPrimary,
                                fillColor: AppColors.creamBackground,
                                borderRadius: AppRadius.lg,
                                enabledBorderColor: Colors.transparent,
                                focusedBorderColor: AppColors.mustard,
                                errorColor: AppColors.statusCriticalBorder,
                                errorText: _passwordError,
                                obscureText: _obscurePassword,
                                enabled: !_isLoading,
                                autocorrect: false,
                                enableSuggestions: false,
                                autofillHints: const [AutofillHints.password],
                                textInputAction: TextInputAction.done,
                                onChanged: _onPasswordChanged,
                                onSubmitted: (_) {
                                  if (!_isSubmitDisabled) _handleLogin();
                                },
                                suffixIcon: Semantics(
                                  button: true,
                                  label: _obscurePassword
                                      ? 'Show password'
                                      : 'Hide password',
                                  child: IconButton(
                                    key: const Key(
                                      'login_password_visibility_toggle',
                                    ),
                                    onPressed: _isLoading
                                        ? null
                                        : _togglePasswordVisibility,
                                    tooltip: _obscurePassword
                                        ? 'Show password'
                                        : 'Hide password',
                                    constraints: const BoxConstraints(
                                      minWidth: AppSpacing.minTouchTarget,
                                      minHeight: AppSpacing.minTouchTarget,
                                    ),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 20,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              _RememberAndHelpRow(
                                rememberMe: _rememberMe,
                                enabled: !_isLoading,
                                onToggleRememberMe: _toggleRememberMe,
                                onForgotPassword: _showForgotPasswordNotice,
                              ),
                              if (_authError != null) ...[
                                const SizedBox(height: AppSpacing.xs),
                                _AuthErrorBanner(
                                  key: const Key('login_auth_error_banner'),
                                  message: _authError!,
                                ),
                              ],
                              const SizedBox(height: AppSpacing.md),
                              SentinelPrimaryButton(
                                key: const Key('login_submit_button'),
                                label: _isLoading ? 'Signing in...' : 'Login',
                                isLoading: _isLoading,
                                trailingIcon: Icons.arrow_forward_rounded,
                                borderRadius: AppRadius.pill,
                                height: 52.0,
                                textStyle: AppTypography.sectionTitle.copyWith(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                                onPressed:
                                    _isSubmitDisabled ? null : _handleLogin,
                              ),
                              const SizedBox(height: AppSpacing.xl),
                              const _ClinicalAccessNotice(),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoginBrandHeader extends StatelessWidget {
  const _LoginBrandHeader();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(
          width: 44,
          height: 38,
          child: CustomPaint(painter: _HeartPulseMarkPainter()),
        ),
        const SizedBox(width: AppSpacing.sm),
        Container(
          width: 1,
          height: 40,
          color: AppColors.creamBackground.withValues(alpha: 0.35),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'SENTINEL',
                        style: AppTypography.displayTitle.copyWith(
                          color: AppColors.surfaceWhite,
                          fontSize: 25,
                          letterSpacing: 0.2,
                        ),
                      ),
                      TextSpan(
                        text: '-Ward',
                        style: AppTypography.displayTitle.copyWith(
                          color: AppColors.mustard,
                          fontSize: 25,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Wireless Patient Vitals Monitoring',
                style: AppTypography.caption.copyWith(
                  color: AppColors.creamBackground.withValues(alpha: 0.85),
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Welcome back',
          style: AppTypography.displayTitle.copyWith(
            color: AppColors.surfaceWhite,
            fontSize: 27,
            height: 1.15,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Secure access to your ward monitoring system.',
          style: AppTypography.body.copyWith(
            color: AppColors.creamBackground.withValues(alpha: 0.86),
            fontSize: 14,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Container(
          width: 34,
          height: 3.5,
          decoration: BoxDecoration(
            color: AppColors.mustard,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
        ),
      ],
    );
  }
}

class _RememberAndHelpRow extends StatelessWidget {
  const _RememberAndHelpRow({
    required this.rememberMe,
    required this.enabled,
    required this.onToggleRememberMe,
    required this.onForgotPassword,
  });

  final bool rememberMe;
  final bool enabled;
  final VoidCallback onToggleRememberMe;
  final VoidCallback onForgotPassword;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xxs,
      children: [
        Semantics(
          checked: rememberMe,
          button: true,
          label: 'Remember me',
          child: InkWell(
            key: const Key('login_remember_me_toggle'),
            onTap: enabled ? onToggleRememberMe : null,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.minTouchTarget,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        color: rememberMe
                            ? AppColors.mustard
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: rememberMe
                              ? AppColors.mustard
                              : AppColors.creamBackground.withValues(
                                  alpha: 0.85,
                                ),
                          width: 1.5,
                        ),
                      ),
                      child: rememberMe
                          ? const Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: AppColors.navyDark,
                            )
                          : null,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      'Remember me',
                      style: AppTypography.body.copyWith(
                        color: AppColors.creamBackground.withValues(alpha: 0.92),
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        TextButton(
          key: const Key('login_forgot_password_button'),
          onPressed: enabled ? onForgotPassword : null,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.mustard,
            minimumSize: const Size(0, AppSpacing.minTouchTarget),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          ),
          child: Text(
            'Forgot password?',
            style: AppTypography.label.copyWith(
              color: enabled
                  ? AppColors.mustard
                  : AppColors.creamBackground.withValues(alpha: 0.45),
              fontSize: 13.5,
            ),
          ),
        ),
      ],
    );
  }
}

class _ClinicalAccessNotice extends StatelessWidget {
  const _ClinicalAccessNotice();

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Icon(
          Icons.verified_user_outlined,
          size: 24,
          color: AppColors.mustard,
        ),
        const SizedBox(width: AppSpacing.sm),
        Container(
          width: 1,
          height: 36,
          color: AppColors.creamBackground.withValues(alpha: 0.30),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'This application is for authorized healthcare staff only. All access is logged and monitored for patient safety.',
            style: AppTypography.caption.copyWith(
              color: AppColors.creamBackground.withValues(alpha: 0.88),
              fontSize: 12.2,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }
}

class _AuthErrorBanner extends StatelessWidget {
  const _AuthErrorBanner({
    required this.message,
    super.key,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: AppColors.statusCriticalSurface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: AppColors.statusCriticalBorder,
            width: AppSpacing.borderThin,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: AppColors.statusCritical,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                message,
                style: AppTypography.caption.copyWith(
                  color: AppColors.statusCritical,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Draws the organic corner waves framing the Navy Blue login canvas proportionally.
class _LoginBackdropPainter extends CustomPainter {
  const _LoginBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final mustardPaint = Paint()
      ..color = AppColors.mustard
      ..style = PaintingStyle.fill;

    // Top-left Mustard Yellow corner arc.
    final topLeftPath = Path()
      ..moveTo(0, 0)
      ..lineTo(w * 0.34, 0)
      ..cubicTo(
        w * 0.25,
        h * 0.045,
        w * 0.11,
        h * 0.045,
        0,
        h * 0.095,
      )
      ..close();
    canvas.drawPath(topLeftPath, mustardPaint);

    // Bottom-left Mustard Yellow wave tucked behind the cream sweep.
    final bottomMustardPath = Path()
      ..moveTo(0, h * 0.895)
      ..cubicTo(
        w * 0.18,
        h * 0.895,
        w * 0.36,
        h * 0.94,
        w * 0.56,
        h,
      )
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(bottomMustardPath, mustardPaint);

    // Foreground Warm Cream wave sweeping smoothly toward bottom-right.
    final creamPaint = Paint()
      ..color = AppColors.creamBackground
      ..style = PaintingStyle.fill;

    final bottomCreamPath = Path()
      ..moveTo(w * 0.14, h)
      ..cubicTo(
        w * 0.36,
        h * 0.91,
        w * 0.72,
        h * 0.92,
        w,
        h * 0.835,
      )
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(bottomCreamPath, creamPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Draws the vector SENTINEL-Ward heart outline with integrated ECG pulse trace.
class _HeartPulseMarkPainter extends CustomPainter {
  const _HeartPulseMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final strokePaint = Paint()
      ..color = AppColors.mustard
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final heartPath = Path()
      ..moveTo(w * 0.50, h * 0.92)
      ..cubicTo(
        w * 0.14,
        h * 0.68,
        w * 0.02,
        h * 0.38,
        w * 0.08,
        h * 0.22,
      )
      ..cubicTo(
        w * 0.14,
        h * 0.04,
        w * 0.42,
        h * 0.03,
        w * 0.50,
        h * 0.22,
      )
      ..cubicTo(
        w * 0.58,
        h * 0.03,
        w * 0.86,
        h * 0.04,
        w * 0.92,
        h * 0.22,
      )
      ..cubicTo(
        w * 0.98,
        h * 0.38,
        w * 0.86,
        h * 0.68,
        w * 0.50,
        h * 0.92,
      );
    canvas.drawPath(heartPath, strokePaint);

    final pulsePath = Path()
      ..moveTo(w * 0.14, h * 0.50)
      ..lineTo(w * 0.33, h * 0.50)
      ..lineTo(w * 0.40, h * 0.36)
      ..lineTo(w * 0.49, h * 0.65)
      ..lineTo(w * 0.59, h * 0.27)
      ..lineTo(w * 0.67, h * 0.50)
      ..lineTo(w * 0.86, h * 0.50);
    canvas.drawPath(pulsePath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Draws a restrained clinical ECG waveform separator below the branding header.
class _EcgDividerPainter extends CustomPainter {
  const _EcgDividerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double midY = size.height * 0.56;

    final ecgPaint = Paint()
      ..color = AppColors.navyMid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()
      ..moveTo(0, midY)
      ..lineTo(w * 0.72, midY)
      ..lineTo(w * 0.76, midY - size.height * 0.12)
      ..lineTo(w * 0.79, midY)
      ..lineTo(w * 0.81, midY + size.height * 0.14)
      ..lineTo(w * 0.84, size.height * 0.10)
      ..lineTo(w * 0.87, size.height * 0.92)
      ..lineTo(w * 0.90, midY)
      ..lineTo(w * 0.93, midY - size.height * 0.14)
      ..lineTo(w * 0.96, midY)
      ..lineTo(w, midY);

    canvas.drawPath(path, ecgPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
