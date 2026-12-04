
// lib/features/doctor/presentation/doctor_dashboard.dart

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/appointment_model.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/models/user_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../shared/widgets/role_badge.dart';
import 'doctor_providers.dart';
import 'lab_order_create_screen.dart';
import 'lab_order_history_screen.dart';
import 'patient_history_screen.dart';
import 'patient_search_screen.dart';

class DoctorDashboard extends ConsumerWidget {
  const DoctorDashboard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final userAsync = ref.watch(currentUserProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: userAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: colors.primary),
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
          data: (user) => RefreshIndicator(
            color: colors.primary,
            onRefresh: () async {
              ref.invalidate(doctorTodayAppointmentsProvider);
              ref.invalidate(doctorLabOrdersProvider);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _header(context, ref, user),
                  const SizedBox(height: 24),
                  _statsRow(context, ref),
                  const SizedBox(height: 12),
                  _labTile(context, ref),
                  const SizedBox(height: 12),
                  _patientHistoryTile(context),
                  const SizedBox(height: 28),
                  const SectionHeader(title: "Today's Patients"),
                  const SizedBox(height: 8),
                  _patientList(context, ref),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      const Expanded(
                        child: SectionHeader(title: 'Pending reports'),
                      ),
                      TextButton(
                        onPressed: () => _openHistory(context),
                        child: Text(
                          'View all',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.secondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _pendingReports(context, ref),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    WidgetRef ref,
    UserModel? user,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isOwner = user?.role == UserRole.owner;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Welcome back,',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Dr. ${user?.name ?? ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),

        // Owner-only: jump to the owner dashboard.
        if (isOwner)
          IconButton(
            tooltip: 'Owner dashboard',
            onPressed: () => context.go('/doctor/owner'),
            icon: Icon(
              Icons.insights_rounded,
              color: colors.onSurfaceVariant,
            ),
          ),

        IconButton(
          tooltip: 'New lab order',
          onPressed: () => _openCreateLab(context, ref),
          icon: Icon(
            Icons.science_outlined,
            color: colors.secondary,
          ),
        ),
        IconButton(
          tooltip: 'Logout',
          onPressed: () => _confirmLogout(context),
          icon: Icon(
            Icons.logout_rounded,
            color: colors.error,
          ),
        ),
        RoleBadge(
          label: 'Doctor',
          color: colors.primary,
        ),
      ],
    );
  }

  Widget _statsRow(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;

    final apptAsync = ref.watch(doctorTodayAppointmentsProvider);
    final labAsync = ref.watch(doctorLabOrdersProvider);

    final inQueue = apptAsync.maybeWhen(
      data: (l) =>
          l.where((a) => a.status == AppointmentStatus.checkedIn).length,
      orElse: () => 0,
    );

    final completed = apptAsync.maybeWhen(
      data: (l) =>
          l.where((a) => a.status == AppointmentStatus.completed).length,
      orElse: () => 0,
    );

    final toReview = labAsync.maybeWhen(
      data: (l) => l.where((o) => o.status == LabOrderStatus.ready).length,
      orElse: () => 0,
    );

    final followUps = apptAsync.maybeWhen(
      data: (l) => l
          .where(
            (a) =>
                a.type == 'follow_up' &&
                a.status != AppointmentStatus.completed &&
                a.status != AppointmentStatus.cancelled,
          )
          .length,
      orElse: () => 0,
    );

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: StatCard(
                label: 'In queue',
                value: inQueue.toString().padLeft(2, '0'),
                icon: Icons.people_alt_rounded,
                accent: colors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatCard(
                label: 'Completed today',
                value: completed.toString().padLeft(2, '0'),
                icon: Icons.check_circle_outline_rounded,
                accent: colors.tertiary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: StatCard(
                label: 'Reports to review',
                value: toReview.toString().padLeft(2, '0'),
                icon: Icons.science_outlined,
                accent: colors.secondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatCard(
                label: 'Follow-ups',
                value: followUps.toString().padLeft(2, '0'),
                icon: Icons.event_repeat_rounded,
                accent: colors.primary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _labTile(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labAsync = ref.watch(doctorLabOrdersProvider);

    return labAsync.maybeWhen(
      data: (orders) {
        final pending = orders
            .where(
              (o) =>
                  o.status != LabOrderStatus.delivered &&
                  o.status != LabOrderStatus.cancelled &&
                  o.status != LabOrderStatus.noShow,
            )
            .length;

        final ready =
            orders.where((o) => o.status == LabOrderStatus.ready).length;

        return GlassCard(
          borderColor: colors.secondary.withOpacity(0.3),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openHistory(context),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.secondary.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.science_outlined,
                      color: colors.secondary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Lab order history',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ready > 0
                              ? '$ready ready · $pending active'
                              : '$pending active order${pending == 1 ? '' : 's'}',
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
      },
      orElse: () => const SizedBox.shrink(),
    );
  }

  Widget _patientHistoryTile(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      borderColor: colors.primary.withOpacity(0.3),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const PatientSearchScreen(),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primary.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.history_rounded,
                  color: colors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Patient consult history',
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      "Look up any patient's past visits, notes & tests",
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

  Widget _patientList(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final apptAsync = ref.watch(doctorTodayAppointmentsProvider);

    return apptAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
      ),
      error: (e, _) => GlassCard(
        child: Text(
          'Failed: $e',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.error,
          ),
        ),
      ),
      data: (list) {
        final active = list
            .where(
              (a) =>
                  a.status != AppointmentStatus.cancelled &&
                  a.status != AppointmentStatus.declined &&
                  a.status != AppointmentStatus.noShow,
            )
            .toList()
          ..sort(_sortToday);

        if (active.isEmpty) {
          return GlassCard(
            child: Column(
              children: [
                Icon(
                  Icons.event_busy_rounded,
                  size: 34,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 10),
                Text(
                  'No appointments today',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your schedule will appear here.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: active
              .map(
                (a) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _PatientRow(appointment: a),
                ),
              )
              .toList(),
        );
      },
    );
  }

  int _sortToday(AppointmentModel a, AppointmentModel b) {
    int rank(AppointmentModel x) => switch (x.status) {
          AppointmentStatus.inConsult => 0,
          AppointmentStatus.checkedIn => 1,
          AppointmentStatus.confirmed => 2,
          AppointmentStatus.awaitingConfirmation => 3,
          AppointmentStatus.booked => 4,
          AppointmentStatus.onHold => 5,
          AppointmentStatus.completed => 6,
          _ => 7,
        };

    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;

    if (a.status == AppointmentStatus.checkedIn &&
        b.status == AppointmentStatus.checkedIn) {
      final at = a.checkedInAt ?? a.slot;
      final bt = b.checkedInAt ?? b.slot;
      return at.compareTo(bt);
    }

    return a.slot.compareTo(b.slot);
  }

  Widget _pendingReports(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final labAsync = ref.watch(doctorLabOrdersProvider);

    return labAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 30),
        child: Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
      ),
      error: (e, _) => GlassCard(
        child: Text(
          'Failed: $e',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.error,
          ),
        ),
      ),
      data: (orders) {
        final active = orders
            .where(
              (o) =>
                  o.status != LabOrderStatus.delivered &&
                  o.status != LabOrderStatus.cancelled &&
                  o.status != LabOrderStatus.noShow,
            )
            .take(4)
            .toList();

        if (active.isEmpty) {
          return GlassCard(
            child: Column(
              children: [
                Icon(
                  Icons.science_outlined,
                  size: 34,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: 10),
                Text(
                  'No pending reports',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Lab orders you create will appear here.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: active
              .map(
                (o) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _PendingReportRow(order: o),
                ),
              )
              .toList(),
        );
      },
    );
  }

  void _openHistory(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const LabOrderHistoryScreen(),
      ),
    );
  }

  void _openCreateLab(BuildContext context, WidgetRef ref) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => const LabOrderCreateScreen(),
          ),
        )
        .then((_) => ref.invalidate(doctorLabOrdersProvider));
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          'Logout',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.onSurface,
          ),
        ),
        content: Text(
          'Are you sure you want to sign out?',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await FirebaseAuth.instance.signOut();

      if (!context.mounted) return;
      context.go('/login');
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not sign out: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }
}

// ─────────────────────────────────────────────────────────────────
// Patient appointment row
// ─────────────────────────────────────────────────────────────────

class _PatientRow extends ConsumerWidget {
  final AppointmentModel appointment;

