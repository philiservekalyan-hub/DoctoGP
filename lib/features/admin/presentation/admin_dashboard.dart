
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../core/services/admin_service.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import 'canonical_tests_screen.dart';
import 'chemists_admin_screen.dart';
import 'ads_admin_screen.dart';
import 'manage_subscriptions_screen.dart';
import 'subscription_pricing.dart';

class AdminDashboard extends ConsumerWidget {
  const AdminDashboard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final userAsync = ref.watch(currentUserProvider);
    final clinicsAsync = ref.watch(allClinicsProvider);
    final chemistsAsync = ref.watch(allChemistsProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Admin Overview'),
      body: SafeArea(
        child: Container(
          color: colors.surface,
          child: userAsync.when(
            loading: () => Center(
              child: CircularProgressIndicator(
                color: colors.primary,
              ),
            ),
            error: (e, _) => Center(
              child: Text(
                'Error: $e',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
            data: (user) => RefreshIndicator(
              color: colors.primary,
              onRefresh: () async {
                ref.invalidate(allClinicsProvider);
                ref.invalidate(allChemistsProvider);
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Welcome, STAT Admin',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),

                    Text(
                      'Manage clinics, labs, and chemists on the platform',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Clinic and lab statistics
                    clinicsAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                      data: (entities) {
                        final clinics =
                            entities.where((e) => !e.isLab).toList();
                        final labs =
                            entities.where((e) => e.isLab).toList();
                        final active =
                            entities.where((e) => e.active).length;
                        final inactive = entities.length - active;

                        return Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: StatCard(
                                    label: 'Clinics',
                                    value: clinics.length
                                        .toString()
                                        .padLeft(2, '0'),
                                    icon: Icons.local_hospital_rounded,
                                    accent: AppColors.secondary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: StatCard(
                                    label: 'Labs',
                                    value: labs.length
                                        .toString()
                                        .padLeft(2, '0'),
                                    icon: Icons.science_rounded,
                                    accent: AppColors.labAccent,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: StatCard(
                                    label: 'Active',
                                    value: active
                                        .toString()
                                        .padLeft(2, '0'),
                                    icon: Icons.check_circle_rounded,
                                    accent: AppColors.success,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: StatCard(
                                    label: 'Inactive',
                                    value: inactive
                                        .toString()
                                        .padLeft(2, '0'),
                                    icon: Icons.pause_circle_rounded,
                                    accent: AppColors.warning,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 24),

                    // Chemist statistics
                    chemistsAsync.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                      data: (chemists) {
                        final active =
                            chemists.where((c) => c.isActive).length;
                        final inactive = chemists.length - active;
                        final delivering =
                            chemists.where((c) => c.deliveryAvailable).length;

                        return Row(
                          children: [
                            Expanded(
                              child: StatCard(
                                label: 'Chemists',
                                value: chemists.length
                                    .toString()
                                    .padLeft(2, '0'),
                                icon: Icons.local_pharmacy_rounded,
                                accent: AppColors.patientAccent,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: StatCard(
                                label: 'Delivering',
                                value: delivering
                                    .toString()
                                    .padLeft(2, '0'),
                                icon: Icons.delivery_dining_rounded,
                                accent: AppColors.info,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: StatCard(
                                label: 'Inactive',
                                value: inactive
                                    .toString()
                                    .padLeft(2, '0'),
                                icon: Icons.pause_circle_rounded,
                                accent: AppColors.warning,
                              ),
                            ),
                          ],
                        );
                      },
                    ),

                    const SizedBox(height: 28),

                    const SectionHeader(title: 'Manage'),

                    _manageTile(
                      context: context,
                      icon: Icons.list_alt_rounded,
                      accent: colors.primary,
                      title: 'Test catalogue',
                      subtitle:
                          'Create and manage canonical tests across all labs',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const CanonicalTestsScreen(),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    _manageTile(
                      context: context,
                      icon: Icons.local_pharmacy_rounded,
                      accent: AppColors.patientAccent,
                      title: 'Chemists',
                      subtitle:
                          'Add vetted pharmacies, set UPI, delivery range, and serviceable pincodes',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ChemistsAdminScreen(),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    _manageTile(
                      context: context,
                      icon: Icons.campaign_rounded,
                      accent: colors.tertiary,
                      title: 'Sponsored offers',
                      subtitle:
                          'Upload PNG creatives, schedule patient-dashboard ads, approve submissions',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const AdsAdminScreen(),
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),
		    
		    _manageTile(
  			context: context,
  			icon: Icons.price_change_rounded,
  			accent: AppColors.success,
  			title: 'Subscription Pricing',
  			subtitle:
      			'Manage master plans, pricing, discounts and features for clinics, labs and chemists',
  			onTap: () => Navigator.of(context).push(
   			MaterialPageRoute(
      			builder: (_) => const SubscriptionPricingScreen(),
    			),
  		       ),
		     ),
			const SizedBox(height: 10),
                    _manageTile(
                      context: context,
                      icon: Icons.workspace_premium_rounded,
                      accent: colors.primary,
                      title: 'Subscriptions',
                      subtitle:
                          'Set per-entity plan amounts for clinics, labs, and chemists',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ManageSubscriptionsScreen(),
                        ),
                      ),
                    ),

                    const SizedBox(height: 28),

                    const SectionHeader(title: 'Recent'),

                    clinicsAsync.when(
                      loading: () => Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: CircularProgressIndicator(
                            color: colors.primary,
                          ),
                        ),
                      ),
                      error: (e, _) => GlassCard(
                        child: Text(
                          'Error: $e',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.error,
                          ),
                        ),
                      ),
                      data: (entities) {
                        if (entities.isEmpty) {
                          return GlassCard(
                            child: Text(
                              'No clinics or labs yet. Use the Create tab to add the first one.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          );
                        }

                        return Column(
                          children: entities.take(3).map((c) {
                            final isLab = c.isLab;
                            final accent = isLab
                                ? AppColors.labAccent
                                : AppColors.secondary;

                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: GlassCard(
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            accent,
                                            accent.withOpacity(.6),
                                          ],
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                        ),
                                        borderRadius:
                                            BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        isLab
                                            ? Icons.science_rounded
                                            : Icons.local_hospital_rounded,
                                        color: colors.surface,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            c.name,
                                            style: theme.textTheme.titleMedium
                                                ?.copyWith(
                                              color: colors.onSurface,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            c.address ?? 'No address',
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                              color:
                                                  colors.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _manageTile({
    required BuildContext context,
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: accent.withOpacity(.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  color: accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
