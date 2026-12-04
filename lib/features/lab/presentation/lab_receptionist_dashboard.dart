// lib/features/lab/presentation/lab_receptionist_dashboard.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/theme_provider.dart';
import '../../../app/router.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/models/subscription_access.dart';
import '../../../core/models/subscription_models.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/providers/subscription_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../shared/widgets/role_badge.dart';
import '../../subscription/widgets/subscription_banner.dart';
import '../../subscription/widgets/subscription_card.dart';
import '../../subscription/widgets/subscription_gate.dart'
    show InactiveEntityCard;
import 'lab_order_detail_screen.dart';
import 'lab_walkin_order_screen.dart';
import 'sample_label_preview.dart';

extension _LabReceptionTheme on BuildContext {
  ColorScheme get labColors => Theme.of(this).colorScheme;

  TextTheme get labText => Theme.of(this).textTheme;

  Color get labSuccess => labColors.tertiary;
  Color get labWarning => labColors.tertiary;
  Color get labInfo => labColors.secondary;
  Color get labAccent => labColors.primary;
  Color get labMuted => labColors.onSurfaceVariant;
}

// -----------------------------------------------------------------
// Data providers
// -----------------------------------------------------------------
final labReceptionOrdersProvider =
    StreamProvider.autoDispose<List<LabOrderModel>>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  final labClinicId = user?.clinicId;
  if (labClinicId == null || labClinicId.isEmpty) {
    return const Stream.empty();
  }
  return ref.read(labServiceProvider).watchLabOrders(
        labClinicId: labClinicId,
      );
});

final labReceptionOrdersForDayProvider =
    Provider.family<List<LabOrderModel>, DateTime?>((ref, day) {
  final async = ref.watch(labReceptionOrdersProvider);
  final all = async.valueOrNull ?? const <LabOrderModel>[];
  if (day == null) return all;
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  return all
      .where((o) {
        final t = o.orderedAt;
        if (t == null) return false;
        return !t.isBefore(start) && t.isBefore(end);
      })
      .toList();
});

// -----------------------------------------------------------------
// Dashboard
// -----------------------------------------------------------------
class LabReceptionistDashboard extends ConsumerStatefulWidget {
  const LabReceptionistDashboard({super.key});

  @override
  ConsumerState<LabReceptionistDashboard> createState() =>
      _LabReceptionistDashboardState();
}

