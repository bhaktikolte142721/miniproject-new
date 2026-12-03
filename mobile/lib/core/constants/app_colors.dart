import 'package:flutter/material.dart';

/// Centralized color tokens for the SENTINEL-Ward mobile application.
/// Enforces the 60/30/10 clinical palette: Navy Blue, Mustard Yellow, and Warm Cream.
abstract final class AppColors {
  // Primary Navy tones (~60% brand structure)
  static const Color navyPrimary = Color(0xFF0D243A);
  static const Color navyMid = Color(0xFF153554);
  static const Color navyDark = Color(0xFF081828);

  // Accent Mustard Yellow tones (~30% actions & active states)
  static const Color mustard = Color(0xFFF2B334);
  static const Color mustardPressed = Color(0xFFE3A222);
  static const Color mustardSoft = Color(0xFFFEF6E4);

  // Background Cream / Surface tones (~10% workspace surfaces)
  static const Color creamBackground = Color(0xFFF7F0E6);
  static const Color surfaceWhite = Color(0xFFFFFFFF);
  static const Color surfaceMuted = Color(0xFFFAF6EE);

  // Typography (Dark charcoal hierarchy)
  static const Color textPrimary = Color(0xFF1E293B);
  static const Color textCharcoal = Color(0xFF0D243A);
  static const Color textSecondary = Color(0xFF394856);
  static const Color textMuted = Color(0xFF52616E);
  static const Color textOnNavy = Color(0xFFF7F0E6);

  // Borders & Dividers
  static const Color borderDefault = Color(0xFFD5CDC1);
  static const Color borderSubtle = Color(0xFFE5DDD1);

  // Clinical Status Colors (restrained & distinct)
  static const Color statusNormal = Color(0xFF1E7E45);
  static const Color statusNormalSurface = Color(0xFFE9F5ED);
  static const Color statusNormalBorder = Color(0xFFB7DEC4);

  static const Color statusWarning = Color(0xFFB4690E);
  static const Color statusWarningSurface = Color(0xFFFEF4DC);
  static const Color statusWarningBorder = Color(0xFFEAD19A);

  static const Color statusCritical = Color(0xFFC8372D);
  static const Color statusCriticalSurface = Color(0xFFFDEAE8);
  static const Color statusCriticalBorder = Color(0xFFEBB6B1);

  static const Color statusNoSignal = Color(0xFF64748B);
  static const Color statusNoSignalSurface = Color(0xFFEDF0F4);
  static const Color statusNoSignalBorder = Color(0xFFCBD5E1);
}
