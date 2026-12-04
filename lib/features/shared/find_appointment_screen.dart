
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models/appointment_model.dart';
import '../../core/providers/service_providers.dart';
import '../../core/services/dashboard_service.dart';
import '../../core/widgets/glass_card.dart';
import '../../shared/widgets/clinic_app_bar.dart';
import 'reschedule_appointment_dialog.dart';

/// Free-text search screen — lets the receptionist pull up ANY upcoming
/// appointment (regardless of day) and edit the slot.
class FindAppointmentScreen extends ConsumerStatefulWidget {
  const FindAppointmentScreen({super.key});

  @override
  ConsumerState<FindAppointmentScreen> createState() =>
      _FindAppointmentScreenState();
}

class _FindAppointmentScreenState
    extends ConsumerState<FindAppointmentScreen> {
  final _ctrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final resultsAsync = ref.watch(_searchProvider(_query));

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(
        title: 'Find appointment',
        showBackButton: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _ctrl,
                autofocus: true,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: 'Name, phone, token, or code',
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                  suffixIcon: _ctrl.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear_rounded),
                          color: colors.onSurfaceVariant,
                          onPressed: () {
                            _ctrl.clear();
                            setState(() => _query = '');
                          },
                        ),
                  filled: true,
                  fillColor: colors.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: colors.outlineVariant,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: colors.outlineVariant,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: colors.primary,
                      width: 1.5,
                    ),
                  ),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Expanded(
              child: resultsAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(
                    color: colors.primary,
                  ),
                ),
                error: (error, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Error: $error',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                data: (list) {
                  if (list.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _query.isEmpty
                              ? 'Type to search upcoming appointments'
                              : 'No matches',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: list.length,
                    itemBuilder: (_, index) =>
                        _resultCard(context, ref, list[index]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultCard(
    BuildContext context,
    WidgetRef ref,
    AppointmentModel appointment,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    appointment.patientName,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${appointment.tokenLabel} • '
                    '${DateFormat('EEE, dd MMM · hh:mm a').format(appointment.slot)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Dr. ${appointment.doctorName.isEmpty ? 'Unassigned' : appointment.doctorName}'
                    ' • ${appointment.statusLabel}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () async {
                final changed = await showRescheduleDialog(
                  context,
                  ref,
                  appointment,
                );

                if (changed) {
                  ref.invalidate(todayAppointmentsProvider);
                  ref.invalidate(upcomingAppointmentsProvider);
                  ref.invalidate(pendingConfirmationsProvider);

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          '${appointment.tokenLabel} — rescheduled · '
                          '${appointment.patientName}',
                        ),
                        backgroundColor: colors.primary,
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              },
              child: const Text('Edit slot'),
            ),
          ],
        ),
      ),
    );
  }
}

final _searchProvider =
    StreamProvider.autoDispose.family<List<AppointmentModel>, String>(
  (ref, query) {
    return ref
        .read(appointmentServiceProvider)
        .searchUpcoming(query);
  },
);