class _LabReceptionistDashboardState
    extends ConsumerState<LabReceptionistDashboard> {
  final _searchCtrl = TextEditingController();
  DateTime? _dayFilter = DateTime.now();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

 @override
Widget build(BuildContext context) {
  final userAsync = ref.watch(currentUserProvider);
  final labClinicId = userAsync.valueOrNull?.clinicId ?? '';
  final theme = Theme.of(context);
  final colors = theme.colorScheme;

  return Scaffold(
    backgroundColor: colors.surface,
    appBar: AppBar(
      backgroundColor: colors.surface,
      elevation: 0,
      title: Text('Lab reception', style: theme.textTheme.titleLarge),
      actions: [
        // Keep the primary action visible
        Consumer(builder: (context, ref, _) {
          if (labClinicId.isEmpty) {
            return IconButton(
              tooltip: 'No lab linked',
              onPressed: null,
              icon: Icon(Icons.add_circle_outline_rounded,
                  color: context.labMuted),
            );
          }
          final access = ref.watch(subscriptionAccessProvider((
            entityType: 'lab',
            entityId: labClinicId,
            planType: 'lab_monthly',
          )));
          final blocked =
              !access.allows(SubscriptionFeature.createLabOrder);
          return IconButton(
            tooltip: blocked
                ? 'Renew subscription to create new orders'
                : 'New walk-in order',
            onPressed: () => _openNewWalkin(context),
            icon: Icon(
              blocked
                  ? Icons.lock_outline_rounded
                  : Icons.add_circle_outline_rounded,
              color: blocked ? context.labWarning : context.labAccent,
            ),
          );
        }),

        // Theme toggle — inline, mirrors the one in ClinicAppBar
        IconButton(
          tooltip: theme.brightness == Brightness.dark
              ? 'Switch to light'
              : 'Switch to dark',
          icon: Icon(
            theme.brightness == Brightness.dark
                ? Icons.light_mode_rounded
                : Icons.dark_mode_rounded,
            color: colors.onSurface,
            size: 20,
          ),
          onPressed: () {
            ref.read(themeModeProvider.notifier).toggle();
          },
        ),

        // Overflow for less-frequent actions
        PopupMenuButton<String>(
          icon: Icon(Icons.more_vert_rounded,
              color: context.labMuted, size: 20),
          color: colors.surface,
          onSelected: (value) {
            switch (value) {
              case 'refresh':
                ref.invalidate(labReceptionOrdersProvider);
                break;
              case 'logout':
                _confirmLogout(context);
                break;
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'refresh',
              child: Row(children: [
                Icon(Icons.refresh_rounded,
                    color: context.labMuted, size: 18),
                const SizedBox(width: 12),
                const Text('Refresh'),
              ]),
            ),
            PopupMenuItem(
              value: 'logout',
              child: Row(children: [
                Icon(Icons.logout_rounded,
                    color: context.labColors.error, size: 18),
                const SizedBox(width: 12),
                Text('Logout',
                    style: TextStyle(color: context.labColors.error)),
              ]),
            ),
          ],
        ),
      ],
    ),
    body: SafeArea(
      child: userAsync.when(
        loading: () => Center(
            child:
                CircularProgressIndicator(color: context.labColors.primary)),
        error: (e, _) => Center(child: Text('$e')),
        data: (user) {
          final labClinicId = user?.clinicId;
          if (labClinicId == null || labClinicId.isEmpty) {
            return const EmptyState(
              icon: Icons.science_outlined,
              title: 'No lab linked',
              subtitle:
                  'Your account is not yet linked to a lab. Contact your lab owner.',
            );
          }
          final ordersAsync = ref.watch(labReceptionOrdersProvider);

          return RefreshIndicator(
            color: context.labColors.primary,
            onRefresh: () async {
              ref.invalidate(labReceptionOrdersProvider);
            },
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Lab renewal reminder for receptionists ──
                  const _OwnerRenewReminder(
                    entityType: 'lab',
                    planType: 'lab_monthly',
                  ),

                  // ── Subscription banner ──
                  SubscriptionBanner(
                    entityType: 'lab',
                    entityId: labClinicId,
                    planType: 'lab_monthly',
                    onRenew: () => _openCheckout(context, labClinicId),
                  ),
                  _header(context, user?.name ?? 'Lab reception'),
                  const SizedBox(height: 20),
                  _searchBar(context),
                  const SizedBox(height: 20),
                  _needsAttention(context, ordersAsync),
                  const SizedBox(height: 24),
                  const SectionHeader(title: 'Today at a glance'),
                  _glanceGrid(ordersAsync),
                  const SizedBox(height: 24),
                  _daySwitcher(),
                  const SizedBox(height: 8),
                  _ordersByStage(context, ordersAsync),
                  const SizedBox(height: 40),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

  // -------------------------------------------------------------
  // Subscription helpers
  // -------------------------------------------------------------

  void _openCheckout(BuildContext context, String labClinicId) {
    context.push(
      '/subscription/checkout'
      '?entityType=lab&entityId=$labClinicId&planType=lab_monthly',
    );
  }

  Future<void> _openNewWalkin(BuildContext context) async {
    final user = ref.read(currentUserProvider).valueOrNull;
    final labClinicId = user?.clinicId ?? '';

    if (labClinicId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('No lab linked to your account.'),
          backgroundColor: context.labColors.error,
        ),
      );
      return;
    }

    // Gate: block if subscription doesn't allow new orders.
    final access = ref.read(subscriptionAccessProvider((
      entityType: 'lab',
      entityId: labClinicId,
      planType: 'lab_monthly',
    )));
    if (!access.allows(SubscriptionFeature.createLabOrder)) {
      await _showNewOrderUpgradeDialog(context, labClinicId);
      return;
    }

    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const LabWalkinOrderScreen(),
      ),
    );
    if (created == true) {
      ref.invalidate(labReceptionOrdersProvider);
    }
  }

  Future<void> _showNewOrderUpgradeDialog(
      BuildContext context, String labClinicId) async {
    // Read the caller's role so we can tailor the message.
    final userSnap = await FirebaseFirestore.instance
        .collection('users')
        .doc(FirebaseAuth.instance.currentUser?.uid ?? '')
        .get();
    final role = (userSnap.data()?['role'] ?? '').toString();
    final canSelfRenew = role == 'owner' || role == 'admin';

    if (!context.mounted) return;

    final renew = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.labColors.surface,
        title: Row(children: [
          Icon(Icons.lock_outline_rounded, color: context.labWarning),
          const SizedBox(width: 10),
          Expanded(
            child: Text('Subscription inactive',
                style: Theme.of(context).textTheme.titleLarge),
          ),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Creating new walk-in lab orders requires an active '
              'subscription.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Text(
              'Your existing orders remain fully accessible — you can '
              'process samples, release reports, collect fees, and search '
              'any patient.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: context.labMuted),
            ),
            const SizedBox(height: 10),
            if (canSelfRenew)
              Text(
                'Renew to resume new order creation, analytics, and bulk '
                'exports.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: context.labInfo),
              )
            else
              Text(
                'Please ask the lab owner to renew the subscription from '
                'their dashboard. Only the owner can complete the payment.',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: context.labInfo),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Not now'),
          ),
          if (canSelfRenew)
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Renew now'),
            ),
        ],
      ),
    );

    if (renew == true && context.mounted) {
      _openCheckout(context, labClinicId);
    }
  }

  // -------------------------------------------------------------
  // Header, search, etc.
  // -------------------------------------------------------------

  Widget _header(BuildContext context, String name) {
    return Row(children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Welcome back,',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: context.labMuted)),
            const SizedBox(height: 4),
            Text(name, style: Theme.of(context).textTheme.headlineSmall),
          ],
        ),
      ),
      RoleBadge(label: 'Lab reception', color: context.labAccent),
    ]);
  }

  Widget _searchBar(BuildContext context) {
    return TextField(
      controller: _searchCtrl,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search by name, phone, patient ID, or booking ID',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: IconButton(
          icon: const Icon(Icons.arrow_forward_rounded),
          onPressed: () {
            final q = _searchCtrl.text.trim();
            if (q.isNotEmpty) _openSearchResults(context, q);
          },
        ),
      ),
      onSubmitted: (q) {
        if (q.trim().isNotEmpty) _openSearchResults(context, q.trim());
      },
    );
  }

  void _openSearchResults(BuildContext context, String q) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _LabOrderSearchResults(query: q),
      ),
    );
  }

  Widget _needsAttention(
      BuildContext context, AsyncValue<List<LabOrderModel>> ordersAsync) {
    final all = ordersAsync.valueOrNull ?? <LabOrderModel>[];
    final items = <Widget>[];

    final awaitingRelease = all.where((o) =>
        o.awaitingRelease &&
        (o.paymentStatus == LabPaymentStatus.paid ||
            o.paymentStatus == LabPaymentStatus.waived));
    if (awaitingRelease.isNotEmpty) {
      items.add(_attentionTile(
        context,
        icon: Icons.lock_open_rounded,
        color: context.labSuccess,
        title:
            '${awaitingRelease.length} report${awaitingRelease.length == 1 ? '' : 's'} ready to release',
        subtitle: 'Payment settled — tap to release to patient',
        onTap: () => setState(() => _dayFilter = null),
      ));
    }

    final unpaidReady = all.where((o) =>
        o.awaitingRelease &&
        o.paymentStatus == LabPaymentStatus.unpaid &&
        (o.billableAmount ?? 0) > 0);
    if (unpaidReady.isNotEmpty) {
      final total = unpaidReady.fold<double>(
          0, (s, o) => s + (o.billableAmount ?? 0));
      items.add(_attentionTile(
        context,
        icon: Icons.currency_rupee_rounded,
        color: context.labColors.error,
        title:
            '${unpaidReady.length} report${unpaidReady.length == 1 ? '' : 's'} awaiting payment',
        subtitle:
            '₹${total.toStringAsFixed(0)} outstanding — collect to release',
        onTap: () => setState(() => _dayFilter = null),
      ));
    }

    final missingAmount = all.where((o) =>
        o.billableAmount == null &&
        o.status != LabOrderStatus.cancelled &&
        o.status != LabOrderStatus.noShow);
    if (missingAmount.isNotEmpty) {
      items.add(_attentionTile(
        context,
        icon: Icons.edit_note_rounded,
        color: context.labWarning,
        title:
            '${missingAmount.length} order${missingAmount.length == 1 ? '' : 's'} missing an amount',
        subtitle: 'Set the fee before collection',
        onTap: () => setState(() => _dayFilter = null),
      ));
    }

    final readyStale = all.where((o) =>
        o.status == LabOrderStatus.ready &&
        o.released &&
        o.reportReadyAt != null &&
        DateTime.now().difference(o.reportReadyAt!).inHours >= 24);
    if (readyStale.isNotEmpty) {
      items.add(_attentionTile(
        context,
        icon: Icons.notifications_active_rounded,
        color: context.labInfo,
        title:
            '${readyStale.length} report${readyStale.length == 1 ? '' : 's'} ready but not collected',
        subtitle: 'Follow up with the patient',
        onTap: () => setState(() => _dayFilter = null),
      ));
    }

    if (items.isEmpty) {
      return GlassCard(
        child: Row(children: [
          Icon(Icons.check_circle_outline_rounded,
              color: context.labSuccess, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text('Nothing needs your attention right now',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: context.labMuted)),
          ),
        ]),
      );
    }

    return Column(children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(height: 8),
        items[i],
      ]
    ]);
  }

  Widget _attentionTile(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      GlassCard(
        borderColor: color.withOpacity(0.4),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Row(children: [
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
                  Text(title, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: context.labMuted),
          ]),
        ),
      );

  Widget _glanceGrid(AsyncValue<List<LabOrderModel>> ordersAsync) {
    final todayOrders =
        ref.watch(labReceptionOrdersForDayProvider(_todayStart));
    final all = ordersAsync.valueOrNull ?? <LabOrderModel>[];

    int countIn(List<LabOrderModel> xs, LabOrderStatus s) =>
        xs.where((o) => o.status == s).length;

    final awaitingSample = countIn(all, LabOrderStatus.ordered) +
        countIn(all, LabOrderStatus.accepted);
    final inProgress = countIn(all, LabOrderStatus.sampleCollected) +
        countIn(all, LabOrderStatus.processing);
    final awaitingReleaseCount =
        all.where((o) => o.awaitingRelease).length;
    final readyReleased = all
        .where((o) => o.status == LabOrderStatus.ready && o.released)
        .length;
    final deliveredToday =
        countIn(todayOrders, LabOrderStatus.delivered);
    final unpaidCount = all
        .where((o) =>
            o.paymentStatus == LabPaymentStatus.unpaid &&
            (o.billableAmount ?? 0) > 0)
        .length;
    final totalOpen = awaitingSample +
        inProgress +
        awaitingReleaseCount +
        readyReleased;

    final tiles = [
      _GlanceTile(
        label: 'Awaiting sample',
        value: awaitingSample.toString().padLeft(2, '0'),
        icon: Icons.pending_actions_rounded,
        color: context.labWarning,
      ),
      _GlanceTile(
        label: 'In progress',
        value: inProgress.toString().padLeft(2, '0'),
        icon: Icons.biotech_rounded,
        color: context.labInfo,
      ),
      _GlanceTile(
        label: 'To release',
        value: awaitingReleaseCount.toString().padLeft(2, '0'),
        icon: Icons.lock_open_rounded,
        color: context.labSuccess,
      ),
      _GlanceTile(
        label: 'Ready',
        value: readyReleased.toString().padLeft(2, '0'),
        icon: Icons.check_circle_outline_rounded,
        color: context.labSuccess,
      ),
      _GlanceTile(
        label: 'Unpaid',
        value: unpaidCount.toString().padLeft(2, '0'),
        icon: Icons.currency_rupee_rounded,
        color: context.labColors.error,
      ),
      _GlanceTile(
        label: 'Total open',
        value: totalOpen.toString().padLeft(2, '0'),
        icon: Icons.list_alt_rounded,
        color: context.labColors.primary,
      ),
    ];

    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.05,
      children: tiles.map(_glanceCard).toList(),
    );
  }

  DateTime get _todayStart {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  Widget _glanceCard(_GlanceTile t) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.labColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.labColors.outlineVariant),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 70,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(t.icon, color: t.color, size: 18),
                const SizedBox(height: 4),
                Text(
                  t.value,
                  style: Theme.of(context).textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  t.label,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: context.labMuted),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      );

  Widget _daySwitcher() {
    return Row(children: [
      const Expanded(child: SectionHeader(title: 'Orders by stage')),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () {
              final d = _dayFilter ?? _todayStart;
              setState(
                  () => _dayFilter = d.subtract(const Duration(days: 1)));
            },
          ),
          TextButton(
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _dayFilter ?? DateTime.now(),
                firstDate:
                    DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (picked != null) setState(() => _dayFilter = picked);
            },
            child: Text(_dayFilter == null
                ? 'All dates'
                : DateFormat('EEE, dd MMM').format(_dayFilter!)),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: () {
              final d = _dayFilter ?? _todayStart;
              setState(() => _dayFilter = d.add(const Duration(days: 1)));
            },
          ),
          if (_dayFilter != null)
            IconButton(
              tooltip: 'Clear filter',
              icon: Icon(Icons.close_rounded, color: context.labMuted),
              onPressed: () => setState(() => _dayFilter = null),
            ),
        ],
      ),
    ]);
  }

  Widget _ordersByStage(
      BuildContext context, AsyncValue<List<LabOrderModel>> ordersAsync) {
    // Hoist the lab-active flag once and thread it through every row.
    final user = ref.watch(currentUserProvider).valueOrNull;
    final labClinicId = user?.clinicId ?? '';
    final labActive = labClinicId.isEmpty
        ? false
        : ref
            .watch(subscriptionAccessProvider((
              entityType: 'lab',
              entityId: labClinicId,
              planType: 'lab_monthly',
            )))
            .allows(SubscriptionFeature.createLabOrder);

    return ordersAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
            child:
                CircularProgressIndicator(color: context.labColors.primary)),
      ),
      error: (e, _) => GlassCard(
        child: Text('Failed to load orders: $e',
            style: TextStyle(color: context.labColors.error)),
      ),
      data: (_) {
        final all = ordersAsync.valueOrNull ?? <LabOrderModel>[];
        final delivered = _dayFilter == null
            ? all
                .where((o) => o.status == LabOrderStatus.delivered)
                .toList()
            : ref
                .watch(labReceptionOrdersForDayProvider(_dayFilter))
                .where((o) => o.status == LabOrderStatus.delivered)
                .toList();

        final awaitingRelease =
            all.where((o) => o.awaitingRelease).toList();
        final readyReleased = all
            .where((o) => o.status == LabOrderStatus.ready && o.released)
            .toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _stageSection(
              context,
              title: 'New (awaiting acceptance)',
              statuses: const [LabOrderStatus.ordered],
              orders: all,
              labActive: labActive,
            ),
            const SizedBox(height: 20),
            _stageSection(
              context,
              title: 'Awaiting sample',
              statuses: const [LabOrderStatus.accepted],
              orders: all,
              labActive: labActive,
            ),
            const SizedBox(height: 20),
            _stageSection(
              context,
              title: 'In progress',
              statuses: const [
                LabOrderStatus.sampleCollected,
                LabOrderStatus.processing,
              ],
              orders: all,
              labActive: labActive,
            ),
            const SizedBox(height: 20),
            _customStageSection(
              context,
              title: 'Reports awaiting release',
              orders: awaitingRelease,
              labActive: labActive,
            ),
            const SizedBox(height: 20),
            _customStageSection(
              context,
              title: 'Ready for pickup',
              orders: readyReleased,
              labActive: labActive,
            ),
            const SizedBox(height: 20),
            _customStageSection(
              context,
              title: 'Delivered',
              orders: delivered,
              labActive: labActive,
            ),
          ],
        );
      },
    );
  }

  Widget _stageSection(
    BuildContext context, {
    required String title,
    required List<LabOrderStatus> statuses,
    required List<LabOrderModel> orders,
    required bool labActive,
  }) {
    final list = orders.where((o) => statuses.contains(o.status)).toList();
    return _customStageSection(
      context,
      title: title,
      orders: list,
      labActive: labActive,
    );
  }

  Widget _customStageSection(
    BuildContext context, {
    required String title,
    required List<LabOrderModel> orders,
    required bool labActive,
  }) {
    final list = [...orders]..sort((a, b) {
        final at = a.orderedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bt = b.orderedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bt.compareTo(at);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(width: 8),
          Container(
            padding:
                const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: context.labColors.primary.withOpacity(.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text('${list.length}',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: context.labColors.primary)),
          ),
        ]),
        const SizedBox(height: 8),
        if (list.isEmpty)
          GlassCard(
            child: Row(children: [
              Icon(Icons.inbox_outlined,
                  color: context.labMuted, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Nothing here right now',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: context.labMuted)),
              ),
            ]),
          )
        else
          for (final o in list)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _LabOrderRow(
                order: o,
                labActive: labActive,
                onChanged: () {
                  ref.invalidate(labReceptionOrdersProvider);
                },
              ),
            ),
      ],
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: context.labColors.surface,
        title: Text('Logout', style: Theme.of(context).textTheme.titleLarge),
        content: Text('Are you sure you want to sign out?',
            style: TextStyle(color: context.labMuted)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: context.labColors.error,
                foregroundColor: Colors.white),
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Could not sign out: $e'),
          backgroundColor: context.labColors.error,
        ));
      }
    }
  }
}

