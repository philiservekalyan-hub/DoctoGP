
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/lab_test_model.dart';
import '../../../core/services/canonical_test_service.dart';

/// Multi-select picker for adding canonical tests to a lab's catalogue.
///
/// Tests already present in the lab (`existingTestIds`) are rendered as
/// "ADDED", disabled, and excluded from selection so the user cannot
/// accidentally re-add them. A "Hide added" chip lets the user focus on
/// the tests they can still add.
class CanonicalTestPickerSheet extends ConsumerStatefulWidget {
  final String labClinicId;

  /// Canonical test IDs already in this lab's catalogue.
  final Set<String> existingTestIds;

  const CanonicalTestPickerSheet({
    super.key,
    required this.labClinicId,
    this.existingTestIds = const {},
  });

  @override
  ConsumerState<CanonicalTestPickerSheet> createState() =>
      _CanonicalTestPickerSheetState();
}

class _CanonicalTestPickerSheetState
    extends ConsumerState<CanonicalTestPickerSheet> {
  final _search = TextEditingController();
  final Set<String> _selected = {};
  String _query = '';
  LabTestCategory? _categoryFilter;
  bool _hideAdded = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final testsAsync = ref.watch(activeCanonicalTestsProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(24),
          ),
        ),
        child: Column(
          children: [
            // Handle bar
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Text(
                    'Add tests',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${_selected.length} selected · '
                    '${widget.existingTestIds.length} added',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Search
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _search,
                onChanged: (value) =>
                    setState(() => _query = value.trim()),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
                decoration: InputDecoration(
                  hintText: 'Search by code or name',
                  hintStyle: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(
                    Icons.search,
                    color: colors.onSurfaceVariant,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          color: colors.onSurfaceVariant,
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                        ),
                  filled: true,
                  fillColor: colors.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: colors.outlineVariant,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: colors.outlineVariant,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: colors.primary,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Category chips + Hide added
            _categoryChips(),
            const SizedBox(height: 8),
            Divider(
              height: 1,
              color: colors.outlineVariant,
            ),

            // Test list
            Expanded(
              child: testsAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(
                    color: colors.primary,
                  ),
                ),
                error: (error, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'Failed to load tests: $error',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
                data: (all) {
                  final filtered = _applyFilters(all);

                  if (filtered.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 48,
                              color: colors.onSurfaceVariant,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              all.isEmpty
                                  ? 'No tests in the master dictionary yet.\n'
                                      'Ask your admin to add some.'
                                  : _hideAdded &&
                                          _query.isEmpty &&
                                          _categoryFilter == null
                                      ? 'All tests in this category are already added.'
                                      : 'No tests match your search.',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.builder(
                    controller: scrollCtrl,
                    itemCount: filtered.length,
                    itemBuilder: (_, index) => _row(filtered[index]),
                  );
                },
              ),
            ),

            // Bottom action bar
            _bottomBar(),
          ],
        ),
      ),
    );
  }

  List<CanonicalTestModel> _applyFilters(
    List<CanonicalTestModel> all,
  ) {
    var list = all;

    if (_categoryFilter != null) {
      list = list
          .where((test) => test.category == _categoryFilter)
          .toList();
    }

    if (_query.isNotEmpty) {
      final query = _query.toLowerCase();
      list = list
          .where(
            (test) =>
                test.codeLower.contains(query) ||
                test.nameLower.contains(query),
          )
          .toList();
    }

    if (_hideAdded) {
      list = list
          .where(
            (test) =>
                !widget.existingTestIds.contains(test.testId),
          )
          .toList();
    }

    return list;
  }

  Widget _categoryChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          _chip(
            label: 'All',
            selected: _categoryFilter == null,
            onTap: () => setState(() => _categoryFilter = null),
          ),
          for (final category in LabTestCategory.values) ...[
            const SizedBox(width: 6),
            _chip(
              label: category.label,
              selected: _categoryFilter == category,
              onTap: () => setState(
                () => _categoryFilter = category,
              ),
            ),
          ],
          const SizedBox(width: 12),
          _chip(
            label: _hideAdded ? 'Hide added: on' : 'Hide added',
            selected: _hideAdded,
            onTap: () => setState(
              () => _hideAdded = !_hideAdded,
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryContainer
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? colors.primary
                : colors.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: selected
                ? colors.onPrimaryContainer
                : colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _row(CanonicalTestModel test) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final alreadyAdded =
        widget.existingTestIds.contains(test.testId);
    final isSelected = _selected.contains(test.testId);

    return CheckboxListTile(
      value: alreadyAdded || isSelected,
      // Already-added tests are disabled.
      onChanged: alreadyAdded
          ? null
          : (value) {
              setState(() {
                if (value == true) {
                  _selected.add(test.testId);
                } else {
                  _selected.remove(test.testId);
                }
              });
            },
      activeColor: colors.primary,
      checkColor: colors.onPrimary,
      controlAffinity: ListTileControlAffinity.leading,
      title: Row(
        children: [
          Expanded(
            child: Text(
              test.code.isEmpty
                  ? test.name
                  : '${test.code} — ${test.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: alreadyAdded
                    ? colors.onSurfaceVariant
                    : colors.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (alreadyAdded)
            Container(
              margin: const EdgeInsets.only(left: 8),
              padding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: colors.tertiaryContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'ADDED',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onTertiaryContainer,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
              ),
            ),
        ],
      ),
      subtitle: Text(
        '${test.category.label} • ${test.sampleType.label}'
        '${test.fastingRequired ? " • fasting" : ""}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SafeArea(
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: colors.outlineVariant,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _selected.isEmpty
                ? null
                : () => Navigator.of(context).pop(
                      _selected.toList(),
                    ),
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              disabledBackgroundColor:
                  colors.surfaceContainerHighest,
              disabledForegroundColor: colors.onSurfaceVariant,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              _selected.isEmpty
                  ? 'Select tests to add'
                  : 'Add ${_selected.length} test'
                      '${_selected.length == 1 ? "" : "s"}',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
