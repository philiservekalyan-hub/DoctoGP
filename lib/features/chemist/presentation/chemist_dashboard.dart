
// lib/features/chemist/screens/chemist_dashboard.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/prescription_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import '../../subscription/widgets/subscription_card.dart';
import 'chemist_order_detail_screen.dart';

/// Retrieves the linked chemist document ID from:
/// users/{uid}.linkedChemistDocId
final currentChemistDocIdProvider =
    FutureProvider.autoDispose<String?>((ref) async {
  debugPrint('[CHEMIST] Loading current user...');

  final user = await ref
      .watch(currentUserProvider.future)
      .timeout(const Duration(seconds: 15));

  if (user == null) {
    debugPrint('[CHEMIST] No authenticated user found.');
    return null;
  }

  debugPrint('[CHEMIST] Current UID: ${user.uid}');

  final doc = await FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .get()
      .timeout(const Duration(seconds: 15));

  if (!doc.exists) {
    debugPrint('[CHEMIST] User document does not exist.');
    return null;
  }

  final raw = doc.data()?['linkedChemistDocId'] ?? '';
  final clean = raw.toString().replaceAll('"', '').trim();

  debugPrint('[CHEMIST] Linked chemist ID: $clean');

  if (clean.isEmpty) {
    debugPrint('[CHEMIST] No linkedChemistDocId found.');
    return null;
  }

  return clean;
});

// ───────────────────────────────────────────────────────────────────
// Orders provider
// ───────────────────────────────────────────────────────────────────

final chemistOrdersProvider = StreamProvider.autoDispose
    .family<List<PrescriptionOrderModel>, String>(
  (ref, chemistDocId) {
    return ref
        .watch(chemistServiceProvider)
        .watchChemistOrders(chemistDocId);
  },
);

// ───────────────────────────────────────────────────────────────────
// Dashboard
// ───────────────────────────────────────────────────────────────────

class ChemistDashboard extends ConsumerStatefulWidget {
  const ChemistDashboard({super.key});

  @override
  ConsumerState<ChemistDashboard> createState() =>
      _ChemistDashboardState();
}

