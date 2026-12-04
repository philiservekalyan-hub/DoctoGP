
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/chemist_model.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import 'chemist_form_screen.dart';

// Stream of all chemists, used by this screen and AdminDashboard.
final allChemistsProvider =
    StreamProvider.autoDispose<List<ChemistModel>>((ref) {
  return FirebaseFirestore.instance
      .collection('chemists')
      .orderBy('name')
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => ChemistModel.fromMap(doc.id, doc.data()))
            .toList(),
      );
});

// Look up a clinic name by id for the "Linked to" chips.
final _clinicNameProvider =
    FutureProvider.autoDispose.family<String, String>((ref, clinicId) async {
  if (clinicId.isEmpty) return '';

  final doc = await FirebaseFirestore.instance
      .collection('clinics')
      .doc(clinicId)
      .get();

  return (doc.data()?['name'] ?? clinicId).toString();
});

// Each chemist has one canonical subscription document:
// subscriptions/chemist__<chemistId>.
final chemistSubscriptionProvider =
    StreamProvider.autoDispose.family<Map<String, dynamic>?, String>(
  (ref, chemistId) {
    return FirebaseFirestore.instance
        .collection('subscriptions')
        .doc('chemist__$chemistId')
        .snapshots()
        .map((snapshot) => snapshot.exists ? snapshot.data() : null);
  },
);

class ChemistsAdminScreen extends ConsumerWidget {
  const ChemistsAdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final chemistsAsync = ref.watch(allChemistsProvider);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: const ClinicAppBar(title: 'Chemists'),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => const ChemistFormScreen(),
          ),
        ),
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        icon: const Icon(Icons.local_pharmacy_rounded),
        label: const Text('Add chemist'),
      ),
      body: SafeArea(
        child: chemistsAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colorScheme.primary,
            ),
          ),
          error: (error, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Unable to load chemists: $error',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ),
          ),
          data: (chemists) {
            if (chemists.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_pharmacy_outlined,
                        size: 48,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No chemists added yet',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Add a chemist so patients can order prescriptions.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: chemists.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, index) {
                return _ChemistRow(chemist: chemists[index]);
              },
            );
          },
        ),
      ),
    );
  }
}


class _ChemistSubscriptionInfo extends ConsumerWidget {
  final String chemistId;

