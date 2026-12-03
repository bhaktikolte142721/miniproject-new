import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../models/patient_detail_data.dart';

/// Native Flutter trend chart card for Heart Rate or SpO₂ monitoring series.
class VitalTrendCard extends StatefulWidget {
  const VitalTrendCard({
    required this.title,
    required this.icon,
    required this.points15Min,
    required this.points1Hour,
    required this.yMin,
    required this.yMax,
    required this.yTicks,
    required this.thresholdValue,
    required this.shadeAboveThreshold,
    required this.unitSuffix,
    super.key,
    this.summaryBadgeText,
    this.showIconTile = false,
    this.useSolidNavySurface = false,
    this.yTickSuffix = '',
    this.emptyMessage = 'No live trend data — awaiting bedside signal',
  });

  final String title;
  final IconData icon;
  final List<VitalTrendPoint> points15Min;
  final List<VitalTrendPoint> points1Hour;
  final double yMin;
  final double yMax;
  final List<double> yTicks;
  final double thresholdValue;
  final bool shadeAboveThreshold;
  final String unitSuffix;
  final String? summaryBadgeText;
  final bool showIconTile;
  final bool useSolidNavySurface;
  final String yTickSuffix;
  final String emptyMessage;

  @override
  State<VitalTrendCard> createState() => _VitalTrendCardState();
}

class _VitalTrendCardState extends State<VitalTrendCard> {
  bool _show1Hour = false;

