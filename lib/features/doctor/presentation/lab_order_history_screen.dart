
// lib/features/doctor/presentation/lab_order_history_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/router.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';

class LabOrderHistoryScreen extends ConsumerStatefulWidget {
  final String? patientDocId;

  const LabOrderHistoryScreen({
    super.key,
    this.patientDocId,
  });

  @override
  ConsumerState<LabOrderHistoryScreen> createState() =>
      _LabOrderHistoryScreenState();
}

class _LabOrderHistoryScreenState
    extends ConsumerState<LabOrderHistoryScreen> {
  // Filters
  String? _labClinicId;
  Set<LabOrderStatus> _statuses = {};
  DateTimeRange? _range;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final userAsync = ref.watch(currentUserProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Lab order history'),
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          IconButton(
            tooltip: 'Clear filters',
            onPressed: _hasFilters ? _clearFilters : null,
            icon: const Icon(Icons.filter_alt_off_outlined),
          ),
        ],
      ),
      body: userAsync.when(
        loading: () {
          debugPrint('[LAB HISTORY] Current user is LOADING');

          return Center(
            child: CircularProgressIndicator(
              color: colors.primary,
            ),
          );
        },
        error: (e, stack) {
          debugPrint('[LAB HISTORY] CURRENT USER ERROR: $e');
          debugPrint('$stack');

          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Unable to load current user: $e',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
        data: (user) {
          if (user == null) {
            debugPrint('[LAB HISTORY] Current user is NULL');

            return Center(
              child: Text(
                'Please sign in to view lab orders.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            );
          }

          debugPrint('[LAB HISTORY] Current user loaded: ${user.uid}');

          // Pass role into the filter key so the provider can pick
          // the right source stream (clinic-wide vs doctor-personal).
          final AsyncValue<List<LabOrderModel>> async = ref.watch(
            _filteredOrdersProvider((
              doctorDocId: user.uid,
              clinicId: user.clinicId ?? '',
              role: user.role.name,
              labClinicId: _labClinicId,
              statusesCsv: _statuses.map((s) => s.name).join(','),
              from: _range?.start,
              to: _range?.end,
            )),
          );

          return Column(
            children: [
              _filterBar(user.clinicId ?? ''),
              Divider(
                height: 1,
                color: colors.outlineVariant,
              ),
              Expanded(
                child: async.when(
                  loading: () {
                    debugPrint(
                      '[LAB HISTORY] Orders provider is LOADING',
                    );

                    return Center(
                      child: CircularProgressIndicator(
                        color: colors.primary,
                      ),
                    );
                  },
                  error: (e, stack) {
                    debugPrint(
                      '[LAB HISTORY] PROVIDER ERROR: $e',
                    );
                    debugPrint(
                      '[LAB HISTORY] STACK TRACE: $stack',
                    );

                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Lab orders error: $e',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.error,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  },
                  data: (orders) {
                    debugPrint(
                      '[LAB HISTORY] Provider reached DATA state',
                    );
                    debugPrint(
                      '[LAB HISTORY] Signed-in UID: ${user.uid}',
                    );
                    debugPrint(
                      '[LAB HISTORY] Signed-in role: ${user.role}',
                    );
                    debugPrint(
                      '[LAB HISTORY] Signed-in clinic: ${user.clinicId}',
                    );

                    // Debug output reflects the actual query mode.
                    final roleName = user.role.name;
                    final queryMode =
                        (roleName == 'owner' ||
                                roleName == 'receptionist' ||
                                roleName == 'lab')
                            ? 'clinic-wide '
                                '(patientClinicId=${user.clinicId})'
                            : 'doctor '
                                '(doctorDocId=${user.uid})';

                    debugPrint(
                      '[LAB HISTORY] Query mode: $queryMode',
                    );

                    debugPrint(
                      '[LAB HISTORY] Lab filter: $_labClinicId',
                    );
                    debugPrint(
                      '[LAB HISTORY] Status filters: '
                      '${_statuses.map((s) => s.name).toList()}',
                    );
                    debugPrint(
                      '[LAB HISTORY] Date range: $_range',
                    );
                    debugPrint(
                      '[LAB HISTORY] Orders returned: ${orders.length}',
                    );

                    for (final o in orders) {
                      debugPrint(
                        '[LAB HISTORY] ${o.docId} | '
                        'doctor=${o.doctorDocId} | '
                        'lab=${o.labName} | '
                        'status=${o.statusLabel} | '
                        'tests=${o.tests.length} | '
                        'summary="${o.testsSummary}"',
                      );
                    }

                    debugPrint(
                      '[LAB HISTORY] END DATA DEBUG',
                    );

                    if (orders.isEmpty) {
                      return const EmptyState(
                        icon: Icons.history_rounded,
                        title: 'No orders match',
                        subtitle:
                            'Adjust filters or create a new lab order.',
                      );
                    }

                    return ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: orders.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        return _HistoryRow(
                          order: orders[index],
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get _hasFilters =>
      _labClinicId != null ||
      _statuses.isNotEmpty ||
      _range != null;

  void _clearFilters() {
    setState(() {
      _labClinicId = null;
      _statuses.clear();
      _range = null;
    });
  }

  Widget _filterBar(String clinicId) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final labsAsync = ref.watch(
      _linkedLabsProvider(clinicId),
    );

    return Container(
      color: colors.surface,
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: lab selector and date range.
          Row(
            children: [
              Expanded(
                child: labsAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (labs) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.outlineVariant,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        value: _labClinicId,
                        isExpanded: true,
                        hint: Text(
                          'All labs',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        dropdownColor: colors.surfaceContainerHighest,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurface,
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All labs'),
                          ),
                          ...labs.map(
                            (lab) => DropdownMenuItem<String?>(
                              value: lab['labClinicId'] as String,
                              child: Text(
                                lab['labName'] as String,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (value) {
                          setState(() {
                            _labClinicId = value;
                          });
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _pickDateRange,
                icon: const Icon(
                  Icons.calendar_today_rounded,
                  size: 16,
                ),
                label: Text(
                  _range == null
                      ? 'Any date'
                      : '${DateFormat('dd MMM').format(_range!.start)}'
                          ' – '
                          '${DateFormat('dd MMM').format(_range!.end)}',
                  style: theme.textTheme.labelSmall,
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _range == null
                      ? colors.onSurfaceVariant
                      : colors.primary,
                  side: BorderSide(
                    color: _range == null
                        ? colors.outlineVariant
                        : colors.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Row 2: status filters.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: LabOrderStatus.values
                  .where(
                    (status) => status != LabOrderStatus.unknown,
                  )
                  .map((status) {
                final selected = _statuses.contains(status);

                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(
                      _statusLabel(status),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: selected
                            ? colors.onPrimary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                    selected: selected,
                    onSelected: (value) {
                      setState(() {
                        if (value) {
                          _statuses.add(status);
                        } else {
                          _statuses.remove(status);
                        }
                      });
                    },
                    selectedColor: colors.primary,
                    backgroundColor: colors.surfaceContainerHighest,
                    side: BorderSide(
                      color: selected
                          ? colors.primary
                          : colors.outlineVariant,
                    ),
                    checkmarkColor: colors.onPrimary,
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDateRange() async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(
        const Duration(days: 365),
      ),
      lastDate: DateTime.now(),
      initialDateRange: _range,
      builder: (context, child) {
        return Theme(
          data: theme.copyWith(
            colorScheme: colors,
            datePickerTheme: theme.datePickerTheme.copyWith(
              backgroundColor: colors.surface,
              headerBackgroundColor: colors.primary,
              headerForegroundColor: colors.onPrimary,
              rangeSelectionBackgroundColor:
                  colors.primary.withOpacity(.16),
            ),
          ),
          child: child!,
        );
      },
    );

    if (range != null && mounted) {
      setState(() {
        _range = range;
      });
    }
  }

  String _statusLabel(LabOrderStatus status) {
    switch (status) {
      case LabOrderStatus.ordered:
        return 'Ordered';
      case LabOrderStatus.accepted:
        return 'Accepted';
      case LabOrderStatus.sampleCollected:
        return 'Sample collected';
      case LabOrderStatus.processing:
        return 'Processing';
      case LabOrderStatus.ready:
        return 'Ready';
      case LabOrderStatus.delivered:
        return 'Delivered';
      case LabOrderStatus.cancelled:
        return 'Cancelled';
      case LabOrderStatus.noShow:
        return 'No-show';
      case LabOrderStatus.unknown:
        return '';
    }
  }
}

// -----------------------------------------------------------------
// Filtered orders provider
// -----------------------------------------------------------------

typedef _FilterKey = ({
  String doctorDocId,
  String clinicId,
  String role,
  String? labClinicId,
  String statusesCsv,
  DateTime? from,
  DateTime? to,
});

final _filteredOrdersProvider = StreamProvider.autoDispose
    .family<List<LabOrderModel>, _FilterKey>((ref, key) {
  // Parse the CSV back into a Set of statuses.
  final statusSet = key.statusesCsv.isEmpty
      ? const <LabOrderStatus>{}
      : key.statusesCsv
          .split(',')
          .map(
            (s) => LabOrderStatus.values.firstWhere(
              (e) => e.name == s,
              orElse: () => LabOrderStatus.unknown,
            ),
          )
          .toSet();

  final labService = ref.read(labServiceProvider);

  // Owner / receptionist / lab staff → clinic-wide.
  // Doctor / nurse → personal orders.
  final isClinicWide = key.role == 'owner' ||
      key.role == 'receptionist' ||
      key.role == 'lab';

  final Stream<List<LabOrderModel>> source = isClinicWide
      ? labService.watchClinicPatientOrders(
          patientClinicId: key.clinicId,
        )
      : labService.watchDoctorOrders(
          doctorDocId: key.doctorDocId,
        );

  return source.map((orders) {
    var list = orders;

    if (key.labClinicId != null && key.labClinicId!.isNotEmpty) {
      list = list
          .where((o) => o.labClinicId == key.labClinicId)
          .toList();
    }

    if (statusSet.isNotEmpty) {
      list = list
          .where((o) => statusSet.contains(o.status))
          .toList();
    }

    if (key.from != null) {
      list = list
          .where(
            (o) =>
                o.orderedAt != null &&
                !o.orderedAt!.isBefore(key.from!),
          )
          .toList();
    }

    if (key.to != null) {
      final endOfDay = DateTime(
        key.to!.year,
        key.to!.month,
        key.to!.day,
        23,
        59,
        59,
      );

      list = list
          .where(
            (o) =>
                o.orderedAt != null &&
                !o.orderedAt!.isAfter(endOfDay),
          )
          .toList();
    }

    return list;
  });
});

final _linkedLabsProvider =
    StreamProvider.autoDispose
        .family<List<Map<String, dynamic>>, String>(
  (ref, clinicId) {
    if (clinicId.isEmpty) {
      debugPrint(
        '[LAB HISTORY] Clinic ID is empty; skipping linked labs query.',
      );
      return const Stream.empty();
    }

    return ref
        .read(labServiceProvider)
        .watchLinkedLabs(clinicId);
  },
);

// -----------------------------------------------------------------
// History row and detail sheet
// -----------------------------------------------------------------

class _HistoryRow extends StatelessWidget {
  final LabOrderModel order;

  const _HistoryRow({
    required this.order,
  });

  Color _statusColor(ColorScheme colors) {
    switch (order.status) {
      case LabOrderStatus.ordered:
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

      case LabOrderStatus.unknown:
        return colors.onSurfaceVariant;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final statusColor = _statusColor(colors);

    return GlassCard(
      borderColor: statusColor.withOpacity(0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openDetail(context, order),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      order.testsSummary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withOpacity(.13),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      order.statusLabel,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${order.patientName} • ${order.labName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (order.orderedAt != null) ...[
                const SizedBox(height: 3),
                Text(
                  DateFormat('EEE, dd MMM yyyy • hh:mm a')
                      .format(order.orderedAt!),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openDetail(BuildContext context, LabOrderModel order) {
    final colors = Theme.of(context).colorScheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (_) => _OrderDetailSheet(order: order),
    );
  }
}

class _OrderDetailSheet extends StatelessWidget {
  final LabOrderModel order;

  const _OrderDetailSheet({
    required this.order,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Lab order',
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Patient: ${order.patientName}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
            Text(
              'Lab: ${order.labName}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Tests',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            ...order.tests.map(
              (test) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Icon(
                      Icons.science_outlined,
                      color: colors.primary,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        test.label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (order.instructions != null &&
                order.instructions!.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Instructions',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                order.instructions!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ],
            if (order.referralNotes != null &&
                order.referralNotes!.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'Clinical notes',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                order.referralNotes!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'Timeline',
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            _timelineRow(context, 'Ordered', order.orderedAt),
            _timelineRow(context, 'Accepted', order.acceptedAt),
            _timelineRow(
              context,
              'Sample collected',
              order.sampleCollectedAt,
            ),
            _timelineRow(
              context,
              'Processing',
              order.processingStartedAt,
            ),
            _timelineRow(
              context,
              'Report ready',
              order.reportReadyAt,
            ),
            _timelineRow(context, 'Delivered', order.deliveredAt),
            if (order.cancelledAt != null)
              _timelineRow(context, 'Cancelled', order.cancelledAt),
            if (order.noShowAt != null)
              _timelineRow(context, 'No-show', order.noShowAt),
            if (order.reportUrl != null &&
                order.reportUrl!.isNotEmpty) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final url = Uri.tryParse(order.reportUrl!);

                    if (url != null) {
                      await launchUrl(
                        url,
                        mode: LaunchMode.externalApplication,
                      );
                    }
                  },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Open report'),
                ),
              ),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _timelineRow(
    BuildContext context,
    String label,
    DateTime? at,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            at == null
                ? Icons.radio_button_unchecked
                : Icons.radio_button_checked,
            size: 14,
            color: at == null
                ? colors.onSurfaceVariant
                : colors.tertiary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
          Text(
            at == null
                ? '—'
                : DateFormat('dd MMM • hh:mm a').format(at),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
