
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';

class LinkManagementScreen extends ConsumerStatefulWidget {
  const LinkManagementScreen({super.key});

  @override
  ConsumerState<LinkManagementScreen> createState() =>
      _LinkManagementScreenState();
}

class _LinkManagementScreenState
    extends ConsumerState<LinkManagementScreen> {
  String _mode = 'clinicToLab'; // or 'labToClinic'
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Link management'),
      ),
      body: Column(
        children: [
          _modeToggle(),
          Divider(
            height: 1,
            color: colors.outlineVariant,
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _modeToggle() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      color: colors.surfaceContainerLow,
      child: Row(
        children: [
          Expanded(
            child: ChoiceChip(
              label: const Text('Clinic → Labs'),
              selected: _mode == 'clinicToLab',
              selectedColor: colors.primaryContainer,
              backgroundColor: colors.surface,
              side: BorderSide(
                color: _mode == 'clinicToLab'
                    ? colors.primary
                    : colors.outlineVariant,
              ),
              labelStyle: theme.textTheme.labelMedium?.copyWith(
                color: _mode == 'clinicToLab'
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
              onSelected: (_) {
                setState(() {
                  _mode = 'clinicToLab';
                  _selectedId = null;
                });
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ChoiceChip(
              label: const Text('Lab → Clinics'),
              selected: _mode == 'labToClinic',
              selectedColor: colors.primaryContainer,
              backgroundColor: colors.surface,
              side: BorderSide(
                color: _mode == 'labToClinic'
                    ? colors.primary
                    : colors.outlineVariant,
              ),
              labelStyle: theme.textTheme.labelMedium?.copyWith(
                color: _mode == 'labToClinic'
                    ? colors.onPrimaryContainer
                    : colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
              onSelected: (_) {
                setState(() {
                  _mode = 'labToClinic';
                  _selectedId = null;
                });
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    final sourceType = _mode == 'clinicToLab' ? 'clinic' : 'lab';
    final targetType = _mode == 'clinicToLab' ? 'lab' : 'clinic';

    final sourceAsync = ref.watch(_entitiesProvider(sourceType));

    return sourceAsync.when(
      loading: () => const Center(
        child: CircularProgressIndicator(),
      ),
      error: (e, _) => _errorView(e),
      data: (sources) {
        if (sources.isEmpty) {
          return EmptyState(
            icon: _mode == 'clinicToLab'
                ? Icons.local_hospital_outlined
                : Icons.science_outlined,
            title: 'No ${sourceType}s yet',
            subtitle:
                'Create a $sourceType first from the Create Entity screen.',
          );
        }

        if (_selectedId == null) {
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: sources.length,
            separatorBuilder: (_, __) =>
                const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final entity = sources[i];

              return _entityTile(entity);
            },
          );
        }

        final source = sources.firstWhere(
          (e) => e['id'] == _selectedId,
        );

        return _sourceDetail(source, targetType);
      },
    );
  }

  Widget _entityTile(Map<String, dynamic> entity) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          setState(() {
            _selectedId = entity['id'] as String;
          });
        },
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _mode == 'clinicToLab'
                      ? Icons.local_hospital_outlined
                      : Icons.science_outlined,
                  color: colors.onPrimaryContainer,
                  size: 20,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (entity['name'] ?? 'Unnamed').toString(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      (entity['clinicCode'] ?? '').toString(),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _errorView(Object error) {
    final colors = Theme.of(context).colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          error.toString(),
          textAlign: TextAlign.center,
          style: TextStyle(color: colors.error),
        ),
      ),
    );
  }

  Widget _sourceDetail(
    Map<String, dynamic> source,
    String targetType,
  ) {
    final colors = Theme.of(context).colorScheme;

    final sourceId = source['id'] as String;
    final sourceName = (source['name'] ?? 'Entity').toString();
    final isClinicToLab = _mode == 'clinicToLab';

    final linkedAsync = isClinicToLab
        ? ref.watch(_linkedLabsProvider(sourceId))
        : ref.watch(_linkedClinicsProvider(sourceId));

    return Column(
      children: [
        Container(
          color: colors.surfaceContainerLow,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'Back to entities',
                onPressed: () {
                  setState(() => _selectedId = null);
                },
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sourceName,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    Text(
                      isClinicToLab
                          ? 'Manage labs linked to this clinic'
                          : 'Manage clinics linked to this lab',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Divider(
          height: 1,
          color: colors.outlineVariant,
        ),
        Expanded(
          child: linkedAsync.when(
            loading: () => const Center(
              child: CircularProgressIndicator(),
            ),
            error: (e, _) => _errorView(e),
            data: (linked) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SectionHeader(
                  title: 'Linked ${targetType}s (${linked.length})',
                ),
                const SizedBox(height: 8),
                ...linked.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _linkedRow(
                      item,
                      source,
                      isClinicToLab,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => _addLinkDialog(
                    source,
                    targetType,
                    linked,
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: Text('Link a $targetType'),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _linkedRow(
    Map<String, dynamic> linked,
    Map<String, dynamic> source,
    bool isClinicToLab,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final displayName = isClinicToLab
        ? (linked['labName'] ?? 'Lab').toString()
        : (linked['clinicName'] ?? 'Clinic').toString();

    final linkedId = isClinicToLab
        ? linked['labClinicId'] as String
        : linked['clinicId'] as String;

    return GlassCard(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colors.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.link_rounded,
                color: colors.onSecondaryContainer,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                displayName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
            IconButton(
              icon: Icon(
                Icons.link_off_rounded,
                color: colors.error,
                size: 20,
              ),
              tooltip: 'Unlink',
              onPressed: () => _unlink(
                source,
                linkedId,
                isClinicToLab,
                displayName,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _unlink(
    Map<String, dynamic> source,
    String linkedId,
    bool isClinicToLab,
    String linkedName,
  ) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Unlink ${isClinicToLab ? 'lab' : 'clinic'}',
        ),
        content: Text(
          'Remove the link between '
          '"${(source['name'] ?? '').toString()}" and "$linkedName"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Unlink'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      final service = ref.read(labServiceProvider);

      if (isClinicToLab) {
        await service.unlinkClinicAndLab(
          clinicId: source['id'] as String,
          labClinicId: linkedId,
        );
      } else {
        // In lab → clinic mode, source is the lab and linkedId is the clinic.
        await service.unlinkClinicAndLab(
          clinicId: linkedId,
          labClinicId: source['id'] as String,
        );
      }

      if (mounted) {
        _showSnack('Unlinked.');
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Failed: $e', isError: true);
      }
    }
  }

  Future<void> _addLinkDialog(
    Map<String, dynamic> source,
    String targetType,
    List<Map<String, dynamic>> alreadyLinked,
  ) async {
    final sourceId = source['id'] as String;
    final sourceName = (source['name'] ?? 'Entity').toString();
    final isClinicToLab = _mode == 'clinicToLab';

    final linkedIds = alreadyLinked
        .map(
          (item) => isClinicToLab
              ? item['labClinicId'] as String
              : item['clinicId'] as String,
        )
        .toSet();

    final candidates = await ref.read(
      _entitiesProvider(targetType).future,
    );

    final available = candidates
        .where((entity) => !linkedIds.contains(entity['id']))
        .toList();

    if (available.isEmpty) {
      if (mounted) {
        _showSnack(
          'No more ${targetType}s available to link. Create one first.',
          isWarning: true,
        );
      }
      return;
    }

    if (!mounted) return;

    final chosen = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final colors = theme.colorScheme;

        return AlertDialog(
          title: Text('Link a $targetType'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: available
                  .map(
                    (entity) => ListTile(
                      title: Text(
                        (entity['name'] ?? '').toString(),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      subtitle: Text(
                        (entity['clinicCode'] ?? '').toString(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      onTap: () => Navigator.pop(
                        dialogContext,
                        entity,
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
          ],
        );
      },
    );

    if (chosen == null) return;

    final chosenId = chosen['id'] as String;
    final chosenName = (chosen['name'] ?? 'Entity').toString();

    try {
      final service = ref.read(labServiceProvider);

      if (isClinicToLab) {
        await service.linkClinicAndLab(
          clinicId: sourceId,
          clinicName: sourceName,
          labClinicId: chosenId,
          labName: chosenName,
        );
      } else {
        await service.linkClinicAndLab(
          clinicId: chosenId,
          clinicName: chosenName,
          labClinicId: sourceId,
          labName: sourceName,
        );
      }

      if (mounted) {
        _showSnack('Linked.');
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Failed: $e', isError: true);
      }
    }
  }

  void _showSnack(
  String message, {
  bool isError = false,
  bool isWarning = false,
}) {
  if (!mounted) return;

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
// -----------------------------------------------------------------
// Providers
// -----------------------------------------------------------------

final _entitiesProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, type) {
  return ref.read(labServiceProvider).watchEntitiesByType(type);
});

final _linkedLabsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, clinicId) {
  if (clinicId.isEmpty) return const Stream.empty();

  return ref.read(labServiceProvider).watchLinkedLabs(clinicId);
});

final _linkedClinicsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, labClinicId) {
  if (labClinicId.isEmpty) return const Stream.empty();

  return ref.read(labServiceProvider).watchLinkedClinics(labClinicId);
});
