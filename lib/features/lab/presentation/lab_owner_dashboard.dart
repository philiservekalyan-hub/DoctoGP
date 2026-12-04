// lib/features/lab/presentation/lab_owner_dashboard.dart

import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';

import '../../../app/router.dart';
import '../../../app/theme/theme_provider.dart';   // <-- ADDED
import '../../../core/models/user_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../shared/widgets/role_badge.dart';
import 'lab_team_screen.dart';
import '../../subscription/widgets/subscription_card.dart';

// ═══════════════════════════════════════════════════════════════════
// DATA PROVIDERS
// ═══════════════════════════════════════════════════════════════════

/// All offerings + packages + orders for the current lab, combined.
/// Recomputed whenever anything changes — the dashboard stays live.
class LabOwnerSnapshot {
  final List<Map<String, dynamic>> offerings;
  final List<Map<String, dynamic>> packages;
  final List<Map<String, dynamic>> orders;
  final List<Map<String, dynamic>> teamMembers;

  LabOwnerSnapshot({
    required this.offerings,
    required this.packages,
    required this.orders,
    required this.teamMembers,
  });

  // ── Counts ──

  int get totalOfferings => offerings.length;

  int get activeOfferings =>
      offerings.where((o) => o['active'] != false).length;

  int get totalPackages => packages.length;

  int get activePackages =>
      packages.where((p) => p['active'] != false).length;

  // ── Today's orders ──

  List<Map<String, dynamic>> get todayOrders {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);

    return orders.where((o) {
      final ts = o['orderedAt'];
      if (ts is! Timestamp) return false;

      final d = ts.toDate();
      return !d.isBefore(start);
    }).toList();
  }

  // ── Today's collected revenue ──

  double get todayCollected {
    final start = DateTime(
      DateTime.now().year,
      DateTime.now().month,
      DateTime.now().day,
    );

    var sum = 0.0;

    for (final o in orders) {
      final paid = o['paymentStatus']?.toString();
      if (paid != 'paid') continue;

      final ts = o['feesPaidAt'];
      if (ts is! Timestamp) continue;
      if (ts.toDate().isBefore(start)) continue;

      sum += (o['billableAmount'] as num?)?.toDouble() ?? 0;
    }

    return sum;
  }

  // ── Pending revenue (unpaid, not cancelled/no-show) ──

  double get pendingRevenue {
    var sum = 0.0;

    for (final o in orders) {
      final status = o['status']?.toString() ?? '';

      if (status == 'cancelled' || status == 'noShow') continue;

      final paid = o['paymentStatus']?.toString();
      if (paid == 'paid' || paid == 'waived') continue;

      sum += (o['billableAmount'] as num?)?.toDouble() ?? 0;
    }

    return sum;
  }

  // ── Pipeline counts ──

  int countStatus(String status) =>
      orders.where((o) => o['status'] == status).length;

  int get awaitingAcceptance => countStatus('ordered');

  int get inProgress =>
      countStatus('accepted') +
      countStatus('sampleCollected') +
      countStatus('processing');

  int get ready => countStatus('ready');

  int get delivered => countStatus('delivered');

  // ── 7-day revenue series ──

  List<({DateTime day, double amount})> get lastSevenDays {
    final now = DateTime.now();
    final days = <({DateTime day, double amount})>[];

    for (var i = 6; i >= 0; i--) {
      final d = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: i));

      final nextDay = d.add(const Duration(days: 1));
      var sum = 0.0;

      for (final o in orders) {
        final paid = o['paymentStatus']?.toString();
        if (paid != 'paid') continue;

        final ts = o['feesPaidAt'];
        if (ts is! Timestamp) continue;

        final t = ts.toDate();

        if (t.isBefore(d) || !t.isBefore(nextDay)) continue;

        sum += (o['billableAmount'] as num?)?.toDouble() ?? 0;
      }

      days.add((day: d, amount: sum));
    }

    return days;
  }

  // ── Top 5 tests this month ──

  List<({String name, int count})> get topTestsThisMonth {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final counter = <String, int>{};

    for (final o in orders) {
      final ts = o['orderedAt'];
      if (ts is! Timestamp) continue;
      if (ts.toDate().isBefore(monthStart)) continue;

      final tests = o['tests'] as List? ?? const [];

      for (final t in tests) {
        if (t is Map) {
          final code = (t['code'] ?? '').toString();
          final name = (t['name'] ?? '').toString();
          final key = code.isNotEmpty ? code : name;

          if (key.isEmpty) continue;

          counter[key] = (counter[key] ?? 0) + 1;
        }
      }
    }

    final list = counter.entries
        .map((e) => (name: e.key, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    return list.take(5).toList();
  }
}

final labOwnerSnapshotProvider =
    StreamProvider.autoDispose<LabOwnerSnapshot>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  final labClinicId = user?.clinicId;

  if (labClinicId == null || labClinicId.isEmpty) {
    return const Stream.empty();
  }

  final db = FirebaseFirestore.instance;

  final offeringsStream = db
      .collection('clinics')
      .doc(labClinicId)
      .collection('labTests')
      .snapshots()
      .map(
        (s) => s.docs
            .map((d) => <String, dynamic>{
                  'offeringId': d.id,
                  ...d.data(),
                })
            .toList(),
      );

  final packagesStream = db
      .collection('clinics')
      .doc(labClinicId)
      .collection('labPackages')
      .snapshots()
      .map(
        (s) => s.docs
            .map((d) => <String, dynamic>{
                  'packageId': d.id,
                  ...d.data(),
                })
            .toList(),
      );

  final ordersStream = db
      .collection('labOrders')
      .where('labClinicId', isEqualTo: labClinicId)
      .snapshots()
      .map(
        (s) => s.docs
            .map((d) => <String, dynamic>{
                  'orderId': d.id,
                  ...d.data(),
                })
            .toList(),
      );

  final teamStream = db
      .collection('users')
      .where('clinicId', isEqualTo: labClinicId)
      .snapshots()
      .map(
        (s) => s.docs
            .map((d) => <String, dynamic>{
                  'uid': d.id,
                  ...d.data(),
                })
            .toList(),
      );

  return _combine4(
    offeringsStream,
    packagesStream,
    ordersStream,
    teamStream,
  );
});