class _ChemistDashboardState extends ConsumerState<ChemistDashboard>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  String _filter = 'new';

  @override
  void initState() {
    super.initState();

    _tabCtrl = TabController(length: 3, vsync: this);
    _tabCtrl.addListener(_handleTabChange);
  }

  void _handleTabChange() {
    if (_tabCtrl.indexIsChanging) return;

    final newFilter = ['new', 'active', 'history'][_tabCtrl.index];

    if (_filter != newFilter && mounted) {
      setState(() {
        _filter = newFilter;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.removeListener(_handleTabChange);
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshOrders(String chemistDocId) async {
    debugPrint('[CHEMIST] Refreshing orders...');

    ref.invalidate(chemistOrdersProvider(chemistDocId));

    try {
      await ref
          .read(chemistOrdersProvider(chemistDocId).future)
          .timeout(const Duration(seconds: 25));

      debugPrint('[CHEMIST] Orders refresh completed.');
    } catch (e) {
      debugPrint('[CHEMIST] Refresh failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final chemistDocIdAsync = ref.watch(currentChemistDocIdProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Chemist orders'),
      body: SafeArea(
        child: Column(
          children: [
            // ── Tabs ─────────────────────────────────────────────
            Container(
              color: colors.surfaceContainerLow,
              child: TabBar(
                controller: _tabCtrl,
                indicatorColor: colors.primary,
                labelColor: colors.primary,
                unselectedLabelColor: colors.onSurfaceVariant,
                tabs: const [
                  Tab(text: 'New'),
                  Tab(text: 'Active'),
                  Tab(text: 'History'),
                ],
              ),
            ),

            // ── Dashboard content ────────────────────────────────
            Expanded(
              child: chemistDocIdAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(
                    color: colors.primary,
                  ),
                ),
                error: (e, stack) => _ErrorView(
                  message: 'Unable to load chemist account: $e',
                  onRetry: () {
                    ref.invalidate(currentChemistDocIdProvider);
                  },
                ),
                data: (chemistDocId) {
                  if (chemistDocId == null) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'No chemist linked to this account. '
                          'Ask your administrator to link your login '
                          'to a chemist record.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }

                  final ordersAsync = ref.watch(
                    chemistOrdersProvider(chemistDocId),
                  );

                  return Column(
                    children: [
                      // Canonical subscription for this chemist.
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          4,
                        ),
                        child: SubscriptionCard(
                          entityType: 'chemist',
                          entityIdOverride: chemistDocId,
                          productLabel: 'Chemist',
                        ),
                      ),

                      Expanded(
                        child: ordersAsync.when(
                          loading: () => Center(
                            child: CircularProgressIndicator(
                              color: colors.primary,
                            ),
                          ),
                          error: (e, stack) => _ErrorView(
                            message: 'Unable to load orders: $e',
                            onRetry: () {
                              ref.invalidate(
                                chemistOrdersProvider(chemistDocId),
                              );
                            },
                          ),
                          data: (orders) {
                            final filtered = _filterOrders(orders);

                            if (filtered.isEmpty) {
                              return RefreshIndicator(
                                color: colors.primary,
                                onRefresh: () =>
                                    _refreshOrders(chemistDocId),
                                child: ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    SizedBox(
                                      height:
                                          MediaQuery.of(context).size.height *
                                              0.25,
                                      child: Center(
                                        child: Text(
                                          'No $_filter orders.',
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            color:
                                                colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }

                            return RefreshIndicator(
                              color: colors.primary,
                              onRefresh: () =>
                                  _refreshOrders(chemistDocId),
                              child: ListView.separated(
                                physics:
                                    const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(16),
                                itemCount: filtered.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, i) {
                                  return _OrderCard(
                                    order: filtered[i],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Separates orders into New, Active and History.
  List<PrescriptionOrderModel> _filterOrders(
    List<PrescriptionOrderModel> orders,
  ) {
    return orders.where((order) {
      switch (_filter) {
        case 'new':
          return order.status == PrescriptionOrderStatus.placed;

        case 'active':
          return order.status == PrescriptionOrderStatus.accepted ||
              order.status == PrescriptionOrderStatus.billed ||
              order.status ==
                  PrescriptionOrderStatus.paidPendingVerification ||
              order.status == PrescriptionOrderStatus.paid ||
              order.status == PrescriptionOrderStatus.preparing ||
              order.status ==
                  PrescriptionOrderStatus.outForDelivery;

        case 'history':
          return order.status == PrescriptionOrderStatus.delivered ||
              order.status == PrescriptionOrderStatus.cancelled ||
              order.status == PrescriptionOrderStatus.rejected;

        default:
          return false;
      }
    }).toList();
  }
}

// ───────────────────────────────────────────────────────────────────
// Error view
// ───────────────────────────────────────────────────────────────────

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              color: colors.error,
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────────────────────────────────────────────────
// Order card
// ───────────────────────────────────────────────────────────────────

class _OrderCard extends StatelessWidget {
  final PrescriptionOrderModel order;

  const _OrderCard({
    required this.order,
  });

  Color _statusColor(ColorScheme colors) {
    switch (order.status) {
      case PrescriptionOrderStatus.placed:
        return colors.tertiary;

      case PrescriptionOrderStatus.accepted:
        return colors.primary;

      case PrescriptionOrderStatus.billed:
        return colors.secondary;

      case PrescriptionOrderStatus.paidPendingVerification:
        return colors.tertiary;

      case PrescriptionOrderStatus.paid:
      case PrescriptionOrderStatus.delivered:
        return colors.primary;

      case PrescriptionOrderStatus.preparing:
      case PrescriptionOrderStatus.outForDelivery:
        return colors.secondary;

      case PrescriptionOrderStatus.cancelled:
      case PrescriptionOrderStatus.rejected:
        return colors.error;

      case PrescriptionOrderStatus.unknown:
        return colors.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);

    return GlassCard(
      borderColor: statusColor.withValues(alpha: 0.4),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ChemistOrderDetailScreen(
                orderId: order.docId,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      order.statusLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '#${order.orderNumber}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                order.patientName,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${order.patientPhone} • ${order.items.length} item'
                '${order.items.length == 1 ? '' : 's'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                DateFormat('dd MMM, hh:mm a').format(order.placedAt),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (order.totalAmount != null) ...[
                const SizedBox(height: 6),
                Text(
                  '₹${order.totalAmount!.toStringAsFixed(0)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
