
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/services/dashboard_service.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class NursePatientQueue extends ConsumerWidget {
  const NursePatientQueue({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final apptAsync = ref.watch(todayAppointmentsProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Patient Queue'),
      body: SafeArea(
        child: apptAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(
            child: Text(
              'Error: $e',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return const EmptyState(
                icon: Icons.queue_rounded,
                title: 'No patients yet',
                subtitle:
                    'Today\'s appointments will appear here as they come in.',
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final appointment = list[i];
                final statusColor = _statusColor(
                  appointment.status,
                  colors,
                );

                return GlassCard(
                  borderColor: statusColor.withValues(alpha: 0.4),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          appointment.tokenLabel,
                          style: textTheme.bodySmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              appointment.patientName,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${appointment.patientId} • '
                              '${DateFormat('hh:mm a').format(appointment.slot)}',
                              style: textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          appointment.statusLabel,
                          style: textTheme.bodySmall?.copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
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

  Color _statusColor(
    AppointmentStatus status,
    ColorScheme colors,
  ) {
    switch (status) {
      case AppointmentStatus.confirmed:
        return colors.primary;

      case AppointmentStatus.checkedIn:
        return colors.tertiary;

      case AppointmentStatus.inConsult:
        return colors.secondary;

      case AppointmentStatus.completed:
        return colors.primary;

      case AppointmentStatus.declined:
      case AppointmentStatus.cancelled:
        return colors.error;

      case AppointmentStatus.booked:
        return colors.tertiary;

      default:
        return colors.onSurfaceVariant;
    }
  }
}