Stream<LabOwnerSnapshot> _combine4(
  Stream<List<Map<String, dynamic>>> a,
  Stream<List<Map<String, dynamic>>> b,
  Stream<List<Map<String, dynamic>>> c,
  Stream<List<Map<String, dynamic>>> d,
) {
  late StreamController<LabOwnerSnapshot> output;

  StreamSubscription<List<Map<String, dynamic>>>? subA;
  StreamSubscription<List<Map<String, dynamic>>>? subB;
  StreamSubscription<List<Map<String, dynamic>>>? subC;
  StreamSubscription<List<Map<String, dynamic>>>? subD;

  List<Map<String, dynamic>>? valueA;
  List<Map<String, dynamic>>? valueB;
  List<Map<String, dynamic>>? valueC;
  List<Map<String, dynamic>>? valueD;

  void emitIfReady() {
    if (valueA == null ||
        valueB == null ||
        valueC == null ||
        valueD == null) {
      return;
    }

    output.add(
      LabOwnerSnapshot(
        offerings: valueA!,
        packages: valueB!,
        orders: valueC!,
        teamMembers: valueD!,
      ),
    );
  }

  output = StreamController<LabOwnerSnapshot>(
    onListen: () {
      subA = a.listen(
        (value) {
          valueA = value;
          emitIfReady();
        },
        onError: output.addError,
      );

      subB = b.listen(
        (value) {
          valueB = value;
          emitIfReady();
        },
        onError: output.addError,
      );

      subC = c.listen(
        (value) {
          valueC = value;
          emitIfReady();
        },
        onError: output.addError,
      );

      subD = d.listen(
        (value) {
          valueD = value;
          emitIfReady();
        },
        onError: output.addError,
      );
    },
    onCancel: () async {
      await subA?.cancel();
      await subB?.cancel();
      await subC?.cancel();
      await subD?.cancel();
    },
  );

  return output.stream;
}

// ═══════════════════════════════════════════════════════════════════
// SCREEN
// ═══════════════════════════════════════════════════════════════════

