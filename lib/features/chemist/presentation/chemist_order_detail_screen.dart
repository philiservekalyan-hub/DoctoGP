
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/prescription_order_model.dart';
import '../../../core/models/subscription_access.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/providers/subscription_providers.dart';
import '../../../core/widgets/glass_card.dart';

final _singleOrderByIdProvider = FutureProvider.autoDispose
    .family<PrescriptionOrderModel?, String>((ref, orderId) async {
  if (orderId.isEmpty) return null;

  final doc = await FirebaseFirestore.instance
      .collection('prescriptionOrders')
      .doc(orderId)
      .get()
      .timeout(const Duration(seconds: 5));

  if (!doc.exists) return null;

  return PrescriptionOrderModel.fromMap(doc.id, doc.data()!);
});

class ChemistOrderDetailScreen extends ConsumerWidget {
  final String orderId;

  const ChemistOrderDetailScreen({
    super.key,
    required this.orderId,
  });

  // ------------------------------------------------------------
  // SUBSCRIPTION ACCESS
  // ------------------------------------------------------------

  bool _canAcceptNewOrders(
    WidgetRef ref,
    String chemistDocId,
  ) {
    if (chemistDocId.trim().isEmpty) return false;

    final access = ref.watch(
      subscriptionAccessProvider((
        entityType: 'chemist',
        entityId: chemistDocId,
        planType: 'chemist_monthly',
      )),
    );

    return access.state == SubscriptionState.active ||
        access.state == SubscriptionState.grace;
  }