// -----------------------------------------------------------------
// Supporting widgets
// -----------------------------------------------------------------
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

class _LabOrderRow extends ConsumerWidget {
  final LabOrderModel order;
  final bool labActive;
  final VoidCallback onChanged;

  const _LabOrderRow({
    required this.order,
    required this.labActive,
    required this.onChanged,
  });

  Color _statusColor(BuildContext context) {
    switch (order.status) {
      case LabOrderStatus.ordered:
        return context.labAccent;
      case LabOrderStatus.accepted:
        return context.labWarning;
      case LabOrderStatus.sampleCollected:
      case LabOrderStatus.processing:
        return context.labInfo;
      case LabOrderStatus.ready:
        return order.released ? context.labSuccess : context.labWarning;
      case LabOrderStatus.delivered:
        return context.labSuccess;
      case LabOrderStatus.cancelled:
      case LabOrderStatus.noShow:
        return context.labColors.error;
      default:
        return context.labMuted;
    }
  }

  ({String label, LabOrderStatus next})? get _receptionistAction {
    switch (order.status) {
      case LabOrderStatus.ordered:
        return (
          label: 'Forward to technician',
          next: LabOrderStatus.accepted
        );
      case LabOrderStatus.accepted:
        return (
          label: 'Sample collected',
          next: LabOrderStatus.sampleCollected
        );
      case LabOrderStatus.ready:
        if (order.released) {
          return (
            label: 'Mark delivered',
            next: LabOrderStatus.delivered
          );
        }
        return null;
      default:
        return null;
    }
  }

