import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_typography.dart';

/// Primary nurse navigation sections matching SENTINEL-Ward's ward workflow.
enum SentinelNavTab {
  liveWard,
  patientsBeds,
  alerts,
  patientHistory,
  nurseActivity,
}

/// Reusable bottom navigation bar with Navy/Mustard clinical contrast and active alert count badge.
class SentinelBottomNav extends StatelessWidget {
  const SentinelBottomNav({
    required this.currentTab,
    required this.onTabSelected,
    super.key,
    this.activeAlertCount = 0,
  });

  final SentinelNavTab currentTab;
  final ValueChanged<SentinelNavTab> onTabSelected;
  final int activeAlertCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.navyPrimary,
        border: Border(
          top: BorderSide(color: AppColors.navyMid, width: 1),
        ),
      ),
      child: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: AppColors.navyPrimary,
          indicatorColor: AppColors.mustard,
          height: 68,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final isSelected = states.contains(WidgetState.selected);
            return AppTypography.badge.copyWith(
              fontSize: 11,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              color: isSelected ? AppColors.mustard : AppColors.textOnNavy.withValues(alpha: 0.78),
            );
          }),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            final isSelected = states.contains(WidgetState.selected);
            return IconThemeData(
              size: 22,
              color: isSelected ? AppColors.navyDark : AppColors.textOnNavy.withValues(alpha: 0.85),
            );
          }),
        ),
        child: NavigationBar(
          selectedIndex: currentTab.index,
          maintainBottomViewPadding: true,
          onDestinationSelected: (index) => onTabSelected(SentinelNavTab.values[index]),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.monitor_heart_outlined),
              selectedIcon: Icon(Icons.monitor_heart_rounded),
              label: 'Ward',
            ),
            const NavigationDestination(
              icon: Icon(Icons.bed_outlined),
              selectedIcon: Icon(Icons.bed_rounded),
              label: 'Beds',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: activeAlertCount > 0,
                backgroundColor: AppColors.statusCritical,
                textColor: AppColors.surfaceWhite,
                label: Text(activeAlertCount > 99 ? '99+' : '$activeAlertCount'),
                child: const Icon(Icons.notifications_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: activeAlertCount > 0,
                backgroundColor: AppColors.statusCritical,
                textColor: AppColors.surfaceWhite,
                label: Text(activeAlertCount > 99 ? '99+' : '$activeAlertCount'),
                child: const Icon(Icons.notifications_rounded),
              ),
              label: 'Alerts',
            ),
            const NavigationDestination(
              icon: Icon(Icons.history_outlined),
              selectedIcon: Icon(Icons.history_rounded),
              label: 'History',
            ),
            const NavigationDestination(
              icon: Icon(Icons.assignment_outlined),
              selectedIcon: Icon(Icons.assignment_rounded),
              label: 'Activity',
            ),
          ],
        ),
      ),
    );
  }
}
