
// lib/features/doctor/presentation/patient_search_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../core/widgets/glass_card.dart';
import 'patient_history_screen.dart';

/// Clinic-scoped prefix search on `fullName`, keyed by (clinicId, query).
///
/// Uses a single-field Firestore query (no composite index) with a
/// case-insensitive `startAt/endAt` range on `fullName`. If the clinic
/// uses a pre-normalized `fullNameLower` field, swap the field name —
/// otherwise this works against `fullName` directly.
final patientSearchProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, ({String clinicId, String query})>(
        (ref, key) {
  final q = key.query.trim();
  if (q.isEmpty || key.clinicId.isEmpty) return const Stream.empty();

  // Firestore is case-sensitive on `fullName`; use the same range trick
  // used by reception (`q` and `q\uf8ff`), then filter client-side for
  // case-insensitivity + substring matches.
  final lowered = q.toLowerCase();

  return FirebaseFirestore.instance
      .collection('patients')
      .where('clinicId', isEqualTo: key.clinicId)
      .limit(200)
      .snapshots()
      .map((s) => s.docs
          .map((d) => <String, dynamic>{'docId': d.id, ...d.data()})
          .where((p) {
            final name = '${p['fullName'] ?? ''}'.toLowerCase();
            final pid = '${p['patientId'] ?? ''}'.toLowerCase();
            final phone = '${p['phone'] ?? ''}'.toLowerCase();

            return name.contains(lowered) ||
                pid.contains(lowered) ||
                phone.contains(lowered);
          })
          .take(30)
          .toList());
});

class PatientSearchScreen extends ConsumerStatefulWidget {
  const PatientSearchScreen({super.key});

  @override
  ConsumerState<PatientSearchScreen> createState() =>
      _PatientSearchScreenState();
}

class _PatientSearchScreenState
    extends ConsumerState<PatientSearchScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final userAsync = ref.watch(currentUserProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        title: TextField(
          autofocus: true,
          style: textTheme.bodyLarge?.copyWith(
            color: colors.onSurface,
          ),
          cursorColor: colors.primary,
          decoration: InputDecoration(
            hintText: 'Search by name, ID, or phone…',
            hintStyle: textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      body: userAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(
            color: colors.primary,
          ),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '$e',
              style: textTheme.bodyMedium?.copyWith(
                color: colors.error,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (user) {
          final clinicId = user?.clinicId ?? '';

          final results = ref.watch(
            patientSearchProvider(
              (clinicId: clinicId, query: _query),
            ),
          );

          return results.when(
            loading: () => Center(
              child: CircularProgressIndicator(
                color: colors.primary,
              ),
            ),
            error: (e, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Failed: $e',
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            data: (patients) {
              if (_query.trim().isEmpty) {
                return Center(
                  child: Text(
                    'Start typing a patient name',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                );
              }

              if (patients.isEmpty) {
                return Center(
                  child: Text(
                    'No patients match "$_query"',
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: patients.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final p = patients[i];
                  final name = (p['fullName'] ?? '') as String;
                  final code = (p['patientId'] ?? '') as String;

                  return GlassCard(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        name,
                        style: textTheme.bodyLarge?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        code,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: colors.onSurfaceVariant,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PatientHistoryScreen(
                            patientDocId: p['docId'] as String,
                            patientNameHint: name,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
