
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/clinic_service.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class OwnerClinicSettingsScreen extends ConsumerWidget {
  const OwnerClinicSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final clinicAsync = ref.watch(currentClinicProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Clinic'),
      body: SafeArea(
        child: clinicAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Error: $e',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          data: (clinic) {
            if (clinic == null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Clinic not found',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  clinic.name,
                  style: textTheme.headlineMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                _infoRow(
                  context,
                  icon: Icons.location_on_outlined,
                  value: clinic.address ?? 'No address',
                ),
                const SizedBox(height: 12),
                _infoRow(
                  context,
                  icon: Icons.phone_outlined,
                  value: clinic.phone ?? 'No phone',
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _infoRow(
    BuildContext context, {
    required IconData icon,
    required String value,
  }) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 20,
          color: colors.primary,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            style: textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