  String _inactiveMessage() {
    if (order.source == 'ad_booking') {
      return 'Lab is inactive — patient orders cannot be processed. '
          'Contact the lab owner to renew.';
    }
    if (order.isWalkIn) {
      return 'Lab is inactive — walk-in orders cannot be processed. '
          'Contact the lab owner to renew.';
    }
    return 'Lab is inactive — doctor-referred orders cannot be processed. '
        'Contact the lab owner to renew.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statusColor = _statusColor(context);
    final action = _receptionistAction;
    final referralLabel = order.source == 'ad_booking'
        ? 'STAT sponsored ad'
        : (order.isWalkIn ? 'Walk-in' : 'Dr. ${order.doctorName ?? '—'}');

    final card = GlassCard(
      borderColor: statusColor.withOpacity(0.4),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: labActive
            ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => LabOrderDetailScreen(order: order),
                  ),
                )
            : null,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(.13),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      order.status == LabOrderStatus.ready
                          ? (order.released
                              ? Icons.description_rounded
                              : Icons.lock_outline_rounded)
                          : Icons.science_outlined,
                      color: statusColor,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      order.testsSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    constraints: const BoxConstraints(maxWidth: 120),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(.13),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      order.statusLabel,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: statusColor),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _menu(context, ref),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 34, top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${order.patientName} • ${order.patientId}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: context.labColors.onSurface,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 4,
                            runSpacing: 2,
                            children: [
                              if (order.source == 'ad_booking')
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: context.labInfo.withOpacity(.15),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'via STAT',
                                    style: TextStyle(
                                      color: context.labInfo,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: .3,
                                    ),
                                  ),
                                ),
                              Text(
                                referralLabel,
                                style:
                                    Theme.of(context).textTheme.bodySmall,
                              ),
                              if (order.orderedAt != null) ...[
                                Text('·',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall),
                                Text(
                                  DateFormat('dd MMM • hh:mm a')
                                      .format(order.orderedAt!),
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall,
                                ),
                              ],
                              if ((order.bookingRef ?? '').isNotEmpty) ...[
                                Text('·',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall),
                                Text(
                                  order.bookingRef!,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        fontFamily: 'monospace',
                                        color: context.labInfo,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded,
                        color: context.labMuted, size: 18),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _feesRow(context, ref),
              if (order.awaitingRelease) ...[
                const SizedBox(height: 8),
                _releaseRow(context, ref),
              ],
              if (action != null && labActive) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () {
                      if (order.status == LabOrderStatus.ordered) {
                        _forward(context, ref);
                      } else {
                        _advance(context, ref, action);
                      }
                    },
                    icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                    label: Text(action.label),
                    style: TextButton.styleFrom(
                      foregroundColor: statusColor,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 0),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return labActive
        ? card
        : InactiveEntityCard(
            message: _inactiveMessage(),
            child: card,
          );
  }

  Widget _releaseRow(BuildContext context, WidgetRef ref) {
    final amount = order.billableAmount ?? 0;
    final isSettled =
        (order.paymentStatus == LabPaymentStatus.paid ||
                order.paymentStatus == LabPaymentStatus.waived) &&
            amount > 0;

    if (!isSettled) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: context.labWarning.withOpacity(.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: context.labWarning.withOpacity(.3)),
        ),
        child: Row(children: [
          Icon(Icons.lock_outline_rounded,
              size: 16, color: context.labWarning),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              amount > 0
                  ? 'Collect ₹${amount.toStringAsFixed(0)} to release report'
                  : 'No price set — resolve in catalog or set manually',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: context.labWarning),
            ),
          ),
        ]),
      );
    }

    return Row(children: [
      Icon(
        labActive ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
        size: 16,
        color: labActive ? context.labSuccess : context.labMuted,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          labActive
              ? 'Payment settled — ready to release'
              : 'Payment settled — release disabled while inactive',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: labActive ? context.labSuccess : context.labMuted,
              ),
        ),
      ),
      const SizedBox(width: 8),
      ElevatedButton.icon(
        onPressed: labActive ? () => _release(context, ref) : null,
        icon: const Icon(Icons.lock_open_rounded, size: 14),
        label: Text(labActive ? 'Release' : 'Renew to release'),
        style: ElevatedButton.styleFrom(
          backgroundColor: labActive ? context.labSuccess : context.labMuted,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          minimumSize: const Size(0, 0),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle:
              const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8)),
        ),
      ),
    ]);
  }

  Future<void> _release(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: context.labColors.surface,
        title:
            Text('Release report?', style: Theme.of(context).textTheme.titleLarge),
        content: Text(
          'Release the report for ${order.patientName} to the '
          'patient and referring doctor? This makes it visible '
          'everywhere in the app.',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: context.labMuted),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: context.labSuccess,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Release'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;
    try {
      await ref.read(labServiceProvider).releaseReport(
            orderId: order.docId,
            releasedByUid: user.uid,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Report released · ${order.patientName} can now view it'),
        backgroundColor: context.labSuccess,
      ));
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Could not release: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }

  Widget _feesRow(BuildContext context, WidgetRef ref) {
    final amount = order.billableAmount;
    final isPaid = order.paymentStatus == LabPaymentStatus.paid;
    final isWaived = order.paymentStatus == LabPaymentStatus.waived;
    final isSettled = isPaid || isWaived;
    final isCancelled = order.status == LabOrderStatus.cancelled ||
        order.status == LabOrderStatus.noShow;

    final color = isSettled
        ? context.labSuccess
        : (amount == null ? context.labWarning : context.labColors.error);
    final label = isWaived
        ? '${amount?.toStringAsFixed(0) ?? '—'} · Waived'
        : isPaid
            ? '${amount?.toStringAsFixed(0) ?? '—'} · Paid'
            : amount == null
                ? 'Amount not set'
                : '₹${amount.toStringAsFixed(0)} · Unpaid';

    final actions = <Widget>[
      if (labActive && !isSettled && !isCancelled) ...[
        if (amount == null)
          _compactTextButton(
            context: context,
            label: 'Set amount',
            color: context.labInfo,
            onTap: () => _openSetAmountDialog(context, ref),
          )
        else ...[
          _compactTextButton(
            context: context,
            label: 'Mark paid',
            color: context.labSuccess,
            onTap: () => _markPaid(context, ref),
          ),
          _compactTextButton(
            context: context,
            label: 'Waive',
            color: context.labMuted,
            onTap: () => _waive(context, ref),
          ),
        ],
      ],
    ];

    return Wrap(
      alignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: color.withOpacity(.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.currency_rupee_rounded,
                size: 12, color: context.labMuted),
            const SizedBox(width: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ]),
        ),
        if (actions.isNotEmpty)
          Wrap(
            spacing: 0,
            runSpacing: 0,
            children: actions,
          ),
      ],
    );
  }

  Widget _compactTextButton({
    required BuildContext context,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle:
            const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
  }

  Future<void> _openSetAmountDialog(
      BuildContext context, WidgetRef ref) async {
    final amount = await showDialog<double>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _SetAmountDialog(),
    );
    if (amount == null) return;
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;
    try {
      await ref.read(labServiceProvider).setBillableAmount(
            orderId: order.docId,
            amount: amount,
            setByUid: user.uid,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Amount set · ₹${amount.toStringAsFixed(0)} · ${order.patientName}'),
        backgroundColor: context.labSuccess,
      ));
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed to set amount: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }

  Future<void> _markPaid(BuildContext context, WidgetRef ref) async {
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;
    try {
      await ref.read(labServiceProvider).markLabFeesPaid(
            orderId: order.docId,
            collectedByUid: user.uid,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            'Payment collected · ₹${order.billableAmount!.toStringAsFixed(0)} · ${order.patientName}'),
        backgroundColor: context.labSuccess,
      ));
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }

  Future<void> _waive(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: context.labColors.surface,
        title: Text('Waive fees?',
            style: Theme.of(context).textTheme.titleLarge),
        content: Text(
          'Waive ₹${order.billableAmount!.toStringAsFixed(0)} for '
          '${order.patientName}? This cannot be undone.',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: context.labMuted),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: context.labWarning,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Waive'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;
    try {
      await ref.read(labServiceProvider).waiveLabFees(
            orderId: order.docId,
            collectedByUid: user.uid,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Fees waived · ${order.patientName}'),
        backgroundColor: context.labSuccess,
      ));
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }

  Widget _menu(BuildContext context, WidgetRef ref) {
    if (!labActive) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Icon(Icons.lock_outline_rounded,
            color: context.labMuted, size: 18),
      );
    }
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert_rounded,
          color: context.labMuted, size: 18),
      color: context.labColors.surface,
      onSelected: (value) async {
        switch (value) {
          case 'reprint_labels':
            await _reprintLabels(context, ref);
            break;
          case 'cancel':
            await _run(
              context,
              'Cancelled',
              () => ref
                  .read(labServiceProvider)
                  .cancelOrder(order.docId, byRole: 'receptionist'),
            );
            break;
          case 'no_show':
            await _run(
              context,
              'Marked no-show',
              () => ref.read(labServiceProvider).markNoShow(order.docId),
            );
            break;
        }
      },
      itemBuilder: (_) => [
        if (order.sampleGroups.isNotEmpty)
          PopupMenuItem(
            value: 'reprint_labels',
            child: _MenuRow(
              icon: Icons.print_rounded,
              label: 'Reprint sample labels',
              color: context.labInfo,
            ),
          ),
        if (order.status != LabOrderStatus.delivered &&
            order.status != LabOrderStatus.cancelled &&
            order.status != LabOrderStatus.noShow)
          PopupMenuItem(
            value: 'cancel',
            child: _MenuRow(
              icon: Icons.cancel_outlined,
              label: 'Cancel order',
              color: context.labColors.error,
            ),
          ),
        if (order.status == LabOrderStatus.accepted)
          PopupMenuItem(
            value: 'no_show',
            child: _MenuRow(
              icon: Icons.person_off_outlined,
              label: 'Mark patient no-show',
              color: context.labColors.error,
            ),
          ),
      ],
    );
  }

  Future<void> _reprintLabels(BuildContext context, WidgetRef ref) async {
    if (order.sampleGroups.isEmpty) return;
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.labColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SampleLabelsPreviewSheet(
        order: order,
        groups: order.sampleGroups,
        collectedAt: order.sampleCollectedAt ?? DateTime.now(),
      ),
    );
  }

  Future<void> _forward(BuildContext context, WidgetRef ref) async {
    final user = ref.read(currentUserProvider).valueOrNull;
    if (user == null) return;
    try {
      await ref.read(labServiceProvider).forwardToTechnician(
            orderId: order.docId,
            forwardedByUid: user.uid,
          );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${order.patientName} — forwarded to lab technician'),
        backgroundColor: context.labSuccess,
      ));
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }

  Future<void> _advance(
    BuildContext context,
    WidgetRef ref,
    ({String label, LabOrderStatus next}) action,
  ) async {
    final navContext = Navigator.of(context, rootNavigator: true).context;
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    try {
      await ref
          .read(labServiceProvider)
          .updateStatus(order.docId, action.next);

      scaffoldMessenger.showSnackBar(SnackBar(
        content:
            Text('${order.patientName} — ${action.label.toLowerCase()}'),
        backgroundColor: context.labSuccess,
      ));

      onChanged();

      if (action.next == LabOrderStatus.sampleCollected) {
        await Future.delayed(const Duration(milliseconds: 300));
        if (!navContext.mounted) return;
        await _maybePrintSampleLabel(navContext, ref);
      }
    } catch (e) {
      scaffoldMessenger.showSnackBar(SnackBar(
        content: Text('Failed: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }

  Future<void> _maybePrintSampleLabel(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final updated = await FirebaseFirestore.instance
        .collection('labOrders')
        .doc(order.docId)
        .get();
    final fresh = LabOrderModel.fromMap(order.docId, updated.data() ?? {});

    if (fresh.sampleGroups.isEmpty) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('Sample IDs were not generated.'),
        backgroundColor: context.labWarning,
      ));
      return;
    }

    if (!context.mounted) return;
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.labColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SampleLabelsPreviewSheet(
        order: fresh,
        groups: fresh.sampleGroups,
        collectedAt: DateTime.now(),
      ),
    );
  }

  Future<void> _run(
    BuildContext context,
    String label,
    Future<void> Function() fn,
  ) async {
    try {
      await fn();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${order.patientName} — $label'),
        backgroundColor: context.labSuccess,
      ));
      onChanged();
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Failed: $e'),
        backgroundColor: context.labColors.error,
      ));
    }
  }
}

