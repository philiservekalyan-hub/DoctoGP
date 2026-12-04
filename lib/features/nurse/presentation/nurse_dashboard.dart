
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../core/models/appointment_model.dart';
import '../../../core/services/dashboard_service.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class NurseDashboard extends ConsumerWidget {
  const NurseDashboard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final userAsync = ref.watch(currentUserProvider);
    final apptAsync = ref.watch(todayAppointmentsProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Nurse Dashboard'),
      body: SafeArea(
        child: userAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: colors.primary),
          ),
          error: (e, _) => Center(
            child: Text(
              'Error: $e',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
            ),
          ),
          data: (user) => RefreshIndicator(
            color: colors.primary,
            onRefresh: () async {
              ref.invalidate(todayAppointmentsProvider);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Hello, ${user?.name.split(" ").first ?? "there"}',
                    style: textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ready for today\'s patients?',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Stats
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          label: 'Waiting',
                          value: apptAsync.when(
                            data: (list) => list
                                .where(
                                  (a) =>
                                      a.status ==
                                          AppointmentStatus.checkedIn ||
                                      a.status ==
                                          AppointmentStatus.confirmed,
                                )
                                .length
                                .toString()
                                .padLeft(2, '0'),
                            loading: () => '—',
                            error: (_, __) => '—',
                          ),
                          icon: Icons.hourglass_top_rounded,
                          accent: colors.tertiary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: StatCard(
                          label: 'In Consult',
                          value: apptAsync.when(
                            data: (list) => list
                                .where(
                                  (a) =>
                                      a.status ==
                                      AppointmentStatus.inConsult,
                                )
                                .length
                                .toString()
                                .padLeft(2, '0'),
                            loading: () => '—',
                            error: (_, __) => '—',
                          ),
                          icon: Icons.medical_services_rounded,
                          accent: colors.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: StatCard(
                          label: 'Completed',
                          value: apptAsync.when(
                            data: (list) => list
                                .where(
                                  (a) =>
                                      a.status ==
                                      AppointmentStatus.completed,
                                )
                                .length
                                .toString()
                                .padLeft(2, '0'),
                            loading: () => '—',
                            error: (_, __) => '—',
                          ),
                          icon: Icons.check_circle_outline_rounded,
                          accent: colors.secondary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(child: SizedBox()),
                    ],
                  ),

                  const SizedBox(height: 28),
                  const SectionHeader(title: 'Quick Actions'),
                  _quickActions(context),

                  const SizedBox(height: 28),
                  const SectionHeader(title: 'Today\'s Snapshot'),
                  _todaySnapshot(context, apptAsync),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final actions = [
      _Action(
        icon: Icons.monitor_heart_outlined,
        label: 'Record Vitals',
        color: colors.primary,
        onTap: () {},
      ),
      _Action(
        icon: Icons.queue_rounded,
        label: 'View Queue',
        color: colors.tertiary,
        onTap: () {},
      ),
      _Action(
        icon: Icons.medication_outlined,
        label: 'Medication Log',
        color: colors.secondary,
        onTap: () {},
      ),
      _Action(
        icon: Icons.assignment_outlined,
        label: 'Notes',
        color: colors.primary,
        onTap: () {},
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: actions.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        mainAxisExtent: 96,
      ),
      itemBuilder: (_, i) {
        final action = actions[i];

        return GlassCard(
          onTap: action.onTap,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(
                action.icon,
                color: action.color,
                size: 24,
              ),
              Flexible(
                child: Text(
                  action.label,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _todaySnapshot(
    BuildContext context,
    AsyncValue<List<AppointmentModel>> apptAsync,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return apptAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (list) {
        if (list.isEmpty) {
          return GlassCard(
            child: Text(
              'No appointments scheduled today.',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }

        final preview = list.take(3).toList();

        return Column(
          children: preview
              .map(
                (appointment) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: GlassCard(
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor:
                              colors.primaryContainer,
                          child: Text(
                            appointment.patientName.isNotEmpty
                                ? appointment.patientName[0].toUpperCase()
                                : '?',
                            style: textTheme.titleMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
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
                                style: textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                appointment.tokenLabel,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          appointment.statusLabel,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

class _Action {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  _Action({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
}
