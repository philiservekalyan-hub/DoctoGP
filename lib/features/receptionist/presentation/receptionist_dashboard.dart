
// lib/features/receptionist/presentation/receptionist_dashboard.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../app/router.dart';
import '../../../../core/models/appointment_model.dart';
import '../../../../core/models/appointment_request_model.dart';
import '../../../../core/models/subscription_access.dart';
import '../../../../core/providers/service_providers.dart';
import '../../../../core/providers/subscription_providers.dart';
import '../../../../core/services/patient_service.dart';
import '../../../../core/services/reception_stats_service.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/glass_card.dart';
import '../../../../core/widgets/section_header.dart';
import '../../../../shared/widgets/clinic_app_bar.dart';
import '../../shared/reschedule_appointment_dialog.dart';
import '../../subscription/widgets/subscription_banner.dart';
import '../../../core/services/dashboard_service.dart';
import 'add_patient_screen.dart';
import 'patient_lookup_screen.dart';
import 'pending_requests_screen.dart';
import 'unpaid_today_screen.dart';

/// Opens AddPatientScreen only when the clinic subscription allows
/// new-patient registration.
Future<bool> _openAddPatientIfAllowed({
  required BuildContext context,
  required WidgetRef ref,
  required String clinicId,
  LabCustomerMatch? prefill,
}) async {
  final access = ref.read(subscriptionAccessProvider(
    (entityType: 'clinic', entityId: clinicId, planType: 'clinic_monthly'),
  ));

  if (!access.allows(SubscriptionFeature.addNewPatient)) {
    await _showAddPatientUpgradeDialog(context, ref, clinicId);
    return false;
  }

  final added = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => prefill == null
          ? const AddPatientScreen()
          : AddPatientScreen(prefill: prefill),
    ),
  );

  return added == true;
}

/// Shared subscription upgrade dialog.
Future<void> _showAddPatientUpgradeDialog(
  BuildContext context,
  WidgetRef ref,
  String clinicId,
) async {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;

  final renew = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: colors.surface,
      title: Row(
        children: [
          Icon(Icons.lock_outline_rounded, color: colors.secondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Subscription inactive',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Registering new patients requires an active subscription.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Your existing patients remain fully accessible — you can '
            'check them in, view records, collect fees, and manage their '
            'appointments.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Renew to resume new registrations, staff invitations, '
            'analytics, and bulk exports.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.secondary,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Not now'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Renew now'),
        ),
      ],
    ),
  );

  if (renew == true && context.mounted) {
    context.push(
      '/subscription/checkout'
      '?entityType=clinic&entityId=$clinicId&planType=clinic_monthly',
    );
  }
}

class ReceptionistDashboard extends ConsumerStatefulWidget {
  const ReceptionistDashboard({super.key});

  @override
  ConsumerState<ReceptionistDashboard> createState() =>
      _ReceptionistDashboardState();
}

