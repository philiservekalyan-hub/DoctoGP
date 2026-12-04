
// lib/features/admin/presentation/clinics_list_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/admin_service.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class ClinicsListScreen extends ConsumerWidget {
  const ClinicsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clinicsAsync = ref.watch(allClinicsProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Clinics & Labs'),
      body: SafeArea(
        child: clinicsAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Error: $e',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          data: (clinics) {
            if (clinics.isEmpty) {
              return const EmptyState(
                icon: Icons.local_hospital_outlined,
                title: 'No clinics or labs yet',
                subtitle:
                    'Create the first clinic or lab from the Create tab.',
              );
            }

            // Clinics first, then labs; alphabetical within each group.
            final sorted = [...clinics]..sort((a, b) {
                if (a.isLab != b.isLab) {
                  return a.isLab ? 1 : -1;
                }

                return a.name
                    .toLowerCase()
                    .compareTo(b.name.toLowerCase());
              });

            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: sorted.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final clinic = sorted[i];
                final active = clinic.active;
                final isLab = clinic.isLab;

                final accent = isLab ? colors.tertiary : colors.primary;
                final iconBackground = active
                    ? accent
                    : colors.surfaceContainerHighest;
                final iconForeground =
                    active ? colors.onPrimary : colors.onSurfaceVariant;

                return GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              gradient: active
                                  ? LinearGradient(
                                      colors: [
                                        accent,
                                        accent.withOpacity(0.65),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    )
                                  : LinearGradient(
                                      colors: [
                                        iconBackground,
                                        colors.surfaceContainerLow,
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              isLab
                                  ? Icons.science_rounded
                                  : Icons.local_hospital_rounded,
                              color: iconForeground,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        clinic.name,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: colors.onSurface,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _typeChip(
                                      context,
                                      isLab: isLab,
                                      accent: accent,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  clinic.clinicCode ?? clinic.id,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: accent,
                                    letterSpacing: 0.6,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: active,
                            activeThumbColor: accent,
                            onChanged: (value) => ref
                                .read(adminServiceProvider)
                                .toggleClinicActive(clinic.id, value),
                          ),
                        ],
                      ),
                      if (clinic.address != null) ...[
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                clinic.address!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (clinic.phone != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.phone_outlined,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              clinic.phone!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _typeChip(
    BuildContext context, {
    required bool isLab,
    required Color accent,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.13),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: accent.withOpacity(0.25),
        ),
      ),
      child: Text(
        isLab ? 'LAB' : 'CLINIC',
        style: theme.textTheme.labelSmall?.copyWith(
          color: accent,
          fontSize: 9,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
