import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:doctogp/app/router.dart';

import '../../../app/theme/theme_provider.dart';   // <-- ADDED
import '../../../core/models/lab_order_model.dart';
import '../../../core/models/user_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../shared/widgets/role_badge.dart';
import 'lab_order_detail_screen.dart';
import 'lab_test_catalog_screen.dart';
import 'scan_sample_sheet.dart';

final _labOrdersProvider =
    StreamProvider.autoDispose<List<LabOrderModel>>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  final labClinicId = user?.clinicId;

  if (labClinicId == null || labClinicId.isEmpty) {
    return const Stream.empty();
  }

  return ref.read(labServiceProvider).watchLabOrders(
        labClinicId: labClinicId,
        deptId: user?.deptId,
      );
});

class LabDashboard extends ConsumerWidget {
  const LabDashboard({super.key});

  Future<void> _confirmLogout(BuildContext context) async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (dctx) {
        final theme = Theme.of(dctx);
        final colors = theme.colorScheme;

        return AlertDialog(
          backgroundColor: colors.surface,
          title: Text(
            'Logout',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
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
        );
      },
    );

    if (shouldLogout != true) return;

    try {
      await FirebaseAuth.instance.signOut();

      if (!context.mounted) return;

      context.go('/login');
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not sign out: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openScanner(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final result = await showModalBottomSheet<ScanResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const ScanSampleSheet(),
    );

    if (result == null || !context.mounted) return;

    // Look up the order containing this sampleId.
    final orders = ref.read(_labOrdersProvider).valueOrNull ??
        const <LabOrderModel>[];

    LabOrderModel? matched;

    for (final order in orders) {
      for (final group in order.sampleGroups) {
        if (group.sampleIds.contains(result.barcode)) {
          matched = order;
          break;
        }
      }

      if (matched != null) break;
    }

    if (!context.mounted) return;

    if (matched == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No order found for ${result.barcode}'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    await _showMatchedOrder(context, ref, matched);
  }

  Future<void> _showMatchedOrder(
    BuildContext context,
    WidgetRef ref,
    LabOrderModel order,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.science_rounded,
                  color: colors.tertiary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Matched order',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.testsSummary,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${order.patientName} • ${order.patientId}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Status: ${order.statusLabel}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  if (order.sampleGroups.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Sample: ${order.allSampleIds.join(', ')}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (order.status == LabOrderStatus.sampleCollected)
              ElevatedButton.icon(
                onPressed: () async {
                  final nav = Navigator.of(sheetContext);

                  try {
                    await ref
                        .read(labServiceProvider)
                        .updateStatus(
                          order.docId,
                          LabOrderStatus.processing,
                        );

                    if (context.mounted) {
                      nav.pop();

                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            '${order.patientName} — processing started',
                          ),
                          backgroundColor: colors.primary,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Failed: $e'),
                          backgroundColor: colors.error,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start processing'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.tertiary,
                  foregroundColor: colors.onTertiary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              )
            else if (order.status == LabOrderStatus.processing)
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);

                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => LabOrderDetailScreen(order: order),
                    ),
                  );
                },
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('Upload report'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.tertiary,
                  foregroundColor: colors.onTertiary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              )
            else
              Text(
                'This order is in "${order.statusLabel}" stage — '
                'no action available from scan.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.pop(sheetContext),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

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
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(
            child: Text(
              '$e',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
            ),
          ),
          data: (user) {
            final labClinicId = user?.clinicId;

            if (labClinicId == null || labClinicId.isEmpty) {
              return Scaffold(
                backgroundColor: colors.surface,
                appBar: AppBar(
                  title: const Text('Lab'),
                  actions: [
                    // Theme toggle — still available with no lab linked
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
                    IconButton(
                      tooltip: 'Logout',
                      onPressed: () => _confirmLogout(context),
                      icon: Icon(
                        Icons.logout_rounded,
                        color: colors.error,
                      ),
                    ),
                  ],
                ),
                body: const EmptyState(
                  icon: Icons.science_outlined,
                  title: 'No lab linked',
                  subtitle:
                      'Your account is not yet linked to a lab. Contact your clinic owner, or sign out and try another account.',
                ),
              );
            }

            final isOwner = user?.role == UserRole.owner;
            final canPractise = user?.canPractise == true;

            final ordersAsync = ref.watch(_labOrdersProvider);

            return RefreshIndicator(
              color: colors.primary,
              onRefresh: () async {
                ref.invalidate(_labOrdersProvider);
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(15),
                          child: Image.asset(
                            'assets/images/icon.png',
                            width: 46,
                            height: 46,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: colors.tertiaryContainer,
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(
                                Icons.science_rounded,
                                color: colors.onTertiaryContainer,
                                size: 27,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'STAT',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: colors.onSurface,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                user?.name ?? 'Lab',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        RoleBadge(
                          label: 'Lab',
                          color: colors.tertiary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // Primary lab actions — always visible
                        IconButton(
                          tooltip: 'Scan sample',
                          onPressed: () => _openScanner(context, ref),
                          icon: Icon(
                            Icons.qr_code_scanner_rounded,
                            color: colors.tertiary,
                          ),
                        ),
                        if (isOwner && canPractise)
                          IconButton(
                            tooltip: 'Back to owner dashboard',
                            onPressed: () => context.go('/lab-owner'),
                            icon: Icon(
                              Icons.admin_panel_settings_rounded,
                              color: colors.tertiary,
                            ),
                          ),

                        // Theme toggle — inline, mirrors ClinicAppBar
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

                        // Secondary actions collapsed into overflow
                        PopupMenuButton<String>(
                          tooltip: 'More',
                          icon: Icon(
                            Icons.more_vert_rounded,
                            color: colors.onSurfaceVariant,
                            size: 20,
                          ),
                          color: colors.surface,
                          onSelected: (value) {
                            switch (value) {
                              case 'catalog':
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        const LabTestCatalogScreen(),
                                  ),
                                );
                                break;
                              case 'logout':
                                _confirmLogout(context);
                                break;
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'catalog',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.list_alt_rounded,
                                    color: colors.tertiary,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 12),
                                  const Text('Test catalog'),
                                ],
                              ),
                            ),
                            PopupMenuItem(
                              value: 'logout',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.logout_rounded,
                                    color: colors.error,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    'Logout',
                                    style: TextStyle(color: colors.error),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    _stats(context, ordersAsync),
                    const SizedBox(height: 28),
                    const SectionHeader(title: 'New orders'),
                    _ordersByStatus(
                      context,
                      ref,
                      ordersAsync,
                      LabOrderStatus.ordered,
                    ),
                    const SizedBox(height: 20),
                    const SectionHeader(title: 'In progress'),
                    _ordersByStatus(
                      context,
                      ref,
                      ordersAsync,
                      LabOrderStatus.accepted,
                      extraStatuses: [
                        LabOrderStatus.sampleCollected,
                        LabOrderStatus.processing,
                      ],
                    ),
                    const SizedBox(height: 20),
                    const SectionHeader(title: 'Ready for delivery'),
                    _ordersByStatus(
                      context,
                      ref,
                      ordersAsync,
                      LabOrderStatus.ready,
                    ),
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

  // BuildContext is required here because this method reads the active theme.
  Widget _stats(
    BuildContext context,
    AsyncValue<List<LabOrderModel>> async,
  ) {
    final colors = Theme.of(context).colorScheme;
    final orders = async.valueOrNull ?? const <LabOrderModel>[];

    int count(LabOrderStatus status) =>
        orders.where((order) => order.status == status).length;

    final processing = count(LabOrderStatus.accepted) +
        count(LabOrderStatus.sampleCollected) +
        count(LabOrderStatus.processing);

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: StatCard(
                label: 'New orders',
                value: count(LabOrderStatus.ordered)
                    .toString()
                    .padLeft(2, '0'),
                icon: Icons.inbox_rounded,
                accent: colors.tertiary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatCard(
                label: 'Processing',
                value: processing.toString().padLeft(2, '0'),
                icon: Icons.biotech_rounded,
                accent: colors.secondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: StatCard(
                label: 'Ready',
                value: count(LabOrderStatus.ready)
                    .toString()
                    .padLeft(2, '0'),
                icon: Icons.check_circle_outline_rounded,
                accent: colors.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: StatCard(
                label: 'Delivered',
                value: count(LabOrderStatus.delivered)
                    .toString()
                    .padLeft(2, '0'),
                icon: Icons.local_shipping_outlined,
                accent: colors.secondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _ordersByStatus(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<LabOrderModel>> async,
    LabOrderStatus primary, {
    List<LabOrderStatus> extraStatuses = const [],
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return async.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: CircularProgressIndicator(
            color: colors.primary,
          ),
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
        final statuses = [primary, ...extraStatuses];

        final list = orders
            .where((order) => statuses.contains(order.status))
            .toList();

        if (list.isEmpty) {
          return GlassCard(
            child: Row(
              children: [
                Icon(
                  Icons.inbox_outlined,
                  color: colors.onSurfaceVariant,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'No orders in this stage',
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
                (order) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _LabOrderRow(order: order),
                ),
              )
              .toList(),
        );
      },
    );
  }
}

// -----------------------------------------------------------------
// One row per lab order with the next-step action.
// -----------------------------------------------------------------
class _LabOrderRow extends ConsumerWidget {
  final LabOrderModel order;

  const _LabOrderRow({
    required this.order,
  });

  Color _statusColor(ColorScheme colors) {
    switch (order.status) {
      case LabOrderStatus.ordered:
        return colors.tertiary;

      case LabOrderStatus.accepted:
      case LabOrderStatus.sampleCollected:
        return colors.secondary;

      case LabOrderStatus.processing:
        return colors.primary;

      case LabOrderStatus.ready:
      case LabOrderStatus.delivered:
        return colors.primary;

      case LabOrderStatus.cancelled:
      case LabOrderStatus.noShow:
        return colors.error;

      default:
        return colors.onSurfaceVariant;
    }
  }

  ({String label, LabOrderStatus next})? get _nextStep {
    switch (order.status) {
      case LabOrderStatus.ordered:
        return (
          label: 'Accept',
          next: LabOrderStatus.accepted,
        );

      case LabOrderStatus.accepted:
        return (
          label: 'Sample collected',
          next: LabOrderStatus.sampleCollected,
        );

      case LabOrderStatus.sampleCollected:
        return (
          label: 'Start processing',
          next: LabOrderStatus.processing,
        );

      case LabOrderStatus.processing:
        return null;

      case LabOrderStatus.ready:
        return null;

      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);
    final step = _nextStep;

    return GlassCard(
      borderColor: statusColor.withValues(alpha: 0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => LabOrderDetailScreen(order: order),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.science_outlined,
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
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${order.patientName} • ${order.patientId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (order.orderedAt != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        DateFormat('dd MMM • hh:mm a')
                            .format(order.orderedAt!),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (order.status == LabOrderStatus.processing)
                    IconButton(
                      tooltip: 'Upload report',
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              LabOrderDetailScreen(order: order),
                        ),
                      ),
                      icon: Icon(
                        Icons.upload_file_rounded,
                        color: colors.tertiary,
                        size: 20,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      visualDensity: VisualDensity.compact,
                    ),
                  if (step != null)
                    ElevatedButton(
                      onPressed: () => _advance(context, ref, step),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: statusColor,
                        foregroundColor: colors.surface,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        textStyle: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(step.label),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.13),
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
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _advance(
    BuildContext context,
    WidgetRef ref,
    ({String label, LabOrderStatus next}) step,
  ) async {
    try {
      await ref
          .read(labServiceProvider)
          .updateStatus(order.docId, step.next);

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${order.patientName} — ${step.label.toLowerCase()}',
          ),
          backgroundColor: Theme.of(context).colorScheme.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}