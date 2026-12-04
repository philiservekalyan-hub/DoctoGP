
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/models/chemist_model.dart';
import '../../../core/models/prescription_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/utils/contact_utils.dart';

// -----------------------------------------------------------------
// Providers
// -----------------------------------------------------------------

final _singleOrderProvider = FutureProvider.autoDispose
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

final _singleChemistProvider = FutureProvider.autoDispose
    .family<ChemistModel?, String>((ref, chemistId) async {
  if (chemistId.isEmpty) return null;

  final doc = await FirebaseFirestore.instance
      .collection('chemists')
      .doc(chemistId)
      .get()
      .timeout(const Duration(seconds: 5));

  if (!doc.exists) return null;

  return ChemistModel.fromMap(doc.id, doc.data()!);
});

class PatientOrderTrackingScreen extends ConsumerWidget {
  final String orderId;

  const PatientOrderTrackingScreen({
    super.key,
    required this.orderId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final orderAsync = ref.watch(_singleOrderProvider(orderId));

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
          'Order tracking',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(
              Icons.refresh_rounded,
              color: colors.primary,
            ),
            onPressed: () => ref.invalidate(_singleOrderProvider(orderId)),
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
                'Failed to load order: $e',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
                textAlign: TextAlign.center,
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

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _header(context, order),
                const SizedBox(height: 14),
                _prescriptionCard(context, order),
                const SizedBox(height: 14),
                _chemistContactCard(context, ref, order),
                const SizedBox(height: 14),
                _statusCard(context, ref, order),
                const SizedBox(height: 14),
                _itemsCard(context, order),
                if (order.totalAmount != null) ...[
                  const SizedBox(height: 14),
                  _billCard(context, order),
                ],
                if (order.hasReceipt) ...[
                  const SizedBox(height: 14),
                  _receiptCard(context, order),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Header
  // -----------------------------------------------------------------

  Widget _header(BuildContext context, PrescriptionOrderModel order) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Order #${order.orderNumber}',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Placed ${DateFormat('dd MMM yyyy • hh:mm a').format(order.placedAt)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'From: ${order.chemistName}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Prescription
  // -----------------------------------------------------------------

  Widget _prescriptionCard(
    BuildContext context,
    PrescriptionOrderModel order,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final hasAny = order.doctorLine.trim().isNotEmpty ||
        (order.clinicName ?? '').isNotEmpty ||
        (order.diagnosis ?? '').isNotEmpty ||
        order.prescriptionDate != null;

    if (!hasAny) return const SizedBox.shrink();

    return GlassCard(
      borderColor: colors.secondary.withOpacity(.4),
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
              Text(
                'Prescription',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (order.doctorLine.trim().isNotEmpty) ...[
            _detailLabel(context, 'Prescribed by'),
            const SizedBox(height: 2),
            _detailValue(context, order.doctorLine),
            const SizedBox(height: 8),
          ],
          if ((order.clinicName ?? '').isNotEmpty) ...[
            _detailLabel(context, 'Clinic'),
            const SizedBox(height: 2),
            _detailValue(context, order.clinicName!),
            const SizedBox(height: 8),
          ],
          if (order.prescriptionDate != null) ...[
            _detailLabel(context, 'Date'),
            const SizedBox(height: 2),
            _detailValue(
              context,
              DateFormat('dd MMM yyyy').format(order.prescriptionDate!),
            ),
            const SizedBox(height: 8),
          ],
          if ((order.diagnosis ?? '').trim().isNotEmpty) ...[
            _detailLabel(context, 'Diagnosis / indication'),
            const SizedBox(height: 2),
            _detailValue(context, order.diagnosis!),
            const SizedBox(height: 8),
          ],
          if ((order.rxFreeText ?? '').trim().isNotEmpty) ...[
            _detailLabel(context, 'Doctor\'s notes'),
            const SizedBox(height: 2),
            _detailValue(context, order.rxFreeText!),
          ],
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Chemist contact
  // -----------------------------------------------------------------

  Widget _chemistContactCard(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel order,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final chemistAsync = ref.watch(
      _singleChemistProvider(order.chemistDocId),
    );

    return chemistAsync.when(
      loading: () => GlassCard(
        child: Row(
          children: [
            Icon(
              Icons.local_pharmacy_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 9),
            Text(
              'Contact chemist',
              style: theme.textTheme.titleMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      error: (_, __) => const SizedBox.shrink(),
      data: (chemist) {
        if (chemist == null) return const SizedBox.shrink();

        final hasPhone = chemist.phone.trim().isNotEmpty;

        return GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.local_pharmacy_rounded,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 9),
                  Text(
                    'Contact chemist',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                chemist.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (hasPhone) ...[
                const SizedBox(height: 2),
                Text(
                  chemist.phone,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (chemist.fullAddress.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  chemist.fullAddress,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (hasPhone) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final ok = await callNumber(chemist.phone);

                          if (!ok && context.mounted) {
                            _showSnack(
                              context,
                              'Could not open dialer.',
                              isError: true,
                            );
                          }
                        },
                        icon: const Icon(Icons.phone_rounded, size: 16),
                        label: const Text('Call chemist'),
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
                          final ok = await whatsappNumber(
                            chemist.phone,
                            message:
                                'Hi, this is about order #${order.orderNumber} on STAT.',
                          );

                          if (!ok && context.mounted) {
                            _showSnack(
                              context,
                              'Could not open WhatsApp.',
                              isError: true,
                            );
                          }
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
            ],
          ),
        );
      },
    );
  }

  // -----------------------------------------------------------------
  // Status and payment
  // -----------------------------------------------------------------

  Color _statusColor(
    BuildContext context,
    PrescriptionOrderStatus status,
  ) {
    final colors = Theme.of(context).colorScheme;

    switch (status) {
      case PrescriptionOrderStatus.placed:
        return colors.tertiary;
      case PrescriptionOrderStatus.accepted:
        return colors.secondary;
      case PrescriptionOrderStatus.billed:
        return colors.primary;
      case PrescriptionOrderStatus.paidPendingVerification:
        return colors.tertiary;
      case PrescriptionOrderStatus.paid:
        return colors.primary;
      case PrescriptionOrderStatus.preparing:
      case PrescriptionOrderStatus.outForDelivery:
        return colors.secondary;
      case PrescriptionOrderStatus.delivered:
        return colors.primary;
      case PrescriptionOrderStatus.cancelled:
      case PrescriptionOrderStatus.rejected:
        return colors.error;
      case PrescriptionOrderStatus.unknown:
        return colors.onSurfaceVariant;
    }
  }

  Widget _statusCard(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel order,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(context, order.status);

    final steps = <(String, bool)>[
      ('Order placed', true),
      (
        'Accepted by chemist',
        order.acceptedAt != null ||
            order.status.index >= PrescriptionOrderStatus.billed.index,
      ),
      (
        'Bill generated',
        order.status == PrescriptionOrderStatus.billed ||
            order.status == PrescriptionOrderStatus.paidPendingVerification ||
            order.status == PrescriptionOrderStatus.paid ||
            order.status == PrescriptionOrderStatus.preparing ||
            order.status == PrescriptionOrderStatus.outForDelivery ||
            order.status == PrescriptionOrderStatus.delivered,
      ),
      ('Payment verified', order.paymentVerifiedAt != null),
      ('Preparing', order.preparingAt != null),
      ('Out for delivery', order.outForDeliveryAt != null),
      ('Delivered', order.deliveredAt != null),
    ];

    return GlassCard(
      borderColor: statusColor.withOpacity(.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(.13),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  order.statusLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Spacer(),
              if (order.canPatientPay)
                ElevatedButton.icon(
                  onPressed: () => _openPayDialog(context, ref, order),
                  icon: const Icon(Icons.payments_rounded, size: 18),
                  label: Text(
                    'Pay ₹${order.totalAmount?.toStringAsFixed(0) ?? ''}',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...steps.map(
            (step) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(
                    step.$2
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 16,
                    color: step.$2
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      step.$1,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: step.$2
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Items
  // -----------------------------------------------------------------

  Widget _itemsCard(
    BuildContext context,
    PrescriptionOrderModel order,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Medicines',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...order.items.map(
            (item) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                        Text(
                          [
                            item.dose,
                            item.frequency,
                            item.duration,
                          ].where((s) => s.trim().isNotEmpty).join(' • '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '×${item.quantity}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  if (item.lineTotal != null) ...[
                    const SizedBox(width: 10),
                    Text(
                      '₹${item.lineTotal!.toStringAsFixed(0)}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Bill
  // -----------------------------------------------------------------

  Widget _billCard(
    BuildContext context,
    PrescriptionOrderModel order,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Bill',
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (order.deliveryFee != null)
            _kv(
              context,
              'Delivery fee',
              '₹${order.deliveryFee!.toStringAsFixed(0)}',
            ),
          _kv(
            context,
            'Total',
            '₹${order.totalAmount!.toStringAsFixed(0)}',
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Receipt
  // -----------------------------------------------------------------

  Widget _receiptCard(
    BuildContext context,
    PrescriptionOrderModel order,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      borderColor: colors.primary.withOpacity(.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.receipt_long_rounded,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 9),
              Text(
                'Receipt',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _kv(context, 'Receipt no.', order.receiptNumber!),
          if (order.paidAt != null)
            _kv(
              context,
              'Paid on',
              DateFormat('dd MMM yyyy • hh:mm a').format(order.paidAt!),
            ),
          if (order.paymentReference != null)
            _kv(context, 'UPI reference', order.paymentReference!),
          const SizedBox(height: 8),
          if (order.paymentVerifiedAt != null)
            Row(
              children: [
                Icon(
                  Icons.verified_rounded,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Verified by chemist',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            )
          else
            Row(
              children: [
                Icon(
                  Icons.hourglass_top_rounded,
                  size: 16,
                  color: colors.tertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Awaiting chemist verification',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.tertiary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Reusable text rows
  // -----------------------------------------------------------------

  Widget _detailLabel(BuildContext context, String label) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Text(
      label,
      style: theme.textTheme.bodySmall?.copyWith(
        color: colors.onSurfaceVariant,
      ),
    );
  }

  Widget _detailValue(BuildContext context, String value) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Text(
      value,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: colors.onSurface,
      ),
    );
  }

  Widget _kv(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // UPI payment dialog
  // -----------------------------------------------------------------

  Future<void> _openPayDialog(
    BuildContext context,
    WidgetRef ref,
    PrescriptionOrderModel order,
  ) async {
    if (!context.mounted) return;

    final utrCtrl = TextEditingController();

    try {
      final chemist = await ref.read(
        _singleChemistProvider(order.chemistDocId).future,
      );

      if (!context.mounted) {
        utrCtrl.dispose();
        return;
      }

      if (chemist == null) {
        utrCtrl.dispose();
        _showSnack(
          context,
          'Chemist details not found.',
          isError: true,
        );
        return;
      }

      final upiUri = chemist.upiPaymentUri(
        amount: order.totalAmount ?? 0,
        orderNumber: order.orderNumber,
      );

      final submitted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final theme = Theme.of(dialogContext);
          final colors = theme.colorScheme;

          return AlertDialog(
            backgroundColor: colors.surfaceContainerHigh,
            title: Text(
              'Pay ₹${order.totalAmount?.toStringAsFixed(0) ?? ''}',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tap "Open UPI app" to pay ${chemist.name} directly. '
                    'After paying, paste the transaction reference (UTR) '
                    'below to generate your receipt.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (chemist.upiId.isNotEmpty) ...[
                    Text(
                      'UPI ID',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    SelectableText(
                      chemist.upiId,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: upiUri == null
                          ? null
                          : () async {
                              try {
                                final ok = await launchUrl(
                                  upiUri,
                                  mode: LaunchMode.externalApplication,
                                );

                                if (!ok && dialogContext.mounted) {
                                  _showSnack(
                                    dialogContext,
                                    'Could not open a UPI app. '
                                    'Pay manually via the UPI ID above.',
                                    isWarning: true,
                                  );
                                }
                              } catch (e) {
                                if (dialogContext.mounted) {
                                  _showSnack(
                                    dialogContext,
                                    'Could not open UPI app: $e',
                                    isError: true,
                                  );
                                }
                              }
                            },
                      icon: const Icon(
                        Icons.open_in_new_rounded,
                        size: 16,
                      ),
                      label: const Text('Open UPI app'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.primary,
                        side: BorderSide(color: colors.primary),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: utrCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'UTR / transaction reference',
                      hintText: 'e.g. 1234567890ABCDEF',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () {
                  if (utrCtrl.text.trim().length < 6) return;
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('Generate receipt'),
              ),
            ],
          );
        },
      );

      if (!context.mounted) {
        utrCtrl.dispose();
        return;
      }

      if (submitted != true) {
        Future.delayed(
          const Duration(milliseconds: 500),
          utrCtrl.dispose,
        );
        return;
      }

      final utr = utrCtrl.text.trim();

      // Allow the dialog closing animation to finish before disposal.
      Future.delayed(
        const Duration(milliseconds: 500),
        utrCtrl.dispose,
      );

      final receiptNumber = await ref
          .read(chemistServiceProvider)
          .submitUpiReference(
            orderId: order.docId,
            utr: utr,
          );

      if (!context.mounted) return;

      _showSnack(
        context,
        'Receipt $receiptNumber generated. Chemist will verify shortly.',
      );

      ref.invalidate(_singleOrderProvider(orderId));
    } catch (e) {
      if (!context.mounted) return;

      _showSnack(
        context,
        'Failed to submit: $e',
        isError: true,
      );
    }
  }

  // -----------------------------------------------------------------
  // Snackbars
  // -----------------------------------------------------------------

  void _showSnack(
    BuildContext context,
    String message, {
    bool isError = false,
    bool isWarning = false,
  }) {
    if (!context.mounted) return;

    final colors = Theme.of(context).colorScheme;

    final backgroundColor = isError
        ? colors.error
        : isWarning
            ? colors.tertiary
            : colors.primary;

    final foregroundColor = isError
        ? colors.onError
        : isWarning
            ? colors.onTertiary
            : colors.onPrimary;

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
