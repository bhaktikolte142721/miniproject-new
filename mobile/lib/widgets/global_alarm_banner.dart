import 'package:flutter/material.dart';

import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../models/alert_data.dart';
import '../models/api/api_models.dart';
import '../models/realtime/realtime_event.dart';
import '../services/realtime/alarm_controller.dart';

/// Persistent clinical alarm overlay banner rendered across authenticated
/// screens whenever an unacknowledged (`active`) alarm exists.
///
/// Preserves SENTINEL-Ward's clinical severity distinctions:
/// - Critical alarms cannot be dismissed/minimized without acknowledging.
/// - Warning alarms can be minimized into a compact bar.
class GlobalAlarmBanner extends StatefulWidget {
  const GlobalAlarmBanner({
    required this.controller,
    required this.onViewPatient,
    required this.onOpenAlerts,
    super.key,
    this.nowProvider,
  });

  final AlarmController controller;
  final ValueChanged<int> onViewPatient;
  final VoidCallback onOpenAlerts;
  final DateTime Function()? nowProvider;

  @override
  State<GlobalAlarmBanner> createState() => _GlobalAlarmBannerState();
}

class _GlobalAlarmBannerState extends State<GlobalAlarmBanner> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        if (!controller.isSessionActive) {
          return const SizedBox.shrink();
        }

        final bool isReconnecting =
            controller.connectionStatus == RealtimeConnectionStatus.reconnecting;
        final bool isDisconnectedAfterSync =
            controller.hasSyncedInitialAlerts &&
                controller.connectionStatus ==
                    RealtimeConnectionStatus.disconnected;
        final bool isStreamLost = isReconnecting || isDisconnectedAfterSync;

        final Widget? connectionLostStrip = isStreamLost
            ? Material(
                color: AppColors.statusCriticalSurface,
                child: Container(
                  key: const Key('global_realtime_lost_banner'),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: AppColors.statusCriticalBorder,
                        width: 1.5,
                      ),
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.wifi_off_rounded,
                            size: 16,
                            color: AppColors.statusCritical,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Expanded(
                            child: Text(
                              isReconnecting
                                  ? 'Live stream lost — reconnecting. Alarms may be delayed.'
                                  : 'Live stream disconnected. Pull to refresh or check network.',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption.copyWith(
                                color: AppColors.statusCritical,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            : null;

        final activeAlarms = controller.activeAlarms;
        if (activeAlarms.isEmpty) {
          return connectionLostStrip ?? const SizedBox.shrink();
        }

        final safeIndex = _selectedIndex.clamp(0, activeAlarms.length - 1);
        final primaryAlarm = activeAlarms[safeIndex];
        final bool hasCritical = controller.activeCriticalAlarms.isNotEmpty;
        final bool isCritical =
            primaryAlarm.severity.trim().toLowerCase() == 'critical';

        if (!hasCritical && controller.warningMinimized) {
          final pill = Material(
            color: AppColors.statusWarningSurface,
            child: Container(
              key: const Key('global_alarm_minimized_pill'),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: AppColors.statusWarningBorder,
                    width: 1.5,
                  ),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: InkWell(
                  onTap: () => controller.setWarningMinimized(false),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: AppColors.statusWarning,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            '${activeAlarms.length} Warning ${activeAlarms.length == 1 ? 'Alert' : 'Alerts'} Active',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label.copyWith(
                              color: AppColors.statusWarning,
                            ),
                          ),
                        ),
                        Text(
                          'Expand',
                          style: AppTypography.caption.copyWith(
                            color: AppColors.navyPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          if (connectionLostStrip == null) return pill;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [connectionLostStrip, pill],
          );
        }

        final now = widget.nowProvider?.call() ?? DateTime.now();
        final formatted = WardAlertItem.fromApiAlert(primaryAlarm, now: now);
        final bool isAcknowledging =
            controller.acknowledgingAlertId == primaryAlarm.id;
        final Color bgColor = isCritical
            ? AppColors.statusCriticalSurface
            : AppColors.statusWarningSurface;
        final Color accentColor =
            isCritical ? AppColors.statusCritical : AppColors.statusWarning;
        final Color borderColor = isCritical
            ? AppColors.statusCritical
            : AppColors.statusWarningBorder;

        final ApiVitalReading? latestVital =
            controller.latestVitalsByPatientId[primaryAlarm.patientId];
        final String detailLine = _buildDetailLine(primaryAlarm, latestVital);

        final alarmBanner = Material(
          color: bgColor,
          child: Container(
            key: const Key('global_alarm_banner'),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: borderColor, width: 2),
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.sm,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accentColor,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isCritical
                                    ? Icons.error_outline_rounded
                                    : Icons.warning_amber_rounded,
                                size: 14,
                                color: AppColors.surfaceWhite,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isCritical ? 'CRITICAL ALERT' : 'WARNING ALERT',
                                style: AppTypography.badge.copyWith(
                                  color: AppColors.surfaceWhite,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        if (activeAlarms.length > 1) ...[
                          _PagerIconButton(
                            key: const Key('global_alarm_prev_button'),
                            tooltip: 'Previous active alarm',
                            icon: Icons.chevron_left_rounded,
                            onPressed: () {
                              setState(() {
                                _selectedIndex =
                                    (safeIndex - 1 + activeAlarms.length) %
                                        activeAlarms.length;
                              });
                            },
                          ),
                          Text(
                            '${safeIndex + 1}/${activeAlarms.length}',
                            style: AppTypography.caption.copyWith(
                              color: AppColors.textCharcoal,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          _PagerIconButton(
                            key: const Key('global_alarm_next_button'),
                            tooltip: 'Next active alarm',
                            icon: Icons.chevron_right_rounded,
                            onPressed: () {
                              setState(() {
                                _selectedIndex =
                                    (safeIndex + 1) % activeAlarms.length;
                              });
                            },
                          ),
                        ],
                        const Spacer(),
                        _BannerIconAction(
                          key: const Key('global_alarm_sound_toggle'),
                          semanticLabel: controller.soundEnabled
                              ? 'Mute alarm sound'
                              : 'Enable alarm sound',
                          icon: controller.soundEnabled
                              ? Icons.volume_up_rounded
                              : Icons.volume_off_rounded,
                          size: 18,
                          onPressed: controller.toggleSound,
                        ),
                        if (!hasCritical)
                          _BannerIconAction(
                            key: const Key('global_alarm_minimize_button'),
                            semanticLabel: 'Minimize warning alert',
                            icon: Icons.remove_rounded,
                            size: 20,
                            onPressed: () =>
                                controller.setWarningMinimized(true),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatted.bedNumber} • ${formatted.patientName} (${formatted.patientId})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.cardTitle.copyWith(
                        color: AppColors.textCharcoal,
                      ),
                    ),
                    Text(
                      '${formatted.alertTitle}${detailLine.isNotEmpty ? ' — $detailLine' : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption.copyWith(
                        color: accentColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (controller.actionError != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              controller.actionError!,
                              style: AppTypography.caption.copyWith(
                                color: AppColors.statusCritical,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: controller.clearActionError,
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                Icons.close_rounded,
                                size: 16,
                                color: AppColors.statusCritical,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      children: [
                        ElevatedButton(
                          key: const Key('global_alarm_ack_button'),
                          onPressed: isAcknowledging
                              ? null
                              : () => controller.acknowledgeAlert(primaryAlarm.id),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isCritical
                                ? AppColors.statusCritical
                                : AppColors.mustard,
                            foregroundColor: isCritical
                                ? AppColors.surfaceWhite
                                : AppColors.navyDark,
                            elevation: 0,
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: Text(
                            isAcknowledging ? 'Acknowledging...' : 'Acknowledge',
                          ),
                        ),
                        OutlinedButton(
                          key: const Key('global_alarm_view_patient_button'),
                          onPressed: () =>
                              widget.onViewPatient(primaryAlarm.patientId),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.navyPrimary,
                            backgroundColor: AppColors.surfaceWhite,
                            side: const BorderSide(
                              color: AppColors.navyPrimary,
                            ),
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm + 2,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: const Text('View Patient'),
                        ),
                        OutlinedButton(
                          key: const Key('global_alarm_alerts_button'),
                          onPressed: widget.onOpenAlerts,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textCharcoal,
                            backgroundColor: AppColors.surfaceWhite,
                            side: const BorderSide(
                              color: AppColors.borderDefault,
                            ),
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm + 2,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(AppRadius.pill),
                            ),
                          ),
                          child: const Text('Alerts'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        if (connectionLostStrip == null) return alarmBanner;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [connectionLostStrip, alarmBanner],
        );
      },
    );
  }

  String _buildDetailLine(ApiAlert alert, ApiVitalReading? latestVital) {
    final type = alert.alertType.trim().toLowerCase();
    if (latestVital != null &&
        latestVital.telemetryStatus.trim().toLowerCase() == 'valid') {
      if (type == 'spo2_low' && latestVital.spo2 != null) {
        return 'SpO₂ ${latestVital.spo2}%';
      }
      if ((type == 'heart_rate_high' || type == 'heart_rate_low') &&
          latestVital.heartRate != null) {
        return 'HR ${latestVital.heartRate} bpm';
      }
    }
    return alert.message.trim();
  }
}

class _PagerIconButton extends StatelessWidget {
  const _PagerIconButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return _BannerIconAction(
      semanticLabel: tooltip,
      icon: icon,
      size: 20,
      hitSize: 32,
      onPressed: onPressed,
    );
  }
}

class _BannerIconAction extends StatelessWidget {
  const _BannerIconAction({
    required this.semanticLabel,
    required this.icon,
    required this.size,
    required this.onPressed,
    this.hitSize = 36,
    super.key,
  });

  final String semanticLabel;
  final IconData icon;
  final double size;
  final double hitSize;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkResponse(
        onTap: onPressed,
        radius: hitSize / 2,
        child: SizedBox(
          width: hitSize,
          height: hitSize,
          child: Center(
            child: Icon(icon, size: size, color: AppColors.navyPrimary),
          ),
        ),
      ),
    );
  }
}