// -----------------------------------------------------------------
// Set-amount dialog
// -----------------------------------------------------------------
class _SetAmountDialog extends StatefulWidget {
  const _SetAmountDialog();
  @override
  State<_SetAmountDialog> createState() => _SetAmountDialogState();
}

class _SetAmountDialogState extends State<_SetAmountDialog> {
  final _ctrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final v = double.tryParse(_ctrl.text.trim());
    if (v == null || v <= 0) {
      setState(() => _error = 'Enter a valid amount');
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: context.labColors.surface,
      title:
          Text('Set amount', style: Theme.of(context).textTheme.titleLarge),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(
          'Amount the patient should pay for this order.',
          style: Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: context.labMuted),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _ctrl,
          keyboardType:
              const TextInputType.numberWithOptions(decimal: true),
          autofocus: true,
          decoration: InputDecoration(
            prefixText: '₹ ',
            hintText: 'e.g. 500',
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (_) => _submit(),
        ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: context.labInfo,
            foregroundColor: Colors.white,
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------
// Search results
// -----------------------------------------------------------------
class _LabOrderSearchResults extends ConsumerWidget {
  final String query;
  const _LabOrderSearchResults({required this.query});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(labReceptionOrdersProvider);

    // Hoist lab-active once so we don't re-subscribe per row.
    final labClinicId =
        ref.watch(currentUserProvider).valueOrNull?.clinicId ?? '';
    final labActive = labClinicId.isEmpty
        ? false
        : ref
            .watch(subscriptionAccessProvider((
              entityType: 'lab',
              entityId: labClinicId,
              planType: 'lab_monthly',
            )))
            .allows(SubscriptionFeature.createLabOrder);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        elevation: 0,
        title: Text('Results · $query',
            style: Theme.of(context).textTheme.titleLarge),
      ),
      body: SafeArea(
        child: ordersAsync.when(
          loading: () => Center(
              child:
                  CircularProgressIndicator(color: context.labColors.primary)),
          error: (e, _) => Center(
              child: Text('Error: $e',
                  style: TextStyle(color: context.labColors.error))),
          data: (all) {
            final q = query.trim().toLowerCase();
            final results = all.where((o) {
              final name = o.patientName.toLowerCase();
              final pid = o.patientId.toLowerCase();
              final phone = (o.patientPhone ?? '').toLowerCase();
              final ref2 = (o.bookingRef ?? '').toLowerCase();
              return name.contains(q) ||
                  pid.contains(q) ||
                  phone.contains(q) ||
                  ref2.contains(q);
            }).toList()
              ..sort((a, b) {
                final at =
                    a.orderedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
                final bt =
                    b.orderedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
                return bt.compareTo(at);
              });

            if (results.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.search_off_rounded,
                          size: 48, color: context.labMuted),
                      const SizedBox(height: 12),
                      Text('No orders matched "$query"',
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: context.labMuted),
                          textAlign: TextAlign.center),
                    ],
                  ),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: results.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => _LabOrderRow(
                order: results[i],
                labActive: labActive,
                onChanged: () {
                  ref.invalidate(labReceptionOrdersProvider);
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// Menu row
// -----------------------------------------------------------------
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
    return Row(children: [
      Icon(icon, size: 18, color: color),
      const SizedBox(width: 10),
      Text(
        label,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 13,
            ),
      ),
    ]);
  }
}

// -----------------------------------------------------------------
// Owner-renewal reminder for lab receptionists
// -----------------------------------------------------------------
class _OwnerRenewReminder extends ConsumerWidget {
  final String entityType;
  final String planType;

  const _OwnerRenewReminder({
    required this.entityType,
    required this.planType,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        ? 'Lab subscription auto-renews $label. '
            'No action needed unless payment fails.'
        : 'Lab subscription expires $label. '
            'Ask the lab owner to renew.';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.labWarning.withOpacity(.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.labWarning.withOpacity(.35)),
      ),
      child: Row(children: [
        Icon(Icons.schedule_rounded,
            color: context.labWarning, size: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.labWarning,
                  height: 1.4,
                ),
          ),
        ),
      ]),
    );
  }
}