class _ReceptionistDashboardState
    extends ConsumerState<ReceptionistDashboard> {
  DateTime _queueDay = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final userAsync = ref.watch(currentUserProvider);

    return userAsync.when(
      loading: () => Scaffold(
        backgroundColor: colors.surface,
        body: Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: colors.surface,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Error: $e',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
            ),
          ),
        ),
      ),
      data: (user) {
        if (user == null) {
          return Scaffold(
            backgroundColor: colors.surface,
            body: Center(
              child: Text(
                'Not signed in.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          );
        }

        final clinicId = user.clinicId ?? '';
        if (clinicId.isEmpty) {
          return Scaffold(
            backgroundColor: colors.surface,
            body: Center(
              child: Text(
                'No clinic linked to your account.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          );
        }

        return _buildScaffold(context, user, clinicId);
      },
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    dynamic user,
    String clinicId,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final todayAsync = ref.watch(todayAllAppointmentsProvider);
    final invoiceAsync = ref.watch(todayInvoiceStatsProvider);
    final routedAsync = ref.watch(routedToDoctorProvider);
    final requestsAsync = ref.watch(pendingRequestsProvider);
    final dayQueueAsync = ref.watch(appointmentsForDayProvider(_queueDay));

    final firstName = (user.name as String?)
            ?.trim()
            .split(RegExp(r'\s+'))
            .first ??
        'there';

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: ClinicAppBar(title: 'Reception'),
      body: SafeArea(
        child: RefreshIndicator(
          color: colors.primary,
          onRefresh: () async {
            ref.invalidate(todayAllAppointmentsProvider);
            ref.invalidate(todayInvoiceStatsProvider);
            ref.invalidate(routedToDoctorProvider);
            ref.invalidate(pendingRequestsProvider);
            ref.invalidate(appointmentsForDayProvider(_queueDay));
          },
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _OwnerRenewReminder(
                  entityType: 'clinic',
                  planType: 'clinic_monthly',
                ),
                SubscriptionBanner(
                  entityType: 'clinic',
                  entityId: clinicId,
                  planType: 'clinic_monthly',
                  onRenew: () => _openCheckout(context, clinicId),
                ),
                Text(
                  'Hello, $firstName',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _greeting(),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                _AddPatientActionCard(
                  clinicId: clinicId,
                  onAdd: () => _openAddPatient(context, clinicId),
                  onRenewBlocked: () =>
                      _showAddPatientUpgradeDialog(context, ref, clinicId),
                ),
                const SizedBox(height: 20),
                _needsAttention(
                  context,
                  requestsAsync,
                  todayAsync,
                  invoiceAsync,
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Today at a glance'),
                const SizedBox(height: 8),
                _glanceGrid(context, todayAsync, invoiceAsync),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Today by doctor'),
                const SizedBox(height: 8),
                _byDoctor(context, todayAsync),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Today by slot'),
                const SizedBox(height: 8),
                _bySlot(context, todayAsync),
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: SectionHeader(title: 'Queue'),
                    ),
                    IconButton(
                      tooltip: 'Previous day',
                      icon: Icon(
                        Icons.chevron_left_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: () => setState(
                        () => _queueDay =
                            _queueDay.subtract(const Duration(days: 1)),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _queueDay,
                          firstDate: DateTime.now()
                              .subtract(const Duration(days: 365)),
                          lastDate: DateTime.now()
                              .add(const Duration(days: 365)),
                        );
                        if (d != null) {
                          setState(() => _queueDay = d);
                        }
                      },
                      child: Text(
                        DateFormat('EEE, dd MMM').format(_queueDay),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next day',
                      icon: Icon(
                        Icons.chevron_right_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                      onPressed: () => setState(
                        () => _queueDay =
                            _queueDay.add(const Duration(days: 1)),
                      ),
                    ),
                  ],
                ),
                _queueList(context, dayQueueAsync),
                const SizedBox(height: 24),
                const SectionHeader(title: 'Routed to Doctor'),
                const SizedBox(height: 8),
                _routedList(context, routedAsync),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // Subscription wiring
  // -------------------------------------------------------------

  void _openCheckout(BuildContext context, String clinicId) {
    context.push(
      '/subscription/checkout'
      '?entityType=clinic&entityId=$clinicId&planType=clinic_monthly',
    );
  }

  Future<void> _openAddPatient(
    BuildContext context,
    String clinicId,
  ) async {
    final added = await _openAddPatientIfAllowed(
      context: context,
      ref: ref,
      clinicId: clinicId,
    );

    if (added) {
      ref.invalidate(todayAllAppointmentsProvider);
      ref.invalidate(todayInvoiceStatsProvider);
      ref.invalidate(routedToDoctorProvider);
      ref.invalidate(pendingRequestsProvider);
      ref.invalidate(appointmentsForDayProvider(_queueDay));
    }
  }

  // -------------------------------------------------------------
  // Needs attention
  // -------------------------------------------------------------

  Widget _needsAttention(
    BuildContext context,
    AsyncValue<List<AppointmentRequestModel>> requestsAsync,
    AsyncValue<List<AppointmentModel>> todayAsync,
    AsyncValue<InvoiceDayStats> invoiceAsync,
  ) {
    final colors = Theme.of(context).colorScheme;
    final items = <Widget>[];

    final pendingReqs = requestsAsync.asData?.value.length ?? 0;

    if (pendingReqs > 0) {
      items.add(
        _attentionTile(
          context,
          icon: Icons.inbox_rounded,
          color: colors.secondary,
          title:
              '$pendingReqs new appointment request${pendingReqs == 1 ? '' : 's'}',
          subtitle: 'Assign doctors and slots',
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PendingRequestsScreen(),
            ),
          ),
        ),
      );
    }

    final today = todayAsync.asData?.value ?? const <AppointmentModel>[];
    final unconfirmed = today
        .where(
          (a) =>
              a.status == AppointmentStatus.awaitingConfirmation ||
              (a.status == AppointmentStatus.booked &&
                  a.confirmationRequested),
        )
        .length;

    if (unconfirmed > 0) {
      items.add(
        _attentionTile(
          context,
          icon: Icons.hourglass_top_rounded,
          color: colors.secondary,
          title:
              '$unconfirmed confirmation${unconfirmed == 1 ? '' : 's'} pending today',
          subtitle: 'Call or message patients to confirm',
          onTap: () {},
        ),
      );
    }

    final inv = invoiceAsync.asData?.value;
    if (inv != null && inv.unpaidCount > 0) {
      items.add(
        _attentionTile(
          context,
          icon: Icons.receipt_long_outlined,
          color: colors.error,
          title:
              '${inv.unpaidCount} unpaid invoice${inv.unpaidCount == 1 ? '' : 's'} today',
          subtitle: '₹${inv.unpaidAmount.toStringAsFixed(0)} outstanding',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const UnpaidTodayScreen(),
            ),
          ),
        ),
      );
    }

    if (items.isEmpty) {
      return GlassCard(
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline_rounded,
              color: colors.tertiary,
              size: 20,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Nothing needs your attention right now',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          items[i],
        ],
      ],
    );
  }

  Widget _attentionTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      borderColor: color.withOpacity(0.4),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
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
    );
  }

  // -------------------------------------------------------------
  // Today at a glance
  // -------------------------------------------------------------

  Widget _glanceGrid(
    BuildContext context,
    AsyncValue<List<AppointmentModel>> todayAsync,
    AsyncValue<InvoiceDayStats> invoiceAsync,
  ) {
    final colors = Theme.of(context).colorScheme;
    final today = todayAsync.asData?.value ?? const <AppointmentModel>[];

    final confirmed = today
        .where(
          (a) =>
              a.status == AppointmentStatus.confirmed ||
              a.status == AppointmentStatus.checkedIn ||
              a.status == AppointmentStatus.inConsult ||
              a.status == AppointmentStatus.completed,
        )
        .length;

    final unconfirmed = today
        .where(
          (a) =>
              a.status == AppointmentStatus.awaitingConfirmation ||
              (a.status == AppointmentStatus.booked &&
                  a.confirmationRequested),
        )
        .length;

    final inClinic = today
        .where(
          (a) =>
              a.status == AppointmentStatus.checkedIn ||
              a.status == AppointmentStatus.inConsult,
        )
        .length;

    final unassigned = today.where((a) => a.doctorDocId.isEmpty).length;
    final inv = invoiceAsync.asData?.value;

    final tiles = [
      _GlanceTile(
        label: 'Confirmed',
        value: '$confirmed',
        icon: Icons.verified_rounded,
        color: colors.tertiary,
      ),
      _GlanceTile(
        label: 'Pending confirm',
        value: '$unconfirmed',
        icon: Icons.hourglass_top_rounded,
        color: colors.secondary,
      ),
      _GlanceTile(
        label: 'In clinic',
        value: '$inClinic',
        icon: Icons.how_to_reg_rounded,
        color: colors.primary,
      ),
      _GlanceTile(
        label: 'Unassigned',
        value: '$unassigned',
        icon: Icons.person_off_outlined,
        color: unassigned > 0 ? colors.error : colors.onSurfaceVariant,
      ),
      _GlanceTile(
        label: 'Unpaid inv.',
        value: inv == null ? '—' : '${inv.unpaidCount}',
        icon: Icons.receipt_long_outlined,
        color: colors.error,
      ),
      _GlanceTile(
        label: 'Collected',
        value: inv == null
            ? '—'
            : '₹${inv.collectedAmount.toStringAsFixed(0)}',
        icon: Icons.currency_rupee_rounded,
        color: colors.tertiary,
      ),
    ];

    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 0.95,
      children: tiles.map((t) => _glanceCard(context, t)).toList(),
    );
  }

 Widget _glanceCard(BuildContext context, _GlanceTile tile) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;

  return GlassCard(
    padding: const EdgeInsets.symmetric(
      horizontal: 10,
      vertical: 8,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          tile.icon,
          color: tile.color,
          size: 17,
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            tile.value,
            maxLines: 1,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 1),
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              tile.label,
              maxLines: 1,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

  // -------------------------------------------------------------
  // Today by doctor
  // -------------------------------------------------------------

  Widget _byDoctor(
    BuildContext context,
    AsyncValue<List<AppointmentModel>> todayAsync,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = todayAsync.asData?.value ?? const <AppointmentModel>[];

    if (today.isEmpty) {
      return GlassCard(
        child: Text(
          'No appointments today',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    final byDoctor = <String, List<AppointmentModel>>{};
    for (final appointment in today) {
      final key = appointment.doctorName.isEmpty
          ? '(Unassigned)'
          : appointment.doctorName;
      byDoctor.putIfAbsent(key, () => []).add(appointment);
    }

    final entries = byDoctor.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    return GlassCard(
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Divider(
                height: 16,
                color: colors.outlineVariant,
              ),
            _doctorRow(context, entries[i].key, entries[i].value),
          ],
        ],
      ),
    );
  }

  Widget _doctorRow(
    BuildContext context,
    String name,
    List<AppointmentModel> appointments,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final confirmed = appointments
        .where(
          (a) =>
              a.status == AppointmentStatus.confirmed ||
              a.status == AppointmentStatus.checkedIn ||
              a.status == AppointmentStatus.inConsult ||
              a.status == AppointmentStatus.completed,
        )
        .length;

    final waiting = appointments
        .where(
          (a) =>
              a.status == AppointmentStatus.awaitingConfirmation ||
              a.status == AppointmentStatus.booked,
        )
        .length;

    return Row(
      children: [
        Icon(
          Icons.medical_services_rounded,
          color: colors.primary,
          size: 18,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Dr. $name',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        _chip(context, '${appointments.length}', colors.primary),
        const SizedBox(width: 6),
        _chip(context, '$confirmed ✓', colors.tertiary),
        const SizedBox(width: 6),
        _chip(context, '$waiting ⌛', colors.secondary),
      ],
    );
  }

  Widget _chip(BuildContext context, String text, Color color) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withOpacity(0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // Today by slot
  // -------------------------------------------------------------

  Widget _bySlot(
    BuildContext context,
    AsyncValue<List<AppointmentModel>> todayAsync,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final today = todayAsync.asData?.value ?? const <AppointmentModel>[];

    if (today.isEmpty) {
      return GlassCard(
        child: Text(
          'No appointments today',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    const periods = ['morning', 'afternoon', 'evening'];

    return Column(
      children: [
        for (final period in periods)
          _slotRow(context, period, today),
      ],
    );
  }

  Widget _slotRow(
    BuildContext context,
    String period,
    List<AppointmentModel> today,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final appointments =
        today.where((a) => a.slotPeriod == period).toList();

    final label = switch (period) {
      'morning' => 'Morning · 9–12',
      'afternoon' => 'Afternoon · 13–16',
      _ => 'Evening · 17–20',
    };

    final color = switch (period) {
      'morning' => colors.primary,
      'afternoon' => colors.secondary,
      _ => colors.tertiary,
    };

    final doctors = <String>{
      ...appointments.map((a) => a.doctorName),
    }..remove('');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        child: Row(
          children: [
            Container(
              width: 4,
              height: 32,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${appointments.length} appointment'
                    '${appointments.length == 1 ? '' : 's'}'
                    '${doctors.isEmpty ? '' : ' • ${doctors.length} doctor'
                        '${doctors.length == 1 ? '' : 's'}'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 3,
              ),
              decoration: BoxDecoration(
                color: color.withOpacity(0.13),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${appointments.length}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------
  // Queue list
  // -------------------------------------------------------------

  Widget _queueList(
    BuildContext context,
    AsyncValue<List<AppointmentModel>> dayAsync,
  ) {
    final colors = Theme.of(context).colorScheme;

    return dayAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
      ),
      error: (e, _) => GlassCard(
        child: Text(
          'Failed to load queue: $e',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          return const EmptyState(
            icon: Icons.queue_rounded,
            title: 'Nothing scheduled',
            subtitle: 'No appointments on this date.',
          );
        }

        return Column(
          children: list
              .map(
                (a) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _SimpleQueueRow(
                    appointment: a,
                    onChanged: () {
                      ref.invalidate(appointmentsForDayProvider(_queueDay));
                    },
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  // -------------------------------------------------------------
  // Routed list
  // -------------------------------------------------------------

  Widget _routedList(
    BuildContext context,
    AsyncValue<List<AppointmentModel>> routedAsync,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return routedAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: CircularProgressIndicator(color: colors.primary),
        ),
      ),
      error: (e, _) => GlassCard(
        child: Text(
          'Failed to load: $e',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.error,
          ),
        ),
      ),
      data: (list) {
        if (list.isEmpty) {
          return GlassCard(
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_outline_rounded,
                  color: colors.tertiary,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'No future appointments awaiting correction',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: list
              .map(
                (a) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _RoutedRow(appointment: a),
                ),
              )
              .toList(),
        );
      },
    );
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }
}

// ----------------------------------------------------------------
// Small widgets
// ----------------------------------------------------------------

class _GlanceTile {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _GlanceTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
}

// ----------------------------------------------------------------
// Queue row
// ----------------------------------------------------------------

class _SimpleQueueRow extends ConsumerWidget {
  final AppointmentModel appointment;
  final VoidCallback onChanged;

  const _SimpleQueueRow({
    required this.appointment,
    required this.onChanged,
  });

  Color _statusColor(ColorScheme colors) {
    switch (appointment.status) {
      case AppointmentStatus.awaitingConfirmation:
        return colors.secondary;
      case AppointmentStatus.confirmed:
      case AppointmentStatus.completed:
        return colors.tertiary;
      case AppointmentStatus.checkedIn:
        return colors.primary;
      case AppointmentStatus.inConsult:
        return colors.secondary;
      case AppointmentStatus.onHold:
        return colors.onSurfaceVariant;
      case AppointmentStatus.declined:
      case AppointmentStatus.cancelled:
      case AppointmentStatus.noShow:
        return colors.error;
      case AppointmentStatus.booked:
        return appointment.confirmationRequested
            ? colors.secondary
            : colors.onSurfaceVariant;
    }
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.13),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  tokenLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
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
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${DateFormat('hh:mm a').format(appointment.slot)}'
                      ' • Dr. ${appointment.doctorName.isEmpty ? '—' : appointment.doctorName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      appointment.statusLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _primaryAction(context, ref, colors),
              const SizedBox(width: 4),
              _moreMenu(context, ref, colors),
            ],
          ),
          if (appointment.consultationFees != null)
            _feesRow(context, ref, colors),
        ],
      ),
    );
  }

  Widget _feesRow(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colors,
  ) {
    final theme = Theme.of(context);
    final fees = appointment.consultationFees!;
    final isPaid = appointment.paymentStatus == PaymentStatus.paid;
    final isWaived = appointment.paymentStatus == PaymentStatus.waived;
    final color = (isPaid || isWaived) ? colors.tertiary : colors.secondary;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.currency_rupee_rounded,
                  size: 12,
                  color: color,
                ),
                const SizedBox(width: 2),
                Text(
                  isWaived
                      ? '${fees.toStringAsFixed(0)} · Waived'
                      : '${fees.toStringAsFixed(0)} · ${appointment.paymentStatusLabel}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          if (!isPaid && !isWaived)
            TextButton(
              onPressed: () => _collectFees(context, ref),
              style: TextButton.styleFrom(
                foregroundColor: colors.tertiary,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Mark paid'),
            ),
        ],
      ),
    );
  }

  Future<void> _collectFees(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;

    try {
      await ref.read(appointmentServiceProvider).markFeesPaid(
            appointmentDocId: appointment.docId,
            collectedByUid: user.uid,
          );

      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Fees collected · ₹${appointment.consultationFees!.toStringAsFixed(0)} · ${appointment.patientName}',
            ),
            backgroundColor: colors.tertiary,
          ),
        );

        ref.invalidate(todayInvoiceStatsProvider);
        onChanged();
      }
    } catch (e) {
      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }

  Widget _primaryAction(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colors,
  ) {
    switch (appointment.status) {
      case AppointmentStatus.booked:
      case AppointmentStatus.confirmed:
        return _textBtn(
          context,
          'Check In',
          colors.primary,
          () => _run(
            context,
            ref,
            'Checked in',
            () => ref.read(appointmentServiceProvider).updateStatus(
                  appointment.docId,
                  AppointmentStatus.checkedIn,
                ),
          ),
        );

      case AppointmentStatus.checkedIn:
        return _textBtn(
          context,
          'Send in',
          colors.secondary,
          () => _run(
            context,
            ref,
            'Sent to doctor',
            () => ref.read(appointmentServiceProvider).updateStatus(
                  appointment.docId,
                  AppointmentStatus.inConsult,
                ),
          ),
        );

      case AppointmentStatus.inConsult:
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.secondary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'With doctor',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.secondary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        );

      default:
        return const SizedBox.shrink();
    }
  }

  Widget _textBtn(
    BuildContext context,
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
      ),
      child: Text(label),
    );
  }

  Widget _moreMenu(
    BuildContext context,
    WidgetRef ref,
    ColorScheme colors,
  ) {
    return PopupMenuButton<String>(
      icon: Icon(
        Icons.more_vert_rounded,
        color: colors.onSurfaceVariant,
        size: 20,
      ),
      color: colors.surface,
      onSelected: (value) async {
        switch (value) {
          case 'request_confirmation':
            await _run(
              context,
              ref,
              'Confirmation requested',
              () => ref
                  .read(appointmentServiceProvider)
                  .requestConfirmation(appointment.docId),
            );
            break;

          case 'hold':
            await _run(
              context,
              ref,
              'Put on hold',
              () => ref
                  .read(appointmentServiceProvider)
                  .holdAppointment(appointment.docId),
            );
            break;

          case 'resume':
            await _run(
              context,
              ref,
              'Resumed',
              () => ref
                  .read(appointmentServiceProvider)
                  .resumeAppointment(appointment.docId),
            );
            break;

          case 'force_complete':
            await _forceComplete(context, ref);
            break;

          case 'reschedule':
            final changed =
                await showRescheduleDialog(context, ref, appointment);
            if (changed) {
              onChanged();
              ref.invalidate(todayAllAppointmentsProvider);
              ref.invalidate(routedToDoctorProvider);
            }
            break;

          case 'cancel':
            await _run(
              context,
              ref,
              'Cancelled',
              () => ref
                  .read(appointmentServiceProvider)
                  .cancelByStaff(appointment.docId),
            );
            break;

          case 'no_show':
            await _run(
              context,
              ref,
              'Marked no-show',
              () => ref
                  .read(appointmentServiceProvider)
                  .markNoShow(appointment.docId),
            );
            break;
        }
      },
      itemBuilder: (_) {
        final items = <PopupMenuEntry<String>>[];
        final status = appointment.status;

        if (status == AppointmentStatus.booked) {
          items.add(
            PopupMenuItem(
              value: 'request_confirmation',
              child: _MenuRow(
                icon: Icons.notifications_active_rounded,
                label: 'Request confirmation',
                color: colors.secondary,
              ),
            ),
          );
        }

        if (status == AppointmentStatus.onHold) {
          items.add(
            PopupMenuItem(
              value: 'resume',
              child: _MenuRow(
                icon: Icons.play_arrow_rounded,
                label: 'Resume',
                color: colors.tertiary,
              ),
            ),
          );
        } else if (status != AppointmentStatus.completed &&
            status != AppointmentStatus.cancelled &&
            status != AppointmentStatus.declined &&
            status != AppointmentStatus.noShow) {
          items.add(
            PopupMenuItem(
              value: 'hold',
              child: _MenuRow(
                icon: Icons.pause_rounded,
                label: 'Put on hold',
                color: colors.onSurfaceVariant,
              ),
            ),
          );
        }

        if (status == AppointmentStatus.booked ||
            status == AppointmentStatus.awaitingConfirmation ||
            status == AppointmentStatus.confirmed ||
            status == AppointmentStatus.onHold) {
          items.add(
            PopupMenuItem(
              value: 'reschedule',
              child: _MenuRow(
                icon: Icons.event_repeat_rounded,
                label: 'Reschedule',
                color: colors.primary,
              ),
            ),
          );
        }

        if (status == AppointmentStatus.inConsult) {
          items.add(
            PopupMenuItem(
              value: 'force_complete',
              child: _MenuRow(
                icon: Icons.warning_amber_rounded,
                label: 'Force complete (doctor unavailable)',
                color: colors.secondary,
              ),
            ),
          );
        }

        if (status != AppointmentStatus.completed &&
            status != AppointmentStatus.cancelled &&
            status != AppointmentStatus.declined) {
          items.add(
            PopupMenuItem(
              value: 'cancel',
              child: _MenuRow(
                icon: Icons.cancel_outlined,
                label: 'Cancel appointment',
                color: colors.error,
              ),
            ),
          );
        }

        if (status == AppointmentStatus.confirmed ||
            status == AppointmentStatus.booked) {
          items.add(
            PopupMenuItem(
              value: 'no_show',
              child: _MenuRow(
                icon: Icons.person_off_outlined,
                label: 'Mark no-show',
                color: colors.error,
              ),
            ),
          );
        }

        return items;
      },
    );
  }

  Future<void> _forceComplete(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final fees = await showDialog<double>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ReceptionFeesDialog(),
    );

    if (fees == null) return;

    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;

    try {
      await ref.read(appointmentServiceProvider).completeConsultation(
            appointmentDocId: appointment.docId,
            fees: fees,
            doctorUid: appointment.doctorDocId.isEmpty
                ? user.uid
                : appointment.doctorDocId,
          );

      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${appointment.tokenLabel} — force-completed · ₹${fees.toStringAsFixed(0)}',
            ),
            backgroundColor: colors.tertiary,
          ),
        );

        onChanged();
        ref.invalidate(todayAllAppointmentsProvider);
        ref.invalidate(todayInvoiceStatsProvider);
      }
    } catch (e) {
      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    String successLabel,
    Future<void> Function() action,
  ) async {
    try {
      await action();

      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${appointment.tokenLabel} — $successLabel · ${appointment.patientName}',
            ),
            backgroundColor: colors.tertiary,
          ),
        );

        onChanged();
        ref.invalidate(todayAllAppointmentsProvider);
        ref.invalidate(todayInvoiceStatsProvider);
        ref.invalidate(routedToDoctorProvider);
      }
    } catch (e) {
      if (context.mounted) {
        final colors = Theme.of(context).colorScheme;

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed: $e'),
            backgroundColor: colors.error,
          ),
        );
      }
    }
  }
}