  const _PatientRow({required this.appointment});

  Color _statusColor(ColorScheme colors) {
    switch (appointment.status) {
      case AppointmentStatus.inConsult:
        return colors.primary;
      case AppointmentStatus.checkedIn:
        return colors.secondary;
      case AppointmentStatus.confirmed:
      case AppointmentStatus.completed:
        return colors.tertiary;
      case AppointmentStatus.booked:
      case AppointmentStatus.awaitingConfirmation:
      case AppointmentStatus.onHold:
        return colors.onSurfaceVariant;
      default:
        return colors.error;
    }
  }

  Future<void> _handle(BuildContext context, WidgetRef ref) async {
    if (appointment.status == AppointmentStatus.checkedIn) {
      try {
        await ref
            .read(appointmentServiceProvider)
            .startConsult(appointment.docId);
      } catch (e) {
        if (context.mounted) {
          final colors = Theme.of(context).colorScheme;

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not start consult: $e'),
              backgroundColor: colors.error,
            ),
          );
        }
        return;
      }
    }

    ref.read(selectedAppointmentProvider.notifier).state = appointment;
    ref.read(doctorTabProvider.notifier).state = 1;
  }

  void _openHistory(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PatientHistoryScreen(
          patientDocId: appointment.patientDocId,
          patientNameHint: appointment.patientName,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);

    final tokenLabel = appointment.tokenNumber > 0
        ? appointment.tokenLabel
        : 'Pending';

    return GlassCard(
      borderColor: statusColor.withOpacity(0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  tokenLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openHistory(context),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                appointment.patientName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.history_rounded,
                              size: 14,
                              color: colors.onSurfaceVariant,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${appointment.patientId} • '
                          '${DateFormat('hh:mm a').format(appointment.slot)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (appointment.chiefComplaint != null &&
                            appointment.chiefComplaint!.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            appointment.chiefComplaint!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _actionButton(context, ref, colors),
            ],
          ),
          if (appointment.consultationFees != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: (appointment.paymentStatus == PaymentStatus.paid
                        ? colors.tertiary
                        : colors.error)
                    .withOpacity(0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Fees: ₹${appointment.consultationFees!.toStringAsFixed(0)} · '
                '${appointment.paymentStatusLabel}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: appointment.paymentStatus == PaymentStatus.paid
                      ? colors.tertiary
                      : colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _actionButton(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colors,
  ) {
    switch (appointment.status) {
      case AppointmentStatus.inConsult:
        return ElevatedButton(
          onPressed: () => _handle(context, ref),
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Open'),
        );

      case AppointmentStatus.checkedIn:
        return ElevatedButton(
          onPressed: () => _handle(context, ref),
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.secondary,
            foregroundColor: colors.onSecondary,
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Call in'),
        );

      case AppointmentStatus.completed:
        return OutlinedButton(
          onPressed: () => _handle(context, ref),
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.tertiary,
            side: BorderSide(color: colors.tertiary),
            padding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 10,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('View'),
        );

      default:
        return Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            color: _statusColor(colors).withOpacity(0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            appointment.statusLabel,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: _statusColor(colors),
                  fontWeight: FontWeight.w600,
                ),
          ),
        );
    }
  }
}

// ─────────────────────────────────────────────────────────────────
// Pending lab report row
// ─────────────────────────────────────────────────────────────────

class _PendingReportRow extends StatelessWidget {
  final LabOrderModel order;

  const _PendingReportRow({required this.order});

  Color _statusColor(ColorScheme colors) {
    switch (order.status) {
      case LabOrderStatus.ready:
      case LabOrderStatus.delivered:
        return colors.tertiary;
      case LabOrderStatus.processing:
        return colors.secondary;
      case LabOrderStatus.accepted:
      case LabOrderStatus.sampleCollected:
        return colors.primary;
      case LabOrderStatus.cancelled:
      case LabOrderStatus.noShow:
        return colors.error;
      default:
        return colors.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);

    return GlassCard(
      borderColor: statusColor.withOpacity(0.4),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PatientHistoryScreen(
              patientDocId: order.patientDocId,
              patientNameHint: order.patientName,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  order.status == LabOrderStatus.ready
                      ? Icons.description_rounded
                      : Icons.science_outlined,
                  color: statusColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      order.testsSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${order.patientName} • ${order.labName}',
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
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.13),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  order.statusLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