  @override
  Widget build(BuildContext context) {
    final activePoints =
        _show1Hour ? widget.points1Hour : widget.points15Min;
    final rangeLabel = _show1Hour ? 'Last 1 hr' : 'Last 15 min';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: widget.useSolidNavySurface
            ? AppColors.navyPrimary
            : AppColors.navyDark.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(
          color: widget.useSolidNavySurface
              ? AppColors.navyMid
              : AppColors.creamBackground.withValues(alpha: 0.28),
          width: AppSpacing.borderThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (widget.showIconTile)
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.mustard,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 18,
                    color: AppColors.navyDark,
                  ),
                )
              else
                Icon(widget.icon, size: 20, color: AppColors.mustard),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.sectionTitle.copyWith(
                    color: AppColors.surfaceWhite,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              if (widget.summaryBadgeText != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm - 2,
                    vertical: AppSpacing.xxs + 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.mustard,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    widget.summaryBadgeText!,
                    style: AppTypography.badge.copyWith(
                      color: AppColors.navyDark,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                    ),
                  ),
                )
              else
                Semantics(
                  button: true,
                  label: 'Switch time window, currently $rangeLabel',
                  child: InkWell(
                    onTap: () => setState(() => _show1Hour = !_show1Hour),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xxs + 2,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        border: Border.all(
                          color:
                              AppColors.creamBackground.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            rangeLabel,
                            style: AppTypography.caption.copyWith(
                              color: AppColors.creamBackground,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          const Icon(
                            Icons.keyboard_arrow_down_rounded,
                            size: 16,
                            color: AppColors.creamBackground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (activePoints.isEmpty)
            Container(
              height: 120,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.navyPrimary,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.navyMid),
              ),
              child: Text(
                widget.emptyMessage,
                textAlign: TextAlign.center,
                style: AppTypography.caption.copyWith(
                  color: AppColors.creamBackground.withValues(alpha: 0.78),
                ),
              ),
            )
          else
            SizedBox(
              height: 148,
              width: double.infinity,
              child: CustomPaint(
                painter: _VitalsTrendPainter(
                  points: activePoints,
                  yMin: widget.yMin,
                  yMax: widget.yMax,
                  yTicks: widget.yTicks,
                  thresholdValue: widget.thresholdValue,
                  shadeAboveThreshold: widget.shadeAboveThreshold,
                  unitSuffix: widget.unitSuffix,
                  yTickSuffix: widget.yTickSuffix,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VitalsTrendPainter extends CustomPainter {
  const _VitalsTrendPainter({
    required this.points,
    required this.yMin,
    required this.yMax,
    required this.yTicks,
    required this.thresholdValue,
    required this.shadeAboveThreshold,
    required this.unitSuffix,
    required this.yTickSuffix,
  });

  final List<VitalTrendPoint> points;
  final double yMin;
  final double yMax;
  final List<double> yTicks;
  final double thresholdValue;
  final bool shadeAboveThreshold;
  final String unitSuffix;
  final String yTickSuffix;

  double _yForValue(double value, double top, double bottom) {
    final clamped = value.clamp(yMin, yMax);
    final fraction = (clamped - yMin) / (yMax - yMin);
    return bottom - fraction * (bottom - top);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double leftPad = yTickSuffix.isNotEmpty ? 40 : 32;
    const double rightPad = 14;
    const double topPad = 24;
    const double bottomPad = 24;

    final double plotLeft = leftPad;
    final double plotRight = math.max(plotLeft + 20, size.width - rightPad);
    final double plotTop = topPad;
    final double plotBottom = math.max(plotTop + 20, size.height - bottomPad);

    final axisPaint = Paint()
      ..color = AppColors.creamBackground.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;

    // Shaded safe/reference band
    final double thresholdY = _yForValue(thresholdValue, plotTop, plotBottom);
    final Rect bandRect = shadeAboveThreshold
        ? Rect.fromLTRB(plotLeft, plotTop, plotRight, thresholdY)
        : Rect.fromLTRB(plotLeft, thresholdY, plotRight, plotBottom);
    canvas.drawRect(
      bandRect,
      Paint()
        ..color = AppColors.navyMid.withValues(alpha: 0.45)
        ..style = PaintingStyle.fill,
    );

    // Axes
    canvas.drawLine(
      Offset(plotLeft, plotTop),
      Offset(plotLeft, plotBottom),
      axisPaint,
    );
    canvas.drawLine(
      Offset(plotLeft, plotBottom),
      Offset(plotRight, plotBottom),
      axisPaint,
    );

    // Y-axis tick labels
    for (final tick in yTicks) {
      final y = _yForValue(tick, plotTop, plotBottom);
      canvas.drawLine(Offset(plotLeft - 3, y), Offset(plotLeft, y), axisPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${tick.toInt()}$yTickSuffix',
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.creamBackground.withValues(alpha: 0.78),
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(plotLeft - tp.width - 6, y - tp.height / 2));
    }

    // Dashed clinical threshold line
    final dashPaint = Paint()
      ..color = AppColors.creamBackground.withValues(alpha: 0.58)
      ..strokeWidth = 1.1;
    const double dashWidth = 4;
    const double dashSpace = 4;
    double x = plotLeft;
    while (x < plotRight) {
      final endX = math.min(x + dashWidth, plotRight);
      canvas.drawLine(
        Offset(x, thresholdY),
        Offset(endX, thresholdY),
        dashPaint,
      );
      x += dashWidth + dashSpace;
    }

    // Plot coordinates
    final double usableWidth = plotRight - plotLeft;
    final List<Offset> offsets = [];
    for (var i = 0; i < points.length; i++) {
      final double dx = points.length == 1
          ? plotLeft + usableWidth / 2
          : plotLeft + usableWidth * (0.08 + 0.84 * (i / (points.length - 1)));
      final double dy = _yForValue(points[i].value, plotTop, plotBottom);
      offsets.add(Offset(dx, dy));
    }

    // Polyline
    final linePaint = Paint()
      ..color = AppColors.mustard
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 1; i < offsets.length; i++) {
      linePath.lineTo(offsets[i].dx, offsets[i].dy);
    }
    canvas.drawPath(linePath, linePaint);

    // Data points & X-axis labels
    for (var i = 0; i < points.length; i++) {
      final offset = offsets[i];
      final point = points[i];

      if (point.isCritical) {
        canvas.drawCircle(
          offset,
          5.5,
          Paint()..color = AppColors.surfaceWhite,
        );
        canvas.drawCircle(
          offset,
          4.0,
          Paint()..color = AppColors.statusCritical,
        );
      } else {
        canvas.drawCircle(
          offset,
          4.0,
          Paint()..color = AppColors.mustard,
        );
      }

      final xTp = TextPainter(
        text: TextSpan(
          text: point.timeLabel,
          style: TextStyle(
            fontSize: 10.5,
            color: AppColors.creamBackground.withValues(alpha: 0.78),
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double labelX = (offset.dx - xTp.width / 2)
          .clamp(plotLeft, math.max(plotLeft, size.width - xTp.width - 2))
          .toDouble();
      xTp.paint(canvas, Offset(labelX, plotBottom + 5));
    }

    // Callout badge for the final point when highlighted critical
    final lastPoint = points.last;
    final lastOffset = offsets.last;
    if (lastPoint.isCritical) {
      final labelText = '${lastPoint.value.toInt()}${unitSuffix.isNotEmpty ? ' $unitSuffix' : '%'}';
      final badgeTp = TextPainter(
        text: TextSpan(
          text: labelText,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.surfaceWhite,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      final double badgeWidth = badgeTp.width + 14;
      final double badgeHeight = badgeTp.height + 6;
      final double badgeLeft = (lastOffset.dx - badgeWidth / 2)
          .clamp(plotLeft, math.max(plotLeft, size.width - badgeWidth - 4))
          .toDouble();
      final double badgeTop = math.max(0.0, lastOffset.dy - badgeHeight - 9);

      final badgeRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(badgeLeft, badgeTop, badgeWidth, badgeHeight),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        badgeRect,
        Paint()..color = AppColors.statusCritical,
      );
      badgeTp.paint(canvas, Offset(badgeLeft + 7, badgeTop + 3));
    }
  }

  @override
  bool shouldRepaint(covariant _VitalsTrendPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.yMin != yMin ||
        oldDelegate.yMax != yMax;
  }
}