// ----------------------------------------------------------------
// Force-complete fees dialog
// ----------------------------------------------------------------

class _ReceptionFeesDialog extends StatefulWidget {
  const _ReceptionFeesDialog();

  @override
  State<_ReceptionFeesDialog> createState() =>
      _ReceptionFeesDialogState();
}

class _ReceptionFeesDialogState extends State<_ReceptionFeesDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final value = double.tryParse(_ctrl.text.trim());

    if (value == null || value <= 0) {
      setState(() => _error = 'Enter a valid amount');
      return;
    }

    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(
        'Force complete',
        style: theme.textTheme.titleLarge?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Use only if the doctor is unavailable. Enter the fee to charge the patient.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            autofocus: true,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
            ),
            decoration: InputDecoration(
              prefixText: '₹ ',
              hintText: 'e.g. 500',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.secondary,
            foregroundColor: colors.onSecondary,
          ),
          child: const Text('Complete & charge'),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------
// Routed row
// ----------------------------------------------------------------

class _RoutedRow extends ConsumerWidget {
  final AppointmentModel appointment;

  const _RoutedRow({required this.appointment});

  Color _statusColor(ColorScheme colors) {
    switch (appointment.status) {
      case AppointmentStatus.awaitingConfirmation:
        return colors.secondary;
      case AppointmentStatus.confirmed:
        return colors.tertiary;
      case AppointmentStatus.booked:
        return colors.primary;
      case AppointmentStatus.onHold:
        return colors.onSurfaceVariant;
      default:
        return colors.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);

    final slotLabel =
        DateFormat('EEE, dd MMM · hh:mm a').format(appointment.slot);

    return GlassCard(
      borderColor: statusColor.withOpacity(0.4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: colors.primary.withOpacity(0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.local_hospital_outlined,
              color: colors.primary,
              size: 18,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  appointment.patientName,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  appointment.doctorName.isNotEmpty
                      ? 'Dr. ${appointment.doctorName}'
                      : 'Doctor unassigned',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: appointment.doctorName.isNotEmpty
                        ? colors.onSurfaceVariant
                        : colors.error,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  slotLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  appointment.statusLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () async {
              final changed =
                  await showRescheduleDialog(context, ref, appointment);

              if (changed) {
                ref.invalidate(todayAllAppointmentsProvider);
                ref.invalidate(todayInvoiceStatsProvider);
                ref.invalidate(routedToDoctorProvider);

                if (context.mounted) {
                  final currentColors =
                      Theme.of(context).colorScheme;

                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        '${appointment.tokenLabel} — rescheduled · ${appointment.patientName}',
                      ),
                      backgroundColor: currentColors.tertiary,
                    ),
                  );
                }
              }
            },
            style: TextButton.styleFrom(
              foregroundColor: colors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: const Size(0, 0),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('Edit slot'),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------
// Patient search results
// Kept for the existing patient lookup and linked-lab match flows.
// ----------------------------------------------------------------

class _PatientSearchResults extends ConsumerStatefulWidget {
  final String query;

  const _PatientSearchResults({required this.query});

  @override
  ConsumerState<_PatientSearchResults> createState() =>
      _PatientSearchResultsState();
}

class _PatientSearchResultsState
    extends ConsumerState<_PatientSearchResults> {
  bool _searchingLabs = true;
  List<LabCustomerMatch> _labMatches = const [];

  @override
  void initState() {
    super.initState();
    _searchLinkedLabs();
  }

  Future<void> _searchLinkedLabs() async {
    try {
      final user = await ref.read(currentUserProvider.future);

      if (user?.clinicId == null) {
        if (mounted) {
          setState(() => _searchingLabs = false);
        }
        return;
      }

      final matches = await ref
          .read(patientServiceProvider)
          .findLabCustomersAcrossLinkedLabs(
            clinicId: user!.clinicId!,
            name: widget.query.trim(),
          );

      if (mounted) {
        setState(() {
          _labMatches = matches;
          _searchingLabs = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _searchingLabs = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final resultsAsync = ref.watch(patientSearchProvider(widget.query));

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: ClinicAppBar(
        title: 'Results · ${widget.query}',
        showBackButton: true,
      ),
      body: SafeArea(
        child: resultsAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: colors.primary),
          ),
          error: (e, _) => Center(
            child: Text(
              'Error: $e',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
            ),
          ),
          data: (list) {
            final hasClinic = list.isNotEmpty;
            final hasLab = _labMatches.isNotEmpty;
            final loading = _searchingLabs;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (hasLab) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Found in linked labs',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ..._labMatches.map(
                    (match) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _labMatchCard(context, match),
                    ),
                  ),
                  if (hasClinic) const SizedBox(height: 12),
                ],
                if (hasClinic) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Registered with your clinic',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ...list.map(
                    (patient) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _resultCard(context, patient),
                    ),
                  ),
                ],
                if (loading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: colors.primary,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _labMatchCard(
    BuildContext context,
    LabCustomerMatch match,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      borderColor: colors.primary.withOpacity(0.4),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.primary.withOpacity(0.13),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.science_outlined,
                    color: colors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        match.fullName,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${match.displayPatientId} • ${match.labName}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${match.phone} • ${match.email}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Consumer(
              builder: (context, ref, _) {
                final user =
                    ref.watch(currentUserProvider).valueOrNull;
                final clinicId = user?.clinicId ?? '';

                if (clinicId.isEmpty) {
                  return const SizedBox.shrink();
                }

                final access = ref.watch(subscriptionAccessProvider((
                  entityType: 'clinic',
                  entityId: clinicId,
                  planType: 'clinic_monthly',
                )));

                final blocked = !access.allows(
                  SubscriptionFeature.addNewPatient,
                );

                return SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final added = await _openAddPatientIfAllowed(
                        context: context,
                        ref: ref,
                        clinicId: clinicId,
                        prefill: match,
                      );

                      if (added && context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                    icon: Icon(
                      blocked
                          ? Icons.lock_outline_rounded
                          : Icons.person_add_alt_1_rounded,
                      size: 16,
                    ),
                    label: Text(
                      blocked
                          ? 'Renew to register as clinic patient'
                          : 'Register as clinic patient',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor:
                          blocked ? colors.secondary : colors.primary,
                      side: BorderSide(
                        color: blocked ? colors.secondary : colors.primary,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _resultCard(
    BuildContext context,
    Map<String, dynamic> patient,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final name =
        '${patient['fullName'] ?? patient['name'] ?? 'Unknown'}';
    final patientId = '${patient['patientId'] ?? ''}';
    final phone = '${patient['phone'] ?? ''}';
    final uid = patient['docId'] as String;

    return GlassCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PatientLookupScreen(
              patientDocId: uid,
              patientName: name,
            ),
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: colors.primary.withOpacity(0.15),
              child: Text(
                _initials(name),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [patientId, phone]
                        .where((s) => s.isNotEmpty)
                        .join(' · '),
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
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));

    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();

    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

// ----------------------------------------------------------------
// Menu row helper
// ----------------------------------------------------------------

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _MenuRow({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------
// Owner-renewal reminder
// ----------------------------------------------------------------

class _OwnerRenewReminder extends ConsumerWidget {
  final String entityType;
  final String planType;

  const _OwnerRenewReminder({
    required this.entityType,
    required this.planType,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final user = ref.watch(currentUserProvider).valueOrNull;
    final entityId = user?.clinicId ?? '';

    if (entityId.isEmpty) return const SizedBox.shrink();

    final doc = ref.watch(entitySubscriptionProvider((
      entityType: entityType,
      entityId: entityId,
      planType: planType,
    )));

    if (doc == null) return const SizedBox.shrink();

    if (doc.status != 'active') return const SizedBox.shrink();

    final periodEnd = doc.currentPeriodEnd;
    if (periodEnd == null) return const SizedBox.shrink();

    final now = DateTime.now();
    final days = periodEnd.difference(now).inDays;

    if (days < 0 || days > 7) return const SizedBox.shrink();

    final label =
        days == 0 ? 'today' : 'in $days day${days == 1 ? '' : 's'}';

    final text = doc.autoRenew
        ? 'Clinic subscription auto-renews $label. '
            'No action needed unless payment fails.'
        : 'Clinic subscription expires $label. '
            'Ask the clinic owner to renew.';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.secondary.withOpacity(0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.secondary.withOpacity(0.35),
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.schedule_rounded,
            color: colors.secondary,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.secondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------
// Inline Add Patient action card
// ----------------------------------------------------------------

class _AddPatientActionCard extends ConsumerWidget {
  final String clinicId;
  final VoidCallback onAdd;
  final VoidCallback onRenewBlocked;

  const _AddPatientActionCard({
    required this.clinicId,
    required this.onAdd,
    required this.onRenewBlocked,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final access = ref.watch(subscriptionAccessProvider((
      entityType: 'clinic',
      entityId: clinicId,
      planType: 'clinic_monthly',
    )));

    final blocked = !access.allows(
      SubscriptionFeature.addNewPatient,
    );

    final accent = blocked ? colors.secondary : colors.primary;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            accent,
            Color.lerp(accent, colors.surface, 0.25)!,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: accent.withOpacity(0.20),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: blocked ? onRenewBlocked : onAdd,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.20),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    blocked
                        ? Icons.lock_outline_rounded
                        : Icons.person_add_alt_1_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        blocked ? 'Renew to add patients' : 'Add Patient',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        blocked
                            ? 'Subscription inactive — renew to register new patients'
                            : 'Register a new walk-in patient',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withOpacity(0.88),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.arrow_forward_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
