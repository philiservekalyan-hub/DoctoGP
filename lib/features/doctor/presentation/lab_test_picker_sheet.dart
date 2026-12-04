
// lib/features/doctor/presentation/lab_test_picker_sheet.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';

/// Canonical key for a test — normalized CODE only.
///
/// Codes are unique in `/tests` (enforced by `codeLower`), and
/// unlike names they don't change when an admin renames a test.
/// Using code alone keeps the key stable across edits and lets
/// other screens (`_labsForTestsProvider`) match offerings without
/// needing to parse the key.
String canonicalTestKey(String code) {
  return code
      .replaceAll('\u00A0', ' ')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ');
}

class AggregatedTest {
  final String code;
  final String name;
  final String category;
  final String sampleType;
  final bool fastingRequired;
  final int? turnaroundHours;
  final List<String> offeringLabIds;
  final List<String> offeringLabNames;

  AggregatedTest({
    required this.code,
    required this.name,
    required this.category,
    required this.sampleType,
    required this.fastingRequired,
    required this.turnaroundHours,
    required this.offeringLabIds,
    required this.offeringLabNames,
  });

  /// Stable identity — normalized code.
  String get key => canonicalTestKey(code);

  String get display => code.isEmpty ? name : '$code — $name';
}

class LabTestPickerSheet extends ConsumerStatefulWidget {
  final String clinicId;
  final List<String> preselectedKeys;

  const LabTestPickerSheet({
    super.key,
    required this.clinicId,
    this.preselectedKeys = const [],
  });

  @override
  ConsumerState<LabTestPickerSheet> createState() =>
      _LabTestPickerSheetState();
}

class _LabTestPickerSheetState
    extends ConsumerState<LabTestPickerSheet> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  final Set<String> _selectedKeys = {};

  List<AggregatedTest> _allTests = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedKeys.addAll(widget.preselectedKeys);
    _load();
  }

  Future<void> _load() async {
    try {
      final catalogs = await ref
          .read(labServiceProvider)
          .watchLinkedCatalogs(widget.clinicId)
          .first;

      final grouped = <String, AggregatedTest>{};

      for (final lab in catalogs) {
        for (final raw in lab.tests) {
          if (raw is! Map) continue;

          // Canonical offerings carry `code`; lab-local offerings
          // carry `localCode`. Fall back to whichever is present.
          final rawCode =
              (raw['code'] ?? raw['localCode'] ?? '').toString();
          final name =
              (raw['name'] ?? raw['localName'] ?? '').toString();

          final key = canonicalTestKey(rawCode);
          if (key.isEmpty) continue;

          final existing = grouped[key];

          if (existing != null) {
            if (!existing.offeringLabIds.contains(lab.labClinicId)) {
              existing.offeringLabIds.add(lab.labClinicId);
              existing.offeringLabNames.add(lab.labName);
            }
          } else {
            grouped[key] = AggregatedTest(
              code: rawCode,
              name: name,
              category: (raw['category'] ?? 'Other').toString(),
              sampleType: (raw['sampleType'] ?? 'Blood').toString(),
              fastingRequired: raw['fastingRequired'] == true,
              turnaroundHours: raw['turnaroundHours'] is num
                  ? (raw['turnaroundHours'] as num).toInt()
                  : null,
              offeringLabIds: [lab.labClinicId],
              offeringLabNames: [lab.labName],
            );
          }
        }
      }

      final list = grouped.values.toList()
        ..sort(
          (a, b) => a.display
              .toLowerCase()
              .compareTo(b.display.toLowerCase()),
        );

      if (mounted) {
        setState(() {
          _allTests = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<AggregatedTest> get _filtered {
    final q = _query.trim().toLowerCase();

    if (q.isEmpty) return _allTests;

    return _allTests.where((t) {
      final haystack =
          '${t.code} ${t.name} ${t.category} ${t.sampleType}'
              .toLowerCase();
      return haystack.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final filtered = _filtered;
    final selectedTests =
        _allTests.where((t) => _selectedKeys.contains(t.key)).toList();

    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) => Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(24),
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Select tests',
                      style: textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  if (_selectedKeys.isNotEmpty)
                    TextButton(
                      onPressed: () =>
                          setState(() => _selectedKeys.clear()),
                      child: const Text('Clear'),
                    ),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, selectedTests),
                    child: Text(
                      'Done (${_selectedKeys.length})',
                      style: TextStyle(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: 'Search by code, name, or category',
                  hintStyle: TextStyle(
                    color: colors.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (selectedTests.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: selectedTests.take(6).map((t) {
                      return Chip(
                        label: Text(
                          t.code.isEmpty ? t.name : t.code,
                          style: textTheme.labelSmall?.copyWith(
                            fontSize: 11,
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        backgroundColor:
                            colors.primary.withOpacity(0.13),
                        side: BorderSide(
                          color: colors.primary.withOpacity(0.25),
                        ),
                        deleteIcon: Icon(
                          Icons.close,
                          size: 12,
                          color: colors.primary,
                        ),
                        onDeleted: () => setState(
                          () => _selectedKeys.remove(t.key),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Divider(
              height: 1,
              color: colors.outlineVariant,
            ),
            Expanded(
              child: _loading
                  ? Center(
                      child: CircularProgressIndicator(
                        color: colors.primary,
                      ),
                    )
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Failed to load: $_error',
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.error,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? Center(
                              child: Text(
                                'No tests match your search',
                                style: textTheme.bodyMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            )
                          : ListView.builder(
                              controller: scrollController,
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length,
                              itemBuilder: (_, i) => Padding(
                                padding:
                                    const EdgeInsets.only(bottom: 8),
                                child: _TestRow(
                                  test: filtered[i],
                                  selected: _selectedKeys
                                      .contains(filtered[i].key),
                                  onToggle: () {
                                    setState(() {
                                      if (_selectedKeys
                                          .contains(filtered[i].key)) {
                                        _selectedKeys
                                            .remove(filtered[i].key);
                                      } else {
                                        _selectedKeys
                                            .add(filtered[i].key);
                                      }
                                    });
                                  },
                                ),
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TestRow extends StatelessWidget {
  final AggregatedTest test;
  final bool selected;
  final VoidCallback onToggle;

  const _TestRow({
    required this.test,
    required this.selected,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final statusColor =
        selected ? colors.primary : colors.outlineVariant;

    return GlassCard(
      borderColor: selected
          ? colors.primary.withOpacity(0.5)
          : colors.outlineVariant,
      padding: const EdgeInsets.all(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onToggle,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: selected,
              onChanged: (_) => onToggle(),
              activeColor: colors.primary,
              side: BorderSide(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    test.display,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${test.category} • ${test.sampleType}'
                    '${test.fastingRequired ? " • fasting" : ""}'
                    '${test.turnaroundHours != null ? " • ~${test.turnaroundHours}h" : ""}',
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Offered by ${test.offeringLabNames.join(", ")}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.tertiary,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
