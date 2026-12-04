
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/pill_models.dart';
import '../../../core/services/pill_service.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../shared/widgets/role_badge.dart';
import 'emergency_contact_screen.dart';
import 'patient_dashboard.dart';
import 'pill_schedule_form_screen.dart';

class PillReminderScreen extends ConsumerWidget {
  const PillReminderScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final dosesAsync = ref.watch(todayPillDosesProvider);
    final schedulesAsync = ref.watch(pillSchedulesProvider);
    final contactAsync = ref.watch(patientEmergencyContactProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        title: Row(
          children: [
            Icon(
              Icons.medication_rounded,
              color: colors.primary,
              size: 22,
            ),
            const SizedBox(width: 10),
            Text(
              'Pill Guard',
              style: theme.textTheme.titleLarge,
            ),
          ],
        ),
        actions: [
          RoleBadge(
            label: 'Patient',
            color: colors.primary,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: RefreshIndicator(
        color: colors.primary,
        onRefresh: () async {
          ref.invalidate(todayPillDosesProvider);
          ref.invalidate(pillSchedulesProvider);
          ref.invalidate(patientEmergencyContactProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
          children: [
            contactAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
              data: (contact) {
                if (contact != null) return const SizedBox.shrink();

                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: _infoBanner(
                    'Add an emergency contact to enable missed-dose alerts.',
                    colors.tertiary,
                    Icons.warning_amber_rounded,
                  ),
                );
              },
            ),

            Row(
              children: [
                const Expanded(
                  child: SectionHeader(title: "Today's doses"),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const PillScheduleFormScreen(),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add medication'),
                ),
              ],
            ),
            const SizedBox(height: 8),

            dosesAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => GlassCard(
                child: Text(
                  'Failed: $e',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                  ),
                ),
              ),
              data: (doses) {
                if (doses.isEmpty) {
                  return GlassCard(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Icon(
                            Icons.medication_outlined,
                            size: 32,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No doses scheduled today',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Add a medication and schedule to start tracking.',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Column(
                  children: doses
                      .map(
                        (d) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _DoseCard(dose: d),
                        ),
                      )
                      .toList(),
                );
              },
            ),

            const SizedBox(height: 24),
            const SectionHeader(title: 'Medications'),
            const SizedBox(height: 8),

            schedulesAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
              data: (schedules) {
                if (schedules.isEmpty) return const SizedBox.shrink();

                return Column(
                  children: schedules
                      .map(
                        (s) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _ScheduleRow(schedule: s),
                        ),
                      )
                      .toList(),
                );
              },
            ),

            const SizedBox(height: 24),
            const SectionHeader(title: 'Safety & device'),
            const SizedBox(height: 8),

            contactAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (_, __) => const SizedBox.shrink(),
              data: (contact) => _contactTile(context, contact),
            ),

            const SizedBox(height: 8),
            _pillGuardTile(context),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _contactTile(
    BuildContext context,
    Map<String, dynamic>? contact,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasContact = contact != null;

    return GlassCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const EmergencyContactScreen(),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.contact_phone_rounded,
                  color: colors.onPrimaryContainer,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasContact
                          ? 'Emergency contact: ${contact['name']}'
                          : 'Add emergency contact',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasContact
                          ? '${contact['relationship']} · ${contact['phone']}'
                          : 'Required for missed-dose alerts',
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

  Widget _pillGuardTile(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.developer_board_rounded,
                color: colors.onSurfaceVariant,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Pill Guard device',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Coming soon — pair a device to auto-confirm doses',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoBanner(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(.25)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DoseCard extends ConsumerWidget {
  final PillDose dose;

  const _DoseCard({required this.dose});

  Color _statusColor(ColorScheme colors) {
    return switch (dose.status) {
      PillDoseStatus.taken => colors.tertiary,
      PillDoseStatus.missed => colors.error,
      PillDoseStatus.skipped => colors.onSurfaceVariant,
      PillDoseStatus.pending => colors.secondary,
    };
  }

  IconData get _statusIcon => switch (dose.status) {
        PillDoseStatus.taken => Icons.check_circle_rounded,
        PillDoseStatus.missed => Icons.cancel_rounded,
        PillDoseStatus.skipped => Icons.remove_circle_rounded,
        PillDoseStatus.pending => Icons.schedule_rounded,
      };

  Future<void> _markTaken(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(pillServiceProvider).markTaken(dose.doseId);
    } catch (e) {
      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not mark taken: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }

  Future<void> _markSkipped(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(pillServiceProvider).markSkipped(dose.doseId);
    } catch (e) {
      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not mark skipped: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);

    final timeStr = DateFormat('h:mm a').format(dose.scheduledAt);

    final canAct = dose.status == PillDoseStatus.pending ||
        dose.status == PillDoseStatus.missed;

    return GlassCard(
      borderColor: statusColor.withOpacity(.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(.13),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _statusIcon,
                    color: statusColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dose.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        timeStr,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withOpacity(.13),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    dose.status.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (canAct) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _markTaken(context, ref),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Taken'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.tertiary,
                        foregroundColor: colors.onTertiary,
                        minimumSize: const Size.fromHeight(40),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _markSkipped(context, ref),
                      icon: const Icon(Icons.remove_rounded, size: 18),
                      label: const Text('Skip'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.onSurfaceVariant,
                        side: BorderSide(
                          color: colors.outline,
                        ),
                        minimumSize: const Size.fromHeight(40),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScheduleRow extends StatelessWidget {
  final PillSchedule schedule;

  const _ScheduleRow({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.medication_rounded,
                color: colors.onPrimaryContainer,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${schedule.medicationName} · ${schedule.dose}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    schedule.times.join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
