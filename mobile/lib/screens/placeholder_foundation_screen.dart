import 'package:flutter/material.dart';
import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/constants/app_typography.dart';
import '../core/routing/app_routes.dart';
import '../widgets/sentinel_app_bar.dart';
import '../widgets/sentinel_bottom_nav.dart';
import '../widgets/sentinel_primary_button.dart';
import '../widgets/sentinel_status_indicator.dart';
import '../widgets/sentinel_text_field.dart';

/// Temporary foundation verification screen.
/// Verifies theme application, typography, spacing, reusable widgets, and route navigation
/// on mobile portrait layouts before implementing individual feature screens.
class PlaceholderFoundationScreen extends StatefulWidget {
  const PlaceholderFoundationScreen({
    required this.routeTitle,
    required this.routePath,
    super.key,
  });

  final String routeTitle;
  final String routePath;

  @override
  State<PlaceholderFoundationScreen> createState() => _PlaceholderFoundationScreenState();
}

class _PlaceholderFoundationScreenState extends State<PlaceholderFoundationScreen> {
  SentinelNavTab _activeTab = SentinelNavTab.liveWard;
  final TextEditingController _sampleFieldController = TextEditingController();

  @override
  void dispose() {
    _sampleFieldController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: SentinelAppBar(
        title: 'SENTINEL-Ward',
        subtitle: widget.routeTitle,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenHorizontal,
                vertical: AppSpacing.screenVertical,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - AppSpacing.screenVertical * 2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Design System Foundation', style: AppTypography.sectionTitle),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              'Active Route: ${widget.routePath} • Mobile Portrait Architecture Ready',
                              style: AppTypography.caption,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            const Wrap(
                              spacing: AppSpacing.xs,
                              runSpacing: AppSpacing.xs,
                              children: [
                                SentinelStatusIndicator(level: ClinicalStatusLevel.normal),
                                SentinelStatusIndicator(level: ClinicalStatusLevel.warning),
                                SentinelStatusIndicator(level: ClinicalStatusLevel.critical),
                                SentinelStatusIndicator(level: ClinicalStatusLevel.noSignal),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Core Input & Button Controls', style: AppTypography.sectionTitle),
                            const SizedBox(height: AppSpacing.sm),
                            SentinelTextField(
                              label: 'Sample Input Component',
                              controller: _sampleFieldController,
                              hintText: 'Enter nurse ID or ward note...',
                              prefixIcon: Icons.badge_outlined,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            SentinelPrimaryButton(
                              label: 'Verify Route Navigation',
                              icon: Icons.route_outlined,
                              onPressed: () {
                                final nextRoute = widget.routePath == AppRoutes.root
                                    ? AppRoutes.liveWard
                                    : AppRoutes.root;
                                Navigator.of(context).pushReplacementNamed(nextRoute);
                              },
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            SentinelPrimaryButton(
                              label: 'Secondary Navy Action',
                              variant: SentinelButtonVariant.navy,
                              onPressed: () {},
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Text(
                        'Placeholder screen only — backend APIs, WebSocket streams, and final nurse screens will be added step-by-step.',
                        style: AppTypography.caption,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: SentinelBottomNav(
        currentTab: _activeTab,
        activeAlertCount: 2,
        onTabSelected: (tab) {
          setState(() => _activeTab = tab);
        },
      ),
    );
  }
}
