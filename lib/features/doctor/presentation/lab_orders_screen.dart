
// lib/features/doctor/presentation/lab_orders_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import 'lab_order_create_screen.dart';
import 'lab_order_history_screen.dart';

final doctorLabOrdersProvider =
    StreamProvider.autoDispose<List<LabOrderModel>>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  if (user == null) return const Stream.empty();

  return ref
      .read(labServiceProvider)
      .watchDoctorOrders(doctorDocId: user.uid);
});

class LabOrdersScreen extends ConsumerWidget {
  const LabOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(doctorLabOrdersProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Lab orders'),
        actions: [
          IconButton(
            tooltip: 'New order',
            onPressed: () => _openCreate(context),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: async.when(
        loading: () => Center(
          child: CircularProgressIndicator(
            color: colors.primary,
          ),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '$e',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                  ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (orders) {
          if (orders.isEmpty) {
            return Column(
              children: [
                const Expanded(
                  child: EmptyState(
                    icon: Icons.science_outlined,
                    title: 'No lab orders yet',
                    subtitle:
                        'Orders you create will appear here with live status.',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _openCreate(context),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Create first order'),
                    ),
                  ),
                ),
              ],
            );
          }

          return RefreshIndicator(
            color: colors.primary,
            onRefresh: () async {
              ref.invalidate(doctorLabOrdersProvider);
            },
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _OrderRow(order: orders[i]),
            ),
          );
        },
      ),
    );
  }

  void _openCreate(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const LabOrderCreateScreen(),
      ),
    );
  }
}

class _OrderRow extends ConsumerWidget {
  final LabOrderModel order;

  const _OrderRow({required this.order});

  Color _statusColor(ColorScheme colors) {
    switch (order.status) {
      case LabOrderStatus.ordered:
      case LabOrderStatus.unknown:
        return colors.onSurfaceVariant;

      case LabOrderStatus.accepted:
      case LabOrderStatus.sampleCollected:
        return colors.primary;

      case LabOrderStatus.processing:
        return colors.secondary;

      case LabOrderStatus.ready:
      case LabOrderStatus.delivered:
        return colors.tertiary;

      case LabOrderStatus.cancelled:
      case LabOrderStatus.noShow:
        return colors.error;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;
    final statusColor = _statusColor(colors);

    return GlassCard(
      borderColor: statusColor.withOpacity(0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LabOrderHistoryScreen(
              patientDocId: order.patientDocId,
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
                  color: statusColor.withOpacity(0.13),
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
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${order.patientName} • ${order.labName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (order.orderedAt != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        DateFormat('EEE, dd MMM • hh:mm a')
                            .format(order.orderedAt!),
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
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
                  style: textTheme.bodySmall?.copyWith(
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
