/// Standardized spacing, sizing, and border-radius constants for SENTINEL-Ward mobile.
/// Designed cleanly for 390 x 844 portrait phones and responsive mobile viewports.
abstract final class AppSpacing {
  // Spacing scale (4dp baseline grid)
  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 12.0;
  static const double md = 16.0;
  static const double lg = 20.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;

  // Screen layout padding
  static const double screenHorizontal = 16.0;
  static const double screenVertical = 16.0;

  // Minimum accessible touch targets
  static const double minTouchTarget = 48.0;
  static const double buttonHeight = 48.0;
  static const double inputHeight = 50.0;

  // Border widths
  static const double borderThin = 1.0;
  static const double borderFocus = 1.6;
}

abstract final class AppRadius {
  static const double sm = 8.0;
  static const double md = 10.0;
  static const double lg = 12.0;
  static const double xl = 16.0;
  static const double pill = 999.0;
}
