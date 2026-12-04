
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/services/dashboard_service.dart';

// -----------------------------------------------------------------
// Today's clinic appointments
// -----------------------------------------------------------------

final todayClinicAppointmentsProvider =
    StreamProvider.autoDispose<List<AppointmentModel>>((ref) {
  return ref.read(appointmentServiceProvider).watchClinicAppointments(
        date: DateTime.now(),
      );
});

// -----------------------------------------------------------------
// Live Queue Screen
// -----------------------------------------------------------------

class LiveQueueScreen extends ConsumerStatefulWidget {
  const LiveQueueScreen({super.key});

  @override
  ConsumerState<LiveQueueScreen> createState() =>
      _LiveQueueScreenState();
}

class _LiveQueueScreenState extends ConsumerState<LiveQueueScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;

  // Theme helpers
  ColorScheme get _cs => Theme.of(context).colorScheme;

  TextTheme get _tt => Theme.of(context).textTheme;

  Color get _muted => _cs.onSurfaceVariant;

  Color get _border => _cs.outlineVariant;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  // -----------------------------------------------------------------
  // Main screen
  // -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final apptAsync = ref.watch(todayClinicAppointmentsProvider);

    return Scaffold(
      backgroundColor: _cs.surface,
      appBar: AppBar(
        title: const Text('Live Queue'),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: _cs.primary,
          labelColor: _cs.primary,
          unselectedLabelColor: _muted,
          tabs: const [
            Tab(text: 'All'),
            Tab(text: 'Confirmed'),
            Tab(text: 'Pending'),
          ],
        ),
      ),
      body: apptAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(
            color: _cs.primary,
          ),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 40,
                  color: _cs.error,
                ),
                const SizedBox(height: 12),
                Text(
                  'Unable to load appointments',
                  style: _tt.titleMedium?.copyWith(
                    color: _cs.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$e',
                  textAlign: TextAlign.center,
                  style: _tt.bodyMedium?.copyWith(
                    color: _muted,
                  ),
                ),
              ],
            ),
          ),
        ),
        data: (all) {
          final confirmed = all.where((appointment) {
            return appointment.status ==
                    AppointmentStatus.confirmed ||
                appointment.status ==
                    AppointmentStatus.checkedIn ||
                appointment.status ==
                    AppointmentStatus.inConsult ||
                appointment.status ==
                    AppointmentStatus.completed;
          }).toList();

          final pending = all
              .where(
                (appointment) =>
                    appointment.status == AppointmentStatus.booked,
              )
              .toList();

          return TabBarView(
            controller: _tabs,
            children: [
              _listView(
                all,
                emptyHint: 'No appointments today',
              ),
              _listView(
                confirmed,
                emptyHint: 'No confirmed visits yet',
              ),
              _listView(
                pending,
                emptyHint: 'No pending confirmations',
              ),
            ],
          );
        },
      ),
    );
  }

  // -----------------------------------------------------------------
  // Queue list
  // -----------------------------------------------------------------

  Widget _listView(
    List<AppointmentModel> list, {
    required String emptyHint,
  }) {
    if (list.isEmpty) {
      return EmptyState(
        icon: Icons.queue_rounded,
        title: 'Nothing here',
        subtitle: emptyHint,
      );
    }

    final confirmedCount = list.where((appointment) {
      return appointment.status == AppointmentStatus.confirmed ||
          appointment.status == AppointmentStatus.checkedIn ||
          appointment.status == AppointmentStatus.inConsult;
    }).length;

    final pendingCount = list
        .where(
          (appointment) =>
              appointment.status == AppointmentStatus.booked,
        )
        .length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: StatCard(
                  label: 'Confirmed',
                  value: confirmedCount.toString().padLeft(2, '0'),
                  icon: Icons.check_circle_outline_rounded,
                  accent: _cs.tertiary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: StatCard(
                  label: 'Pending',
                  value: pendingCount.toString().padLeft(2, '0'),
                  icon: Icons.hourglass_top_rounded,
                  accent: _cs.secondary,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            itemCount: list.length,
            separatorBuilder: (_, __) =>
                const SizedBox(height: 10),
            itemBuilder: (_, index) {
              return _appointmentTile(list[index]);
            },
          ),
        ),
      ],
    );
  }

  // -----------------------------------------------------------------
  // Appointment card
  // -----------------------------------------------------------------

  Widget _appointmentTile(AppointmentModel appt) {
    final color = _colorFor(appt.status);

    final needsConfirmation =
        appt.status == AppointmentStatus.booked &&
            appt.confirmationRequested;

    return GlassCard(
      borderColor: needsConfirmation ? _cs.secondary : _border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Token
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  appt.tokenLabel,
                  style: _tt.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),

              const SizedBox(width: 10),

              // Patient details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appt.patientName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _tt.titleSmall?.copyWith(
                        color: _cs.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${appt.patientId} • ${DateFormat('hh:mm a').format(appt.slot)}',
                      style: _tt.bodySmall?.copyWith(
                        color: _muted,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 6),

              _statusChip(appt),
            ],
          ),

          if (needsConfirmation) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: _cs.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.notifications_active_outlined,
                    size: 15,
                    color: _cs.onSecondaryContainer,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Confirmation requested',
                      style: _tt.bodySmall?.copyWith(
                        color: _cs.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Doctor and actions
          Row(
            children: [
              Icon(
                Icons.person_outline,
                size: 15,
                color: _muted,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  appt.doctorName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _tt.bodySmall?.copyWith(
                    color: _muted,
                  ),
                ),
              ),

              if (appt.status == AppointmentStatus.confirmed)
                _actionButton(
                  label: 'Check In',
                  icon: Icons.how_to_reg_rounded,
                  onPressed: () => _updateStatus(
                    appt,
                    AppointmentStatus.checkedIn,
                  ),
                )
              else if (appt.status ==
                  AppointmentStatus.checkedIn)
                _actionButton(
                  label: 'Start Consult',
                  icon: Icons.play_circle_outline_rounded,
                  onPressed: () => _updateStatus(
                    appt,
                    AppointmentStatus.inConsult,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Status chip
  // -----------------------------------------------------------------

  Widget _statusChip(AppointmentModel appt) {
    final color = _colorFor(appt.status);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        appt.statusLabel,
        style: _tt.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Status action button
  // -----------------------------------------------------------------

  Widget _actionButton({
    required String label,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return TextButton.icon(
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 15,
      ),
      label: Text(label),
      style: TextButton.styleFrom(
        foregroundColor: _cs.primary,
        padding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 4,
        ),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: _tt.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Update appointment status
  // -----------------------------------------------------------------

  Future<void> _updateStatus(
    AppointmentModel appt,
    AppointmentStatus status,
  ) async {
    try {
      await ref
          .read(appointmentServiceProvider)
          .updateStatus(appt.docId, status);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to update appointment: $e'),
          backgroundColor: _cs.error,
        ),
      );
    }
  }

  // -----------------------------------------------------------------
  // Status colors
  // -----------------------------------------------------------------

  Color _colorFor(AppointmentStatus status) {
    switch (status) {
      case AppointmentStatus.confirmed:
        return _cs.tertiary;

      case AppointmentStatus.checkedIn:
        return _cs.primary;

      case AppointmentStatus.inConsult:
        return _cs.secondary;

      case AppointmentStatus.completed:
        return _cs.tertiary;

      case AppointmentStatus.declined:
      case AppointmentStatus.cancelled:
        return _cs.error;

      case AppointmentStatus.booked:
        return _cs.secondary;

      default:
        return _muted;
    }
  }
}
