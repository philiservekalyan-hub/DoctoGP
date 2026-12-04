
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/ads_service.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import 'ad_edit_screen.dart';
import 'widgets/ad_tile.dart';

class AdsAdminScreen extends ConsumerStatefulWidget {
  const AdsAdminScreen({super.key});

  @override
  ConsumerState<AdsAdminScreen> createState() => _AdsAdminScreenState();
}

class _AdsAdminScreenState extends ConsumerState<AdsAdminScreen> {
  String? _filter; // null | 'draft' | 'pending_review' | 'approved' | ...

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final adsAsync = ref.watch(allAdsProvider(_filter));

    final filters = <String?, String>{
      null: 'All',
      'draft': 'Drafts',
      'pending_review': 'Pending',
      'approved': 'Approved',
      'rejected': 'Rejected',
      'paused': 'Paused',
    };

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: const ClinicAppBar(title: 'Sponsored offers'),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New ad'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => const AdEditScreen(),
          ),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                children: [
                  for (final entry in filters.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(entry.value),
                        selected: _filter == entry.key,
                        onSelected: (_) {
                          setState(() => _filter = entry.key);
                        },
                        selectedColor: colorScheme.secondaryContainer,
                        backgroundColor: colorScheme.surfaceContainerLow,
                        labelStyle: TextStyle(
                          color: _filter == entry.key
                              ? colorScheme.onSecondaryContainer
                              : colorScheme.onSurfaceVariant,
                          fontWeight: _filter == entry.key
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                        side: BorderSide(
                          color: _filter == entry.key
                              ? colorScheme.secondary
                              : colorScheme.outlineVariant,
                        ),
                        showCheckmark: false,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: adsAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(
                    color: colorScheme.primary,
                  ),
                ),
                error: (e, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      'Error: $e',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ),
                ),
                data: (ads) {
                  if (ads.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No ads yet. Tap "New ad" to create one.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                    children: [
                      for (final ad in ads)
                        AdTile(
                          ad: ad,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => AdEditScreen(existing: ad),
                            ),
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
}
