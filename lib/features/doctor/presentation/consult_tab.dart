
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/widgets/glass_card.dart';
import 'doctor_providers.dart';
import 'emergency_patient_search_screen.dart';

/// Tab 1 of the doctor shell when no appointment is selected.
///
/// Primary view: today's active appointment queue (checked-in /
/// in-consult), sorted by queue position.
///
/// Secondary action: Emergency patient search.
class ConsultTab extends ConsumerWidget {
  const ConsultTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final queueAsync = ref.watch(doctorTodayAppointmentsProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Consultation'),
        actions: [
          IconButton(
            tooltip: 'Emergency patient',
            icon: Icon(
              Icons.person_search_rounded,
              color: colors.error,
            ),
            onPressed: () => _openEmergencySearch(context),
          ),
        ],
      ),
      body: SafeArea(
        child: queueAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '$e',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
          ),
          data: (all) {
            final active = all
                .where(
                  (a) =>
                      a.status == AppointmentStatus.checkedIn ||
                      a.status == AppointmentStatus.inConsult,
                )
                .toList()
              ..sort((a, b) {
                // inConsult first, then by token.
                if (a.status == AppointmentStatus.inConsult &&
                    b.status != AppointmentStatus.inConsult) {
                  return -1;
                }
                if (b.status == AppointmentStatus.inConsult &&
                    a.status != AppointmentStatus.inConsult) {
                  return 1;
                }
                return a.tokenNumber.compareTo(b.tokenNumber);
              });

            if (active.isEmpty) {
              return _EmptyState(
                onEmergency: () => _openEmergencySearch(context),
              );
            }

            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Ready to consult',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pick a checked-in patient to start or resume.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                for (final a in active)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _QueueTile(appointment: a),
                  ),
                const SizedBox(height: 80),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEmergencySearch(context),
        backgroundColor: colors.error,
        foregroundColor: colors.onError,
        icon: const Icon(Icons.emergency_rounded),
        label: const Text('Emergency'),
      ),
    );
  }

  void _openEmergencySearch(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const EmergencyPatientSearchScreen(),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────
// Queue tile
// ─────────────────────────────────────────────────────────────────

class _QueueTile extends ConsumerWidget {
  final AppointmentModel appointment;

  const _QueueTile({required this.appointment});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final isInConsult =
        appointment.status == AppointmentStatus.inConsult;

    final statusColor = isInConsult
        ? colors.tertiary
        : colors.primary;

    return GlassCard(
      borderColor: statusColor.withOpacity(0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          ref.read(selectedAppointmentProvider.notifier).state =
              appointment;
        },
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.13),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  appointment.tokenLabel,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appointment.patientName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${appointment.patientId} • ${appointment.statusLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.13),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isInConsult ? 'Resume' : 'Start',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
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

// ─────────────────────────────────────────────────────────────────
// Empty state
// ─────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  final VoidCallback onEmergency;

  const _EmptyState({required this.onEmergency});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.medical_services_outlined,
              size: 56,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'No patients in queue',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Checked-in patients from reception will appear here.\n'
              'For an emergency patient without an appointment, tap '
              'the red button below.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              onPressed: onEmergency,
              icon: Icon(
                Icons.person_search_rounded,
                color: colors.error,
              ),
              label: Text(
                'Search emergency patient',
                style: TextStyle(
                  color: colors.error,
                ),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: colors.error.withOpacity(0.4),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