class LabOwnerDashboard extends ConsumerWidget {
  const LabOwnerDashboard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentUserProvider);
    final snapshotAsync = ref.watch(labOwnerSnapshotProvider);

    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final currentUser = userAsync.valueOrNull;
    final canPractise = currentUser?.canPractise == true;
    final isOwner = currentUser?.role == UserRole.owner;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        title: Text(
          'Lab dashboard',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          // Primary navigation — switch to technician view
          if (isOwner && canPractise)
            IconButton(
              tooltip: 'Open lab dashboard',
              onPressed: () => context.go('/lab/tech'),
              icon: Icon(
                Icons.biotech_rounded,
                color: colors.onSurfaceVariant,
                size: 20,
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
                case 'refresh':
                  ref.invalidate(labOwnerSnapshotProvider);
                  break;
                case 'logout':
                  _confirmLogout(context);
                  break;
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'refresh',
                child: Row(
                  children: [
                    Icon(
                      Icons.refresh_rounded,
                      color: colors.onSurfaceVariant,
                      size: 18,
                    ),
                    const SizedBox(width: 12),
                    const Text('Refresh'),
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

          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: userAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          ),
          error: (e, _) => Center(child: Text('$e')),
          data: (user) {
            // During logout, user is null. Don't flash the empty state.
            if (user == null) {
              return const SizedBox.shrink();
            }

            final labClinicId = user.clinicId;

            if (labClinicId == null || labClinicId.isEmpty) {
              return const Center(
                child: Text('No lab linked to your account.'),
              );
            }

            return snapshotAsync.when(
              loading: () => Center(
                child: CircularProgressIndicator(
                  color: colors.primary,
                ),
              ),
              error: (e, _) => Center(child: Text('$e')),
              data: (snap) => RefreshIndicator(
                color: colors.primary,
                onRefresh: () async {
                  ref.invalidate(labOwnerSnapshotProvider);
                },
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    _header(context, user.name),
                    const SizedBox(height: 20),
                    _overviewCards(context, snap),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Account'),
                    const SizedBox(height: 8),
                    const SubscriptionCard(entityType: 'lab'),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Revenue — last 7 days'),
                    const SizedBox(height: 8),
                    _revenueChart(context, snap),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Order pipeline'),
                    const SizedBox(height: 8),
                    _pipelineChart(context, snap),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Top tests this month'),
                    const SizedBox(height: 8),
                    _topTests(context, snap),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Catalogue summary'),
                    const SizedBox(height: 8),
                    _catalogueSummary(context, snap),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Team'),
                    const SizedBox(height: 8),
                    _teamSummary(context, snap),
                    const SizedBox(height: 24),
                    const SectionHeader(title: 'Reports'),
                    const SizedBox(height: 8),
                    _reports(context, snap),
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

  // ═══════════════════════════════════════════════════════════════════
  // LOGOUT
  // ═══════════════════════════════════════════════════════════════════

  Future<void> _confirmLogout(BuildContext context) async {
    final colors = Theme.of(context).colorScheme;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) {
        final dialogTheme = Theme.of(dctx);
        final dialogColors = dialogTheme.colorScheme;

        return AlertDialog(
          backgroundColor: dialogColors.surface,
          title: Text(
            'Logout',
            style: dialogTheme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Are you sure you want to sign out?',
            style: dialogTheme.textTheme.bodyMedium?.copyWith(
              color: dialogColors.onSurfaceVariant,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: dialogColors.error,
                foregroundColor: dialogColors.onError,
              ),
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Logout'),
            ),
          ],
        );
      },
    );

    if (ok != true) return;

    try {
      await FirebaseAuth.instance.signOut();

      if (context.mounted &&
          GoRouterState.of(context).matchedLocation != '/login') {
        context.go('/login');
      }
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not sign out: $e'),
          backgroundColor: colors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // HEADER
  // ═══════════════════════════════════════════════════════════════════

  Widget _header(BuildContext context, String name) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
                name,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        RoleBadge(
          label: 'Lab owner',
          color: colors.tertiary,
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // OVERVIEW CARDS
  // ═══════════════════════════════════════════════════════════════════

  Widget _overviewCards(BuildContext context, LabOwnerSnapshot snap) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final cards = [
      (
        label: 'Total tests',
        value: '${snap.totalOfferings}',
        icon: Icons.science_rounded,
        color: colors.primary,
      ),
      (
        label: 'Total packages',
        value: '${snap.totalPackages}',
        icon: Icons.inventory_2_outlined,
        color: colors.tertiary,
      ),
      (
        label: "Today's orders",
        value: '${snap.todayOrders.length}',
        icon: Icons.receipt_long_rounded,
        color: colors.secondary,
      ),
      (
        label: "Today's collection",
        value: '₹${snap.todayCollected.toStringAsFixed(0)}',
        icon: Icons.currency_rupee_rounded,
        color: colors.primary,
      ),
    ];

    return Column(
      children: [
        Row(
          children: [
            Expanded(child: _statCard(context, cards[0])),
            const SizedBox(width: 12),
            Expanded(child: _statCard(context, cards[1])),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _statCard(context, cards[2])),
            const SizedBox(width: 12),
            Expanded(child: _statCard(context, cards[3])),
          ],
        ),
        const SizedBox(height: 12),
        GlassCard(
          borderColor: colors.error.withValues(alpha: 0.25),
          child: Row(
            children: [
              Icon(
                Icons.pending_actions_rounded,
                color: colors.error,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Pending collections',
                  style: textTheme.bodyMedium,
                ),
              ),
              Text(
                '₹${snap.pendingRevenue.toStringAsFixed(0)}',
                style: textTheme.titleLarge?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statCard(
    BuildContext context,
    ({
      String label,
      String value,
      IconData icon,
      Color color,
    }) c,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(c.icon, color: c.color, size: 20),
          const SizedBox(height: 8),
          Text(
            c.value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            c.label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // REVENUE BAR CHART
  // ═══════════════════════════════════════════════════════════════════

  Widget _revenueChart(BuildContext context, LabOwnerSnapshot snap) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final data = snap.lastSevenDays;

    final maxY = data.fold<double>(
          0,
          (m, d) => d.amount > m ? d.amount : m,
        ) *
        1.2;

    final yMax = maxY <= 0 ? 100.0 : maxY;

    return GlassCard(
      child: SizedBox(
        height: 220,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          child: BarChart(
            BarChartData(
              maxY: yMax,
              minY: 0,
              alignment: BarChartAlignment.spaceAround,
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: yMax / 4,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: colors.outlineVariant,
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    interval: yMax / 4,
                    getTitlesWidget: (v, _) => Text(
                      v >= 1000
                          ? '₹${(v / 1000).toStringAsFixed(0)}k'
                          : '₹${v.toStringAsFixed(0)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();

                      if (i < 0 || i >= data.length) {
                        return const SizedBox.shrink();
                      }

                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          DateFormat('EEE').format(data[i].day),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontSize: 10,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              barGroups: [
                for (var i = 0; i < data.length; i++)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: data[i].amount,
                        color: colors.primary,
                        width: 18,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // ORDER PIPELINE CHART
  // ═══════════════════════════════════════════════════════════════════

  Widget _pipelineChart(BuildContext context, LabOwnerSnapshot snap) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final slices = <({String label, int count, Color color})>[
      (
        label: 'New',
        count: snap.awaitingAcceptance,
        color: colors.tertiary,
      ),
      (
        label: 'In progress',
        count: snap.inProgress,
        color: colors.secondary,
      ),
      (
        label: 'Ready',
        count: snap.ready,
        color: colors.primary,
      ),
      (
        label: 'Delivered',
        count: snap.delivered,
        color: colors.onSurfaceVariant,
      ),
    ];

    final total = slices.fold<int>(0, (s, e) => s + e.count);

    return GlassCard(
      child: Row(
        children: [
          SizedBox(
            width: 140,
            height: 140,
            child: total == 0
                ? Center(
                    child: Text(
                      'No data',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  )
                : PieChart(
                    PieChartData(
                      sectionsSpace: 2,
                      centerSpaceRadius: 34,
                      sections: [
                        for (final s in slices)
                          if (s.count > 0)
                            PieChartSectionData(
                              value: s.count.toDouble(),
                              color: s.color,
                              title: '',
                              radius: 26,
                            ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final s in slices)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: s.color,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.label,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        Text(
                          '${s.count}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // TOP TESTS
  // ═══════════════════════════════════════════════════════════════════

  Widget _topTests(BuildContext context, LabOwnerSnapshot snap) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final list = snap.topTestsThisMonth;

    if (list.isEmpty) {
      return GlassCard(
        child: Text(
          'No orders this month yet.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    return GlassCard(
      child: Column(
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0)
              Divider(
                height: 16,
                color: colors.outlineVariant,
              ),
            Row(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${i + 1}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    list[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  '${list[i].count} orders',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // CATALOGUE SUMMARY
  // ═══════════════════════════════════════════════════════════════════

  Widget _catalogueSummary(BuildContext context, LabOwnerSnapshot snap) {
    final colors = Theme.of(context).colorScheme;

    return GlassCard(
      child: Row(
        children: [
          Expanded(
            child: _metric(
              context,
              'Active tests',
              '${snap.activeOfferings}',
              colors.primary,
            ),
          ),
          Expanded(
            child: _metric(
              context,
              'Inactive tests',
              '${snap.totalOfferings - snap.activeOfferings}',
              colors.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: _metric(
              context,
              'Active packages',
              '${snap.activePackages}',
              colors.tertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    String value,
    Color color,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // TEAM SUMMARY
  // ═══════════════════════════════════════════════════════════════════

  Widget _teamSummary(BuildContext context, LabOwnerSnapshot snap) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    int countRole(String role) => snap.teamMembers
        .where((m) => m['role']?.toString() == role)
        .length;

    final owner = countRole('owner');
    final lab = countRole('lab');
    final reception = countRole('receptionist');
    final total = snap.teamMembers.length;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$total team member${total == 1 ? '' : 's'}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const LabTeamScreen(),
                  ),
                ),
                child: Text(
                  'Manage',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _teamChip(context, 'Owner', owner, colors.tertiary),
              _teamChip(context, 'Technician', lab, colors.secondary),
              _teamChip(context, 'Reception', reception, colors.tertiary),
            ],
          ),
        ],
      ),
    );
  }

  Widget _teamChip(
    BuildContext context,
    String label,
    int count,
    Color color,
  ) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$label · $count',
        style: theme.textTheme.bodySmall?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // REPORTS
  // ═══════════════════════════════════════════════════════════════════

  Widget _reports(BuildContext context, LabOwnerSnapshot snap) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        _reportTile(
          context: context,
          icon: Icons.table_chart_outlined,
          color: colors.secondary,
          title: 'Download orders (CSV)',
          subtitle: 'All orders with patient, test, price, status',
          onTap: () => _exportOrdersCsv(context, snap),
        ),
        const SizedBox(height: 8),
        _reportTile(
          context: context,
          icon: Icons.receipt_long_outlined,
          color: colors.primary,
          title: 'Download revenue (CSV)',
          subtitle: 'Last 7 days, daily collected amounts',
          onTap: () => _exportRevenueCsv(context, snap),
        ),
        const SizedBox(height: 8),
        _reportTile(
          context: context,
          icon: Icons.science_outlined,
          color: colors.tertiary,
          title: 'Download catalogue (CSV)',
          subtitle: 'Active + inactive tests and packages',
          onTap: () => _exportCatalogueCsv(context, snap),
        ),
        const SizedBox(height: 8),
        _reportTile(
          context: context,
          icon: Icons.print_outlined,
          color: colors.tertiary,
          title: 'Print summary',
          subtitle: 'Preview daily summary and print',
          onTap: () => _openPrintPreview(context, snap),
        ),
      ],
    );
  }

  Widget _reportTile({
    required BuildContext context,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  color: color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium,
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
                Icons.download_rounded,
                color: colors.onSurfaceVariant,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════
  // CSV EXPORTS
  // ═══════════════════════════════════════════════════════════════════

  Future<void> _exportOrdersCsv(
    BuildContext context,
    LabOwnerSnapshot snap,
  ) async {
    final buf = StringBuffer();

    buf.writeln(
      'OrderID,Patient,PatientID,Tests,Billable,PaymentStatus,Status,OrderedAt',
    );

    for (final o in snap.orders) {
      final tests = (o['tests'] as List? ?? const [])
          .map((t) {
            if (t is Map) {
              return (t['code'] ?? t['name'] ?? '').toString();
            }
            return t.toString();
          })
          .where((s) => s.isNotEmpty)
          .join(' | ');

      final ordered = o['orderedAt'];

      final when = ordered is Timestamp
          ? DateFormat('yyyy-MM-dd HH:mm').format(ordered.toDate())
          : '';

      buf.writeln([
        _csv((o['orderId'] ?? '').toString()),
        _csv((o['patientName'] ?? '').toString()),
        _csv((o['patientId'] ?? '').toString()),
        _csv(tests),
        (o['billableAmount'] as num?)?.toStringAsFixed(2) ?? '',
        _csv((o['paymentStatus'] ?? '').toString()),
        _csv((o['status'] ?? '').toString()),
        _csv(when),
      ].join(','));
    }

    await _writeAndNotify(
      context,
      'orders',
      buf.toString(),
    );
  }

  Future<void> _exportRevenueCsv(
    BuildContext context,
    LabOwnerSnapshot snap,
  ) async {
    final buf = StringBuffer();

    buf.writeln('Date,Collected');

    for (final d in snap.lastSevenDays) {
      buf.writeln(
        '${DateFormat('yyyy-MM-dd').format(d.day)},'
        '${d.amount.toStringAsFixed(2)}',
      );
    }

    await _writeAndNotify(
      context,
      'revenue',
      buf.toString(),
    );
  }

  Future<void> _exportCatalogueCsv(
    BuildContext context,
    LabOwnerSnapshot snap,
  ) async {
    final buf = StringBuffer();

    buf.writeln('Type,Code,Name,Category,MRP,OfferPrice,Active');

    for (final o in snap.offerings) {
      final isLocal = o['isLocal'] == true;

      final code = isLocal
          ? (o['localCode'] ?? '').toString()
          : '';

      final name = isLocal
          ? (o['localName'] ?? '').toString()
          : '';

      buf.writeln([
        'Offering',
        _csv(code),
        _csv(name),
        _csv((o['localCategory'] ?? '').toString()),
        (o['mrp'] as num?)?.toStringAsFixed(2) ?? '',
        (o['offerPrice'] as num?)?.toStringAsFixed(2) ?? '',
        (o['active'] == true).toString(),
      ].join(','));
    }

    for (final p in snap.packages) {
      buf.writeln([
        'Package',
        '',
        _csv((p['name'] ?? '').toString()),
        '',
        (p['computedMrp'] as num?)?.toStringAsFixed(2) ?? '',
        (p['computedOfferPrice'] as num?)?.toStringAsFixed(2) ?? '',
        (p['active'] == true).toString(),
      ].join(','));
    }

    await _writeAndNotify(
      context,
      'catalogue',
      buf.toString(),
    );
  }

  String _csv(String s) {
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }

    return s;
  }

  Future<void> _writeAndNotify(
    BuildContext context,
    String baseName,
    String content,
  ) async {
    final colors = Theme.of(context).colorScheme;

    try {
      final dir = await getApplicationDocumentsDirectory();

      final name =
          '${baseName}_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';

      final file = File('${dir.path}/$name');

      await file.writeAsString(content);

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved to ${file.path}'),
          backgroundColor: colors.primary,
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: colors.error,
        ),
      );
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // PRINT PREVIEW
  // ═══════════════════════════════════════════════════════════════════

  void _openPrintPreview(
    BuildContext context,
    LabOwnerSnapshot snap,
  ) {
    showDialog<void>(
      context: context,
      builder: (dctx) {
        final dialogTheme = Theme.of(dctx);
        final colors = dialogTheme.colorScheme;

        return AlertDialog(
          backgroundColor: colors.surfaceContainerLow,
          title: Text(
            'Print preview',
            style: dialogTheme.textTheme.titleLarge,
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Daily summary',
                  style: dialogTheme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  DateFormat('EEEE, d MMM yyyy').format(DateTime.now()),
                  style: dialogTheme.textTheme.bodySmall,
                ),
                Divider(
                  height: 20,
                  color: colors.outlineVariant,
                ),
                _previewRow(
                  dctx,
                  "Today's orders",
                  '${snap.todayOrders.length}',
                ),
                _previewRow(
                  dctx,
                  "Today's collection",
                  '₹${snap.todayCollected.toStringAsFixed(0)}',
                ),
                _previewRow(
                  dctx,
                  'Pending collections',
                  '₹${snap.pendingRevenue.toStringAsFixed(0)}',
                ),
                Divider(
                  height: 20,
                  color: colors.outlineVariant,
                ),
                _previewRow(
                  dctx,
                  'Awaiting acceptance',
                  '${snap.awaitingAcceptance}',
                ),
                _previewRow(
                  dctx,
                  'In progress',
                  '${snap.inProgress}',
                ),
                _previewRow(
                  dctx,
                  'Ready',
                  '${snap.ready}',
                ),
                _previewRow(
                  dctx,
                  'Delivered',
                  '${snap.delivered}',
                ),
                Divider(
                  height: 20,
                  color: colors.outlineVariant,
                ),
                Text(
                  'Top tests this month',
                  style: dialogTheme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                if (snap.topTestsThisMonth.isEmpty)
                  Text(
                    'No orders yet.',
                    style: dialogTheme.textTheme.bodySmall,
                  )
                else
                  for (final t in snap.topTestsThisMonth)
                    _previewRow(
                      dctx,
                      t.name,
                      '${t.count}',
                    ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx),
              child: const Text('Close'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
              onPressed: () {
                Navigator.pop(dctx);

                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text(
                      'Print sent to default printer',
                    ),
                    backgroundColor: colors.primary,
                  ),
                );
              },
              icon: const Icon(
                Icons.print_rounded,
                size: 18,
              ),
              label: const Text('Print'),
            ),
          ],
        );
      },
    );
  }

  Widget _previewRow(
    BuildContext context,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}