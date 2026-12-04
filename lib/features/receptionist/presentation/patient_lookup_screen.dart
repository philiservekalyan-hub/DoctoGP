
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/services/reception_stats_service.dart';
import '../../../core/services/dashboard_service.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import '../../shared/reschedule_appointment_dialog.dart';

class PatientLookupScreen extends ConsumerWidget {
  final String patientDocId;
  final String patientName;

  const PatientLookupScreen({
    super.key,
    required this.patientDocId,
    required this.patientName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final apptsAsync =
        ref.watch(patientAppointmentsProvider(patientDocId));

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: ClinicAppBar(
        title: patientName,
        showBackButton: true,
      ),
      body: SafeArea(
        child: apptsAsync.when(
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
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
          ),
          data: (appts) {
            final now = DateTime.now();

            final future = appts
                .where((a) => a.slot.isAfter(now))
                .where(
                  (a) =>
                      a.status != AppointmentStatus.cancelled &&
                      a.status != AppointmentStatus.declined &&
                      a.status != AppointmentStatus.noShow,
                )
                .toList()
              ..sort((a, b) => a.slot.compareTo(b.slot));

            final past = appts
                .where((a) => a.slot.isBefore(now))
                .toList()
              ..sort((a, b) => b.slot.compareTo(a.slot));

            // Distinct doctor history.
            final doctors = <String, _DoctorVisit>{};

            for (final a in past) {
              if (a.doctorName.isEmpty) continue;

              final key = a.doctorDocId;

              doctors.putIfAbsent(
                key,
                () => _DoctorVisit(name: a.doctorName),
              );

              doctors[key]!.visits++;

              if (a.slot.isAfter(doctors[key]!.lastVisit)) {
                doctors[key]!.lastVisit = a.slot;
              }
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _summaryRow(
                    context,
                    appts.length,
                    future.length,
                    past.length,
                  ),
                  const SizedBox(height: 24),

                  if (future.isNotEmpty) ...[
                    const SectionHeader(title: 'Upcoming'),
                    const SizedBox(height: 8),
                    ...future.map(
                      (a) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _futureCard(context, ref, a),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  if (doctors.isNotEmpty) ...[
                    const SectionHeader(title: 'Doctors seen'),
                    const SizedBox(height: 8),
                    ...doctors.values.map(
                      (d) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: GlassCard(
                          child: Row(
                            children: [
                              Icon(
                                Icons.medical_services_rounded,
                                color: colors.secondary,
                                size: 18,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Dr. ${d.name}',
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${d.visits} visit${d.visits == 1 ? '' : 's'}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  const SectionHeader(title: 'History'),
                  const SizedBox(height: 8),

                  if (past.isEmpty)
                    GlassCard(
                      child: Text(
                        'No past visits',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    ...past.map(
                      (a) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _historyRow(context, a),
                      ),
                    ),

                  const SizedBox(height: 40),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _summaryRow(
    BuildContext context,
    int total,
    int future,
    int past,
  ) {
    return Row(
      children: [
        Expanded(child: _miniStat(context, 'Total', '$total')),
        const SizedBox(width: 10),
        Expanded(child: _miniStat(context, 'Upcoming', '$future')),
        const SizedBox(width: 10),
        Expanded(child: _miniStat(context, 'Past', '$past')),
      ],
    );
  }

  Widget _miniStat(
    BuildContext context,
    String label,
    String value,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GlassCard(
      child: Column(
        children: [
          Text(
            value,
            style: textTheme.headlineSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _futureCard(
    BuildContext context,
    WidgetRef ref,
    AppointmentModel a,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GlassCard(
      borderColor: colors.primary.withOpacity(0.4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat('EEE, dd MMM · hh:mm a').format(a.slot),
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Dr. ${a.doctorName.isEmpty ? 'Unassigned' : a.doctorName}'
                  ' • ${a.tokenLabel} • ${a.statusLabel}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: () async {
              final changed =
                  await showRescheduleDialog(context, ref, a);

              if (changed) {
                ref.invalidate(
                  patientAppointmentsProvider(patientDocId),
                );
              }
            },
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }

  Widget _historyRow(
    BuildContext context,
    AppointmentModel a,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GlassCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat('dd MMM yyyy · hh:mm a').format(a.slot),
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Dr. ${a.doctorName.isEmpty ? '—' : a.doctorName}'
                  ' • ${a.statusLabel}',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            a.tokenLabel,
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _DoctorVisit {
  final String name;
  int visits = 0;
  DateTime lastVisit = DateTime(1970);

  _DoctorVisit({required this.name});
}
