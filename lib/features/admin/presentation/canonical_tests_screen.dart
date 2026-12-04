
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/lab_test_model.dart';
import '../../../core/services/canonical_test_service.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import 'create_canonical_test_screen.dart';

class CanonicalTestsScreen extends ConsumerStatefulWidget {
  const CanonicalTestsScreen({super.key});

  @override
  ConsumerState<CanonicalTestsScreen> createState() =>
      _CanonicalTestsScreenState();
}

class _CanonicalTestsScreenState
    extends ConsumerState<CanonicalTestsScreen> {
  final _searchCtrl = TextEditingController();

  String _query = '';
  LabTestCategory? _categoryFilter;
  bool _showInactive = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final testsAsync = ref.watch(allCanonicalTestsProvider);

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: ClinicAppBar(
        title: 'Test catalogue',
        showBackButton: true,
        extraActions: [
          IconButton(
            tooltip: _showInactive ? 'Hide inactive' : 'Show inactive',
            icon: Icon(
              _showInactive
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
              color: colorScheme.onSurfaceVariant,
              size: 20,
            ),
            onPressed: () {
              setState(() => _showInactive = !_showInactive);
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        onPressed: () => _openCreate(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New test'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) {
                  setState(() => _query = v.trim());
                },
                decoration: InputDecoration(
                  hintText: 'Search by code or name',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _categoryChips(),
            const SizedBox(height: 8),
            Divider(
              height: 1,
              color: colorScheme.outlineVariant,
            ),
            Expanded(
              child: testsAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(
                    color: colorScheme.primary,
                  ),
                ),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Failed: $e',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ),
                ),
                data: (all) {
                  final filtered = _applyFilters(all);

                  if (filtered.isEmpty) {
                    return EmptyState(
                      icon: Icons.science_outlined,
                      title: all.isEmpty
                          ? 'No tests in the catalogue'
                          : 'No tests match these filters',
                      subtitle: all.isEmpty
                          ? 'Tap "New test" to create the first entry.'
                          : 'Try clearing the search or filter.',
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 8),
                    itemBuilder: (_, i) =>
                        _testRow(context, filtered[i]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<CanonicalTestModel> _applyFilters(
    List<CanonicalTestModel> all,
  ) {
    var list = all;

    if (!_showInactive) {
      list = list.where((t) => t.active).toList();
    }

    if (_categoryFilter != null) {
      list = list
          .where((t) => t.category == _categoryFilter)
          .toList();
    }

    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();

      list = list
          .where((t) =>
              t.codeLower.contains(q) ||
              t.nameLower.contains(q))
          .toList();
    }

    // Alphabetical by code.
    list = [...list]..sort((a, b) => a.code.compareTo(b.code));

    return list;
  }

  Widget _categoryChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _chip(
            label: 'All',
            selected: _categoryFilter == null,
            onTap: () => setState(() => _categoryFilter = null),
          ),
          for (final c in LabTestCategory.values) ...[
            const SizedBox(width: 6),
            _chip(
              label: c.label,
              selected: _categoryFilter == c,
              onTap: () => setState(() => _categoryFilter = c),
            ),
          ],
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
    final colorScheme = theme.colorScheme;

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
              ? colorScheme.secondaryContainer
              : colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected
                ? colorScheme.secondary
                : colorScheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: selected
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _testRow(BuildContext context, CanonicalTestModel t) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final inactive = !t.active;

    return Opacity(
      opacity: inactive ? 0.55 : 1,
      child: GlassCard(
        borderColor: inactive
            ? colorScheme.outlineVariant.withOpacity(0.6)
            : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openEdit(context, t),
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
                        color: colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        t.code,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (inactive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          'Inactive',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    PopupMenuButton<String>(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        size: 18,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onSelected: (v) async {
                        final svc =
                            ref.read(canonicalTestServiceProvider);

                        switch (v) {
                          case 'edit':
                            _openEdit(context, t);
                            break;

                          case 'toggle':
                            if (inactive) {
                              await svc.reactivate(t.testId);
                            } else {
                              await svc.deactivate(t.testId);
                            }
                            break;

                          case 'delete':
                            await _confirmDelete(context, t);
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: ListTile(
                            leading: Icon(
                              Icons.edit_rounded,
                              size: 18,
                            ),
                            title: Text('Edit'),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'toggle',
                          child: ListTile(
                            leading: Icon(
                              inactive
                                  ? Icons.restore_rounded
                                  : Icons.visibility_off_rounded,
                              size: 18,
                            ),
                            title: Text(
                              inactive ? 'Reactivate' : 'Deactivate',
                            ),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: ListTile(
                            leading: Icon(
                              Icons.delete_forever_rounded,
                              size: 18,
                              color: colorScheme.error,
                            ),
                            title: Text(
                              'Delete',
                              style: TextStyle(
                                color: colorScheme.error,
                              ),
                            ),
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.category_rounded,
                      size: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      t.category.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Icon(
                      Icons.science_outlined,
                      size: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      t.sampleType.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (t.fastingRequired) ...[
                      const SizedBox(width: 10),
                      Icon(
                        Icons.no_food_rounded,
                        size: 12,
                        color: colorScheme.tertiary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Fasting',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.tertiary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openCreate(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const CreateCanonicalTestScreen(),
      ),
    );
  }

  void _openEdit(BuildContext context, CanonicalTestModel t) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CreateCanonicalTestScreen(existing: t),
      ),
    );
  }

  // Delete flow.

  Future<void> _confirmDelete(
    BuildContext context,
    CanonicalTestModel t,
  ) async {
    final service = ref.read(canonicalTestServiceProvider);
    final colorScheme = Theme.of(context).colorScheme;

    // 1. Brief loader while checking Firestore references.
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Center(
        child: CircularProgressIndicator(
          color: colorScheme.primary,
        ),
      ),
    );

    late final ({
      bool referenced,
      int totalRefs,
      Map<String, int> byCollection,
    }) refs;

    try {
      refs = await service.checkReferences(t.testId);
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Reference check failed: $e'),
          ),
        );
      }
      return;
    }

    if (!context.mounted) return;

    Navigator.of(context, rootNavigator: true).pop();

    // 2a. Test is referenced: offer Edit or Deactivate.
    if (refs.referenced) {
      final usage = refs.byCollection.entries
          .map((e) => '• ${e.key}: ${e.value}')
          .join('\n');

      final action = await showDialog<String>(
        context: context,
        builder: (ctx) {
          final dialogColors = Theme.of(ctx).colorScheme;

          return AlertDialog(
            title: const Text('Cannot delete'),
            content: Text(
              '"${t.code} — ${t.name}" is already used:\n\n'
              '$usage\n\n'
              'Deleting it would break those records. You can deactivate '
              'it instead — it will be hidden from new selections but '
              'kept for history.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'edit'),
                child: const Text('Edit instead'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: dialogColors.tertiary,
                  foregroundColor: dialogColors.onTertiary,
                ),
                onPressed: () => Navigator.pop(ctx, 'deactivate'),
                child: const Text('Deactivate'),
              ),
            ],
          );
        },
      );

      if (action == 'edit' && context.mounted) {
        _openEdit(context, t);
      } else if (action == 'deactivate') {
        await service.deactivate(t.testId);

        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Test deactivated'),
            ),
          );
        }
      }

      return;
    }

    // 2b. Test is not referenced: confirm permanent deletion.
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dialogColors = Theme.of(ctx).colorScheme;

        return AlertDialog(
          title: const Text('Delete test?'),
          content: Text(
            '"${t.code} — ${t.name}"\n\n'
            'This test is not used by any lab, so it can be safely '
            'removed.\n\nThis cannot be undone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: dialogColors.error,
                foregroundColor: dialogColors.onError,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (ok != true) return;

    try {
      await service.hardDelete(t.testId);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Test deleted'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete failed: $e'),
          ),
        );
      }
    }
  }
}