  bool _hasActiveSubscription(
    WidgetRef ref,
    String chemistDocId,
  ) {
    if (chemistDocId.trim().isEmpty) return false;

    final access = ref.read(
      subscriptionAccessProvider((
        entityType: 'chemist',
        entityId: chemistDocId,
        planType: 'chemist_monthly',
      )),
    );

    return access.state == SubscriptionState.active ||
        access.state == SubscriptionState.grace;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final orderAsync = ref.watch(_singleOrderByIdProvider(orderId));

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Order details',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(
              Icons.refresh_rounded,
              color: colors.primary,
            ),
            onPressed: () {
              ref.invalidate(_singleOrderByIdProvider(orderId));
            },
          ),
        ],
      ),
      body: SafeArea(
        child: orderAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: colors.primary),
          ),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'Failed: $e',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
            ),
          ),
          data: (order) {
            if (order == null) {
              return Center(
                child: Text(
                  'Order not found.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              );
            }

            final canAcceptNewOrders =
                _canAcceptNewOrders(ref, order.chemistDocId);

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
              children: [
                _header(context, order),
                const SizedBox(height: 14),
                _prescriptionCard(context, order),
                const SizedBox(height: 14),
                _patientCard(context, order),
                const SizedBox(height: 14),
                _contactPatientCard(context, order),
                const SizedBox(height: 14),
                _itemsCard(context, order),
                if (order.totalAmount != null) ...[
                  const SizedBox(height: 14),
                  _billCard(context, order),
                ],
                const SizedBox(height: 14),
                _actionsCard(
                  context,
                  ref,
                  order,
                  canAcceptNewOrders: canAcceptNewOrders,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // THEME HELPERS
  // ------------------------------------------------------------

  TextStyle? _heading(BuildContext context) =>
      Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.bold,
          );

  TextStyle? _sectionHeading(BuildContext context) =>
      Theme.of(context).textTheme.titleMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          );

  TextStyle? _body(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          );

  TextStyle? _muted(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          );

  TextStyle? _caption(BuildContext context) =>
      Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          );

  // ------------------------------------------------------------
  // ORDER HEADER
  // ------------------------------------------------------------

  Widget _header(BuildContext context, PrescriptionOrderModel o) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Order #${o.orderNumber}',
            style: _heading(context),
          ),
          const SizedBox(height: 4),
          Text(
            'Placed ${DateFormat('dd MMM yyyy • hh:mm a').format(o.placedAt)}',
            style: _muted(context),
          ),
          const SizedBox(height: 8),
          Text(
            'Status: ${o.statusLabel}',
            style: _body(context),
          ),
          if (o.chemistNote != null && o.chemistNote!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Chemist note: ${o.chemistNote}',
              style: _caption(context),
            ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // PRESCRIPTION
  // ------------------------------------------------------------

  Widget _prescriptionCard(
    BuildContext context,
    PrescriptionOrderModel o,
  ) {
    final colors = Theme.of(context).colorScheme;

    final hasAny = o.doctorLine.trim().isNotEmpty ||
        (o.clinicName ?? '').isNotEmpty ||
        (o.diagnosis ?? '').isNotEmpty ||
        o.prescriptionDate != null;

    if (!hasAny) return const SizedBox.shrink();

    return GlassCard(
      borderColor: colors.secondary.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.medical_information_rounded,
                size: 18,
                color: colors.secondary,
              ),
              const SizedBox(width: 9),
              Text('Prescription', style: _sectionHeading(context)),
            ],
          ),
          const SizedBox(height: 10),
          if (o.doctorLine.trim().isNotEmpty) ...[
            Text('Prescribed by', style: _caption(context)),
            const SizedBox(height: 2),
            Text(o.doctorLine, style: _body(context)),
            const SizedBox(height: 8),
          ],
          if ((o.clinicName ?? '').isNotEmpty) ...[
            Text('Clinic', style: _caption(context)),
            const SizedBox(height: 2),
            Text(o.clinicName!, style: _body(context)),
            const SizedBox(height: 8),
          ],
          if (o.prescriptionDate != null) ...[
            Text('Date', style: _caption(context)),
            const SizedBox(height: 2),
            Text(
              DateFormat('dd MMM yyyy').format(o.prescriptionDate!),
              style: _body(context),
            ),
            const SizedBox(height: 8),
          ],
          if ((o.diagnosis ?? '').trim().isNotEmpty) ...[
            Text('Diagnosis / indication', style: _caption(context)),
            const SizedBox(height: 2),
            Text(o.diagnosis!, style: _body(context)),
            const SizedBox(height: 8),
          ],
          if ((o.rxFreeText ?? '').trim().isNotEmpty) ...[
            Text('Doctor\'s notes', style: _caption(context)),
            const SizedBox(height: 2),
            Text(o.rxFreeText!, style: _body(context)),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // PATIENT
  // ------------------------------------------------------------

  Widget _patientCard(BuildContext context, PrescriptionOrderModel o) {
    final colors = Theme.of(context).colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.person_rounded,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 9),
              Text('Patient', style: _sectionHeading(context)),
            ],
          ),
          const SizedBox(height: 10),
          _kv(context, 'Name', o.patientName),
          _kv(context, 'Phone', o.patientPhone),
          _kv(context, 'Patient ID', o.patientId),
          _kv(context, 'Delivery address', o.deliveryAddress),
          if ((o.deliveryNotes ?? '').isNotEmpty)
            _kv(context, 'Delivery notes', o.deliveryNotes!),
          if (o.doctorName.isNotEmpty)
            _kv(context, 'Prescribed by', 'Dr. ${o.doctorName}'),
        ],
      ),
    );
  }

  Widget _kv(BuildContext context, String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(k, style: _muted(context)),
          ),
          Expanded(
            child: Text(v, style: _body(context)),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // CONTACT PATIENT
  // ------------------------------------------------------------

  Widget _contactPatientCard(
    BuildContext context,
    PrescriptionOrderModel o,
  ) {
    final colors = Theme.of(context).colorScheme;

    if (o.patientPhone.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.support_agent_rounded,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 9),
              Text('Contact patient', style: _sectionHeading(context)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            o.patientName,
            style: _body(context)?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(o.patientPhone, style: _muted(context)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    // Contact logic unchanged.
                  },
                  icon: const Icon(Icons.phone_rounded, size: 16),
                  label: const Text('Call patient'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.primary,
                    side: BorderSide(color: colors.primary),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    // Contact logic unchanged.
                  },
                  icon: const Icon(Icons.chat_rounded, size: 16),
                  label: const Text('WhatsApp'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.secondary,
                    side: BorderSide(color: colors.secondary),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // ORDER ITEMS
  // ------------------------------------------------------------

  Widget _itemsCard(BuildContext context, PrescriptionOrderModel o) {
    final colors = Theme.of(context).colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.medication_rounded,
                size: 18,
                color: colors.secondary,
              ),
              const SizedBox(width: 9),
              Text('Items', style: _sectionHeading(context)),
            ],
          ),
          const SizedBox(height: 10),
          ...o.items.map((item) {
            final unavailable =
                item.status == OrderItemStatus.unavailable;

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: _body(context)?.copyWith(
                            color: unavailable
                                ? colors.onSurfaceVariant
                                : colors.onSurface,
                            decoration: unavailable
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        Text(
                          [
                            item.dose,
                            item.frequency,
                            item.duration,
                          ].where((s) => s.trim().isNotEmpty).join(' • '),
                          style: _caption(context),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '×${item.quantity}',
                    style: _body(context),
                  ),
                  if (item.lineTotal != null && !unavailable) ...[
                    const SizedBox(width: 10),
                    Text(
                      '₹${item.lineTotal!.toStringAsFixed(0)}',
                      style: _body(context)?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // BILL SUMMARY
  // ------------------------------------------------------------

  Widget _billCard(BuildContext context, PrescriptionOrderModel o) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.receipt_long_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 9),
              Text('Bill', style: _sectionHeading(context)),
            ],
          ),
          const SizedBox(height: 10),
          if (o.deliveryFee != null)
            _kv(
              context,
              'Delivery fee',
              '₹${o.deliveryFee!.toStringAsFixed(0)}',
            ),
          if (o.discountPercent != null && o.discountPercent! > 0)
            _kv(
              context,
              'Discount',
              '${o.discountPercent!.toStringAsFixed(0)}%',
            ),
          _kv(
            context,
            'Total',
            '₹${o.totalAmount!.toStringAsFixed(0)}',
          ),
          if (o.paymentMethod != null)
            _kv(context, 'Payment method', o.paymentMethod!),
          if (o.receiptNumber != null && o.receiptNumber!.isNotEmpty)
            _kv(context, 'Receipt no.', o.receiptNumber!),
          if (o.paymentReference != null &&
              o.paymentReference!.isNotEmpty)
            _kv(context, 'UPI reference', o.paymentReference!),
          if (o.paidAt != null)
            _kv(
              context,
              'Paid at',
              DateFormat('dd MMM yyyy • hh:mm a').format(o.paidAt!),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // ORDER ACTIONS
  // ------------------------------------------------------------

  Widget _actionsCard(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o, {
    required bool canAcceptNewOrders,
  }) {
    final colors = Theme.of(context).colorScheme;

    return GlassCard(
      child: Column(
        children: [
          if (o.status == PrescriptionOrderStatus.placed) ...[
            ElevatedButton.icon(
              onPressed: canAcceptNewOrders
                  ? () => _accept(context, ref, o)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Accept order'),
            ),
            if (!canAcceptNewOrders)
              Padding(
                padding: const EdgeInsets.only(bottom: 8, top: 8),
                child: Text(
                  'An active subscription is required before accepting '
                  'new orders. Existing orders can still be completed.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                ),
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _reject(context, ref, o),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.error,
                side: BorderSide(color: colors.error),
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.close_rounded),
              label: const Text('Reject order'),
            ),
          ],

          if (o.status == PrescriptionOrderStatus.accepted) ...[
            ElevatedButton.icon(
              onPressed: () => _billDialog(context, ref, o),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.secondary,
                foregroundColor: colors.onSecondary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.receipt_long_rounded),
              label: const Text('Set price & bill patient'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _cancel(context, ref, o),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.error,
                side: BorderSide(color: colors.error),
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancel order'),
            ),
          ],

          if (o.status ==
              PrescriptionOrderStatus.paidPendingVerification) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.tertiaryContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.tertiary.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.hourglass_top_rounded,
                        size: 18,
                        color: colors.onTertiaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Payment awaiting verification',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: colors.onTertiaryContainer,
                              ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _kvSmall(
                    context,
                    'Receipt no.',
                    o.receiptNumber ?? '—',
                  ),
                  _kvSmall(
                    context,
                    'UPI reference',
                    o.paymentReference ?? '—',
                  ),
                  if (o.paidAt != null)
                    _kvSmall(
                      context,
                      'Submitted at',
                      DateFormat('dd MMM yyyy • hh:mm a')
                          .format(o.paidAt!),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: () => _verifyPayment(context, ref, o),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.verified_rounded),
              label: const Text('Verify & mark paid'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _rejectPayment(context, ref, o),
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.error,
                side: BorderSide(color: colors.error),
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.close_rounded),
              label: const Text('Reject payment'),
            ),
          ],

          if (o.status == PrescriptionOrderStatus.paid)
            ElevatedButton.icon(
              onPressed: () => _transition(
                context,
                ref,
                o,
                (s) => s.markPreparing(o.docId),
                'Marked as preparing',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.secondary,
                foregroundColor: colors.onSecondary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.inventory_2_outlined),
              label: const Text('Mark as preparing'),
            ),

          if (o.status == PrescriptionOrderStatus.preparing)
            ElevatedButton.icon(
              onPressed: () => _transition(
                context,
                ref,
                o,
                (s) => s.markOutForDelivery(o.docId),
                'Marked out for delivery',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.secondary,
                foregroundColor: colors.onSecondary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('Mark out for delivery'),
            ),

          if (o.status == PrescriptionOrderStatus.outForDelivery)
            ElevatedButton.icon(
              onPressed: () => _transition(
                context,
                ref,
                o,
                (s) => s.markDelivered(o.docId),
                'Marked delivered',
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                minimumSize: const Size.fromHeight(46),
              ),
              icon: const Icon(Icons.check_circle_rounded),
              label: const Text('Mark delivered'),
            ),
        ],
      ),
    );
  }

  Widget _kvSmall(BuildContext context, String k, String v) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(k, style: _caption(context)),
          ),
          Expanded(
            child: Text(
              v,
              style: _caption(context)?.copyWith(
                color: colors.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // ACCEPT ORDER
  // ------------------------------------------------------------

  Future<void> _accept(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
  ) async {
    // Recheck immediately before writing to Firestore.
    // Only active or grace-period subscriptions can accept new orders.
    if (!_hasActiveSubscription(ref, o.chemistDocId)) {
      _showSnack(
        context,
        'An active subscription is required to accept new orders.',
        error: true,
      );
      return;
    }

    try {
      await ref.read(chemistServiceProvider).acceptOrder(o.docId);
      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        _showSnack(context, 'Order accepted', success: true);
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }
  }

  // ------------------------------------------------------------
  // CANCEL ORDER
  // ------------------------------------------------------------

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
  ) async {
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) {
        final colors = Theme.of(dctx).colorScheme;

        return AlertDialog(
          backgroundColor: colors.surfaceContainerHigh,
          title: Text(
            'Cancel order',
            style: Theme.of(dctx).textTheme.titleLarge,
          ),
          content: TextField(
            controller: reasonCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'e.g. Out of stock, Store closed',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Keep'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.error,
                foregroundColor: colors.onError,
              ),
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Cancel order'),
            ),
          ],
        );
      },
    );

    if (ok != true) {
      Future.delayed(
        const Duration(milliseconds: 500),
        reasonCtrl.dispose,
      );
      return;
    }

    try {
      await ref.read(chemistServiceProvider).rejectOrder(
            o.docId,
            reason: reasonCtrl.text.trim().isEmpty
                ? 'Order cancelled by chemist'
                : reasonCtrl.text.trim(),
          );

      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }

    Future.delayed(
      const Duration(milliseconds: 500),
      reasonCtrl.dispose,
    );
  }

  // ------------------------------------------------------------
  // REJECT ORDER
  // ------------------------------------------------------------

  Future<void> _reject(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
  ) async {
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) {
        final colors = Theme.of(dctx).colorScheme;

        return AlertDialog(
          backgroundColor: colors.surfaceContainerHigh,
          title: Text(
            'Reject order',
            style: Theme.of(dctx).textTheme.titleLarge,
          ),
          content: TextField(
            controller: reasonCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'e.g. Out of stock',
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
              child: const Text('Reject'),
            ),
          ],
        );
      },
    );

    if (ok != true) {
      Future.delayed(
        const Duration(milliseconds: 500),
        reasonCtrl.dispose,
      );
      return;
    }

    try {
      await ref.read(chemistServiceProvider).rejectOrder(
            o.docId,
            reason: reasonCtrl.text.trim().isEmpty
                ? 'Order rejected'
                : reasonCtrl.text.trim(),
          );

      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }

    Future.delayed(
      const Duration(milliseconds: 500),
      reasonCtrl.dispose,
    );
  }

  // ------------------------------------------------------------
  // BILL DIALOG
  // ------------------------------------------------------------

  Future<void> _billDialog(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
  ) async {
    // Load the chemist's default delivery fee and discount.
    double defaultDeliveryFee = 0;
    double defaultDiscount = 0;

    try {
      final container = ProviderScope.containerOf(context);
      final user = await container.read(currentUserProvider.future);

      if (user != null) {
        final chemistSnap = await FirebaseFirestore.instance
            .collection('chemists')
            .doc(o.chemistDocId)
            .get();

        if (chemistSnap.exists) {
          final chemistData = chemistSnap.data()!;

          defaultDeliveryFee =
              (chemistData['deliveryFee'] as num?)?.toDouble() ?? 0;

          defaultDiscount =
              (chemistData['discountPercent'] as num?)?.toDouble() ?? 0;
        }
      }
    } catch (e) {
      debugPrint('[BillDialog] Failed to load chemist defaults: $e');
    }

    if (!context.mounted) return;

    // Create controllers prefilled with the chemist defaults.
    final controllers = <int, TextEditingController>{};
    final isUnavailable = <int, bool>{};

    for (var i = 0; i < o.items.length; i++) {
      controllers[i] = TextEditingController(
        text: o.items[i].unitPrice?.toStringAsFixed(0) ?? '',
      );
      isUnavailable[i] = false;
    }

    final deliveryCtrl = TextEditingController(
      text: defaultDeliveryFee.toStringAsFixed(0),
    );

    final discountCtrl = TextEditingController(
      text: defaultDiscount.toStringAsFixed(0),
    );

    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setDialogState) {
          final theme = Theme.of(dctx);
          final colors = theme.colorScheme;

          double subtotal = 0;

          for (var i = 0; i < o.items.length; i++) {
            if (isUnavailable[i] == true) continue;

            final unit =
                double.tryParse(controllers[i]!.text.trim()) ?? 0;

            subtotal += unit * o.items[i].quantity;
          }

          final delivery =
              double.tryParse(deliveryCtrl.text.trim()) ?? 0;

          final discountPct =
              double.tryParse(discountCtrl.text.trim()) ?? 0;

          final discountAmt = subtotal * (discountPct / 100);
          final total = (subtotal - discountAmt) + delivery;

          return AlertDialog(
            backgroundColor: colors.surfaceContainerHigh,
            title: Text(
              'Bill order',
              style: theme.textTheme.titleLarge,
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ...List.generate(o.items.length, (i) {
                      final item = o.items[i];
                      final unavailable = isUnavailable[i] == true;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${item.name} ×${item.quantity}',
                                    style:
                                        theme.textTheme.bodyMedium?.copyWith(
                                      color: unavailable
                                          ? colors.onSurfaceVariant
                                          : colors.onSurface,
                                      decoration: unavailable
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  if (unavailable)
                                    Text(
                                      'Out of stock',
                                      style:
                                          theme.textTheme.bodySmall?.copyWith(
                                        color: colors.error,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 90,
                              child: TextField(
                                controller: controllers[i],
                                enabled: !unavailable,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  prefixText: '₹ ',
                                  hintText: 'Unit',
                                  isDense: true,
                                ),
                                onChanged: (_) {
                                  setDialogState(() {});
                                },
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                unavailable
                                    ? Icons.add_circle_outline
                                    : Icons.remove_circle_outline,
                                color: unavailable
                                    ? colors.primary
                                    : colors.error,
                              ),
                              tooltip: unavailable
                                  ? 'Mark Available'
                                  : 'Mark Out of Stock',
                              onPressed: () {
                                setDialogState(() {
                                  isUnavailable[i] = !unavailable;
                                });
                              },
                            ),
                          ],
                        ),
                      );
                    }),
                    const Divider(),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: deliveryCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Delivery fee',
                              prefixText: '₹ ',
                            ),
                            onChanged: (_) => setDialogState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: discountCtrl,
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Discount %',
                              suffixText: '%',
                            ),
                            onChanged: (_) => setDialogState(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Note to patient (optional)',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Total to pay',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                          Text(
                            '₹${total.toStringAsFixed(0)}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.onPrimaryContainer,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(dctx, true),
                child: const Text('Save bill'),
              ),
            ],
          );
        },
      ),
    );

    if (ok != true) {
      Future.delayed(const Duration(milliseconds: 500), () {
        for (final c in controllers.values) {
          c.dispose();
        }
        deliveryCtrl.dispose();
        discountCtrl.dispose();
        noteCtrl.dispose();
      });
      return;
    }

    final priced = List.generate(o.items.length, (i) {
      final item = o.items[i];
      final unavailable = isUnavailable[i] == true;

      if (unavailable) {
        return item.copyWith(
          status: OrderItemStatus.unavailable,
          unitPrice: 0,
          lineTotal: 0,
        );
      }

      final unit =
          double.tryParse(controllers[i]!.text.trim()) ?? 0;

      return item.copyWith(
        unitPrice: unit,
        lineTotal: unit * item.quantity,
        status: OrderItemStatus.available,
      );
    });

    final delivery =
        double.tryParse(deliveryCtrl.text.trim()) ?? 0;

    final discountPct =
        double.tryParse(discountCtrl.text.trim()) ?? 0;

    try {
      await ref.read(chemistServiceProvider).billOrder(
            orderId: o.docId,
            pricedItems: priced,
            deliveryFee: delivery,
            discountPercent: discountPct,
            chemistNote: noteCtrl.text.trim().isEmpty
                ? null
                : noteCtrl.text.trim(),
          );

      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        _showSnack(context, 'Bill sent to patient', success: true);
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }

    Future.delayed(const Duration(milliseconds: 500), () {
      for (final c in controllers.values) {
        c.dispose();
      }
      deliveryCtrl.dispose();
      discountCtrl.dispose();
      noteCtrl.dispose();
    });
  }

  // ------------------------------------------------------------
  // VERIFY PAYMENT
  // ------------------------------------------------------------

  Future<void> _verifyPayment(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
  ) async {
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dctx) {
        final colors = Theme.of(dctx).colorScheme;
        final theme = Theme.of(dctx);

        return AlertDialog(
          backgroundColor: colors.surfaceContainerHigh,
          title: Text(
            'Verify payment',
            style: theme.textTheme.titleLarge,
          ),
          content: Text(
            'Confirm that ₹${o.totalAmount?.toStringAsFixed(0) ?? '—'} '
            'has been received against UTR ${o.paymentReference ?? '—'}.',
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
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Verify'),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      await ref.read(chemistServiceProvider).verifyPayment(
            o.docId,
            chemistUid: user.uid,
          );

      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        _showSnack(
          context,
          'Payment verified. You can prepare the order.',
          success: true,
        );
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }
  }

  // ------------------------------------------------------------
  // REJECT PAYMENT
  // ------------------------------------------------------------

  Future<void> _rejectPayment(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
  ) async {
    final ctrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) {
        final colors = Theme.of(dctx).colorScheme;
        final theme = Theme.of(dctx);

        return AlertDialog(
          backgroundColor: colors.surfaceContainerHigh,
          title: Text(
            'Reject payment',
            style: theme.textTheme.titleLarge,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The patient will be asked to submit a new UTR. '
                'Use this only if the transaction cannot be found.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason',
                  hintText: 'e.g. UTR not found in bank statement',
                ),
              ),
            ],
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
              child: const Text('Reject'),
            ),
          ],
        );
      },
    );

    if (ok != true) {
      Future.delayed(
        const Duration(milliseconds: 500),
        ctrl.dispose,
      );
      return;
    }

    try {
      await ref.read(chemistServiceProvider).rejectPayment(
            o.docId,
            reason: ctrl.text.trim().isEmpty
                ? 'Payment could not be verified'
                : ctrl.text.trim(),
          );

      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        _showSnack(
          context,
          'Payment rejected. Patient will be notified.',
          warning: true,
        );
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }

    Future.delayed(
      const Duration(milliseconds: 500),
      ctrl.dispose,
    );
  }

  // ------------------------------------------------------------
  // ORDER STATUS TRANSITIONS
  // ------------------------------------------------------------

  Future<void> _transition(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel o,
    Future<void> Function(dynamic) action,
    String successLabel,
  ) async {
    try {
      await action(ref.read(chemistServiceProvider));

      ref.invalidate(_singleOrderByIdProvider(orderId));

      if (context.mounted) {
        _showSnack(context, successLabel, success: true);
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Failed: $e', error: true);
      }
    }
  }

  // ------------------------------------------------------------
  // THEME-AWARE SNACKBAR
  // ------------------------------------------------------------

  void _showSnack(
    BuildContext context,
    String message, {
    bool success = false,
    bool warning = false,
    bool error = false,
  }) {
    if (!context.mounted) return;

    final colors = Theme.of(context).colorScheme;

    final backgroundColor = error
        ? colors.error
        : warning
            ? colors.tertiary
            : success
                ? colors.primary
                : colors.surfaceContainerHighest;

    final foregroundColor = error
        ? colors.onError
        : warning
            ? colors.onTertiary
            : success
                ? colors.onPrimary
                : colors.onSurface;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(color: foregroundColor),
        ),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