  const _ChemistSubscriptionInfo({required this.chemistId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subscriptionAsync =
        ref.watch(chemistSubscriptionProvider(chemistId));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withOpacity(0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.outlineVariant.withOpacity(0.6)),
      ),
      child: subscriptionAsync.when(
        loading: () => const Row(
          children: [
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(strokeWidth: 1.8),
            ),
            SizedBox(width: 8),
            Text('Loading subscription…'),
          ],
        ),
        error: (error, _) => Row(
          children: [
            Icon(Icons.warning_amber_rounded,
                size: 16, color: colors.error),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Subscription unavailable: $error',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
          ],
        ),
        data: (subscription) {
          if (subscription == null) {
            return Row(
              children: [
                Icon(Icons.info_outline, size: 16, color: colors.onSurfaceVariant),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Subscription: Not configured',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            );
          }

          final planName =
              (subscription['planName'] ?? subscription['planCode'] ?? 'Plan')
                  .toString();
          final status =
              (subscription['status'] ?? 'unknown').toString().toLowerCase();
          final cycle =
              (subscription['billingCycle'] ?? 'monthly').toString();
          final amount = subscription['amountInr'] ??
              subscription['planAmount'] ??
              subscription['amount'];
          final currency =
              (subscription['currency'] ?? 'INR').toString();
          final endDate = _readSubscriptionDate(
            subscription['currentPeriodEnd'],
          );

          final statusColor = switch (status) {
            'active' => colors.primary,
            'pending_payment' => colors.tertiary,
            'past_due' || 'suspended' || 'expired' || 'cancelled' =>
              colors.error,
            _ => colors.onSurfaceVariant,
          };

          final cycleLabel = switch (cycle) {
            'halfYearly' => 'Half-yearly',
            'quarterly' => 'Quarterly',
            'yearly' => 'Yearly',
            'monthly' => 'Monthly',
            _ => cycle,
          };

          final amountLabel = amount is num
              ? ' · $currency ${amount.toStringAsFixed(2)}'
              : '';

          final expiryLabel = endDate == null
              ? ''
              : ' · Expires ${_formatSubscriptionDate(endDate)}';

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.card_membership_rounded,
                      size: 16, color: colors.primary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Subscription: $planName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.13),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _subscriptionStatusLabel(status),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '$cycleLabel$amountLabel$expiryLabel',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

DateTime? _readSubscriptionDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return null;
}

String _formatSubscriptionDate(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$day/$month/${value.year}';
}

String _subscriptionStatusLabel(String status) {
  return switch (status) {
    'pending_payment' => 'Payment pending',
    'past_due' => 'Past due',
    'active' => 'Active',
    'suspended' => 'Suspended',
    'expired' => 'Expired',
    'cancelled' => 'Cancelled',
    _ => status.isEmpty ? 'Unknown' : status.replaceAll('_', ' '),
  };
}

class _ChemistRow extends ConsumerWidget {
  final ChemistModel chemist;

  const _ChemistRow({required this.chemist});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final statusColor = chemist.isActive
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;

    final deliveryColor = chemist.deliveryAvailable
        ? colorScheme.secondary
        : colorScheme.onSurfaceVariant;

    return GlassCard(
      borderColor: statusColor.withOpacity(0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChemistFormScreen(existing: chemist),
          ),
        ),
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
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.local_pharmacy_rounded,
                      color: colorScheme.onPrimaryContainer,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chemist.name,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        if (chemist.fullAddress.isNotEmpty)
                          Text(
                            chemist.fullAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        if (chemist.phone.isNotEmpty)
                          Text(
                            'Phone: ${chemist.phone}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(0.13),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      chemist.isActive ? 'Active' : 'Inactive',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),

              // Subscription entitlement is shown separately from business
              // availability. Toggling isActive below never changes it.
              const SizedBox(height: 10),
              _ChemistSubscriptionInfo(chemistId: chemist.docId),

              // Delivery information.
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(
                    chemist.deliveryAvailable
                        ? Icons.delivery_dining_rounded
                        : Icons.store_rounded,
                    size: 15,
                    color: deliveryColor,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      chemist.deliveryAvailable
                          ? 'Delivery · ${chemist.deliveryRadiusKm.toStringAsFixed(0)} km'
                              ' · ₹${chemist.deliveryFee.toStringAsFixed(0)} fee'
                              '${chemist.serviceablePincodes.isNotEmpty ? ' · ${chemist.serviceablePincodes.length} pincodes' : ''}'
                          : 'Pickup only · ${chemist.pincode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: deliveryColor,
                      ),
                    ),
                  ),
                  if (chemist.discountPercent != null &&
                      chemist.discountPercent! > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${chemist.discountPercent!.toStringAsFixed(0)}% off',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),

              // Linked clinics.
              if (chemist.linkedClinicIds.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: chemist.linkedClinicIds.map((id) {
                    final clinicAsync = ref.watch(_clinicNameProvider(id));

                    final label = clinicAsync.maybeWhen(
                      data: (name) => name.isEmpty ? id : name,
                      orElse: () => '…',
                    );

                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: colorScheme.secondary.withOpacity(0.25),
                        ),
                      ),
                      child: Text(
                        label,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSecondaryContainer,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],

              // UPI information.
              if (chemist.upiId.isNotEmpty) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.currency_rupee_rounded,
                      size: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'UPI: ${chemist.upiId}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 10),

              // Actions.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _openLinkUserDialog(context, ref, chemist),
                      icon: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 16,
                      ),
                      label: const Text('Link login'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.primary,
                        side: BorderSide(
                          color: colorScheme.outline,
                        ),
                        minimumSize: const Size.fromHeight(38),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _toggleActive(ref, chemist),
                      icon: Icon(
                        chemist.isActive
                            ? Icons.pause_circle_outline_rounded
                            : Icons.play_circle_outline_rounded,
                        size: 16,
                      ),
                      label: Text(
                        chemist.isActive ? 'Deactivate' : 'Activate',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: chemist.isActive
                            ? colorScheme.tertiary
                            : colorScheme.primary,
                        side: BorderSide(
                          color: chemist.isActive
                              ? colorScheme.tertiary
                              : colorScheme.primary,
                        ),
                        minimumSize: const Size.fromHeight(38),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _toggleActive(WidgetRef ref, ChemistModel chemist) async {
    await FirebaseFirestore.instance
        .collection('chemists')
        .doc(chemist.docId)
        .update({
      'isActive': !chemist.isActive,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _openLinkUserDialog(
    BuildContext context,
    WidgetRef ref,
    ChemistModel chemist,
  ) async {
    final emailCtrl = TextEditingController();
    final colorScheme = Theme.of(context).colorScheme;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Link login to chemist'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the email of an existing user account. That user '
              'will land on the chemist dashboard when they sign in.',
              style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                  ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'User email',
                hintText: 'chemist@example.com',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Link'),
          ),
        ],
      ),
    );

    if (ok != true) {
      emailCtrl.dispose();
      return;
    }

    final email = emailCtrl.text.trim().toLowerCase();
    emailCtrl.dispose();

    if (email.isEmpty || !context.mounted) return;

    final db = FirebaseFirestore.instance;

    try {
      final snapshot = await db
          .collection('users')
          .where('email', isEqualTo: email)
          .limit(1)
          .get();

      if (snapshot.docs.isEmpty) {
        if (context.mounted) {
          _toast(
            context,
            'No user with that email. Create the login first.',
            isError: true,
          );
        }
        return;
      }

      final userRef = snapshot.docs.first.reference;

      await userRef.update({
        'role': 'chemist',
        'linkedChemistDocId': chemist.docId,
        'orgType': 'pharmacy',
        'updatedAt': FieldValue.serverTimestamp(),
      });

      if (context.mounted) {
        _toast(
          context,
          'Linked ${snapshot.docs.first.data()['email']} to ${chemist.name}',
        );
      }
    } catch (error) {
      if (context.mounted) {
        _toast(
          context,
          'Failed: $error',
          isError: true,
        );
      }
    }
  }

  void _toast(
    BuildContext context,
    String message, {
    bool isError = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? colorScheme.onError : colorScheme.onPrimary,
          ),
        ),
        backgroundColor: isError ? colorScheme.error : colorScheme.primary,
      ),
    );
  }
}
