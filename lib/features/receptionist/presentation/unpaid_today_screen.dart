
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/appointment_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/services/reception_stats_service.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

/// All appointments with a doctor-set fee that are still unpaid —
/// regardless of when they were completed.
///
/// This matches the "Unpaid inv." count shown on the receptionist
/// dashboard tile.
///
/// Single-field query on `paymentStatus`.
final unpaidTodayProvider =
    StreamProvider.autoDispose<List<AppointmentModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('appointments')
      .where(
        'paymentStatus',
        isEqualTo: PaymentStatus.unpaid.name,
      )
      .snapshots()
      .map((snap) {
    final list = snap.docs
        .map((d) => AppointmentModel.fromMap(d.id, d.data()))
        .where(
          (appointment) =>
              appointment.consultationFees != null &&
              appointment.consultationFees! > 0 &&
              appointment.paymentStatus == PaymentStatus.unpaid,
        )
        .toList()
      ..sort((a, b) {
        final at = a.consultEndedAt ?? a.slot;
        final bt = b.consultEndedAt ?? b.slot;
        return bt.compareTo(at);
      });

    return list;
  });
});

class UnpaidTodayScreen extends ConsumerWidget {
  const UnpaidTodayScreen({super.key});

  void _refresh(WidgetRef ref) {
    ref.invalidate(todayAllAppointmentsProvider);
    ref.invalidate(todayInvoiceStatsProvider);
    ref.invalidate(unpaidTodayProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final unpaidAsync = ref.watch(unpaidTodayProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: ClinicAppBar(
        title: 'Unpaid',
        showBackButton: true,
        extraActions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(
              Icons.refresh_rounded,
              color: colors.onSurfaceVariant,
              size: 20,
            ),
            onPressed: () => _refresh(ref),
          ),
        ],
      ),
      body: SafeArea(
        child: unpaidAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 40,
                    color: colors.error,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Unable to load unpaid fees',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$error',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => _refresh(ref),
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Try again'),
                  ),
                ],
              ),
            ),
          ),
          data: (list) {
            if (list.isEmpty) {
              return const EmptyState(
                icon: Icons.check_circle_outline_rounded,
                title: 'All caught up',
                subtitle: 'No unpaid consultation fees.',
              );
            }

            final total = list.fold<double>(
              0,
              (sum, appointment) =>
                  sum + (appointment.consultationFees ?? 0),
            );

            return Column(
              children: [
                _summaryBar(
                  context,
                  list.length,
                  total,
                ),
                Divider(
                  height: 1,
                  color: colors.outlineVariant,
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: list.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 10),
                    itemBuilder: (_, index) => _UnpaidRow(
                      appointment: list[index],
                      onChanged: () => _refresh(ref),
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

  Widget _summaryBar(
    BuildContext context,
    int count,
    double total,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      width: double.infinity,
      color: colors.surfaceContainerHighest.withOpacity(0.55),
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      child: Row(
        children: [
          Icon(
            Icons.receipt_long_outlined,
            color: colors.error,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$count unpaid · ₹${total.toStringAsFixed(0)} outstanding',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _UnpaidRow extends ConsumerWidget {
  final AppointmentModel appointment;
  final VoidCallback onChanged;

  const _UnpaidRow({
    required this.appointment,
    required this.onChanged,
  });

  Future<void> _markPaid(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final user = ref.read(currentUserProvider).valueOrNull;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Unable to identify the current user.'),
          backgroundColor: colors.error,
        ),
      );
      return;
    }

    try {
      await ref.read(appointmentServiceProvider).markFeesPaid(
            appointmentDocId: appointment.docId,
            collectedByUid: user.uid,
          );

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Fees collected · ₹${appointment.consultationFees!.toStringAsFixed(0)} · ${appointment.patientName}',
          ),
          backgroundColor: colors.primary,
        ),
      );

      onChanged();
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to collect fees: $e'),
          backgroundColor: colors.error,
        ),
      );
    }
  }

  Future<void> _waive(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final user = ref.read(currentUserProvider).valueOrNull;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Unable to identify the current user.'),
          backgroundColor: colors.error,
        ),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        icon: Icon(
          Icons.warning_amber_rounded,
          color: colors.tertiary,
          size: 30,
        ),
        title: Text(
          'Waive fees?',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          'Waive ₹${appointment.consultationFees!.toStringAsFixed(0)} for '
          '${appointment.patientName}?\n\nThis action cannot be undone.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.tertiary,
              foregroundColor: colors.onTertiary,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Waive fees'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await ref.read(appointmentServiceProvider).waiveFees(
            appointmentDocId: appointment.docId,
            collectedByUid: user.uid,
          );

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Fees waived · ${appointment.patientName}',
          ),
          backgroundColor: colors.primary,
        ),
      );

      onChanged();
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to waive fees: $e'),
          backgroundColor: colors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final fee = appointment.consultationFees ?? 0;
    final completedAt = appointment.consultEndedAt;

    final dateLabel = completedAt == null
        ? 'Completed'
        : 'Completed ${DateFormat('dd MMM yyyy · hh:mm a').format(completedAt)}';

    return GlassCard(
      borderColor: colors.error.withOpacity(0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.error.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.currency_rupee_rounded,
                  color: colors.error,
                  size: 19,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appointment.patientName,
                      style: textTheme.titleSmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${appointment.patientId} · Dr. ${appointment.doctorName}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      dateLabel,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '₹${fee.toStringAsFixed(0)}',
                style: textTheme.titleLarge?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _markPaid(context, ref),
                  icon: const Icon(
                    Icons.check_rounded,
                    size: 17,
                  ),
                  label: const Text('Mark paid'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    padding: const EdgeInsets.symmetric(
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              OutlinedButton(
                onPressed: () => _waive(context, ref),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.tertiary,
                  side: BorderSide(
                    color: colors.tertiary.withOpacity(0.65),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                child: const Text('Waive'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
