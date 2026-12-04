
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import '../../staff/presentation/add_staff_screen.dart';

// ═══════════════════════════════════════════════════════════════════
// PROVIDERS
// ═══════════════════════════════════════════════════════════════════

/// All staff in the clinic (active + inactive). Patients excluded.
/// `me.uid` excluded so the current user can't deactivate themselves.
final teamProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) async* {
  final me = await ref.watch(currentUserProvider.future);
  if (me?.clinicId == null) {
    yield [];
    return;
  }

  yield* FirebaseFirestore.instance
      .collection('users')
      .where('clinicId', isEqualTo: me!.clinicId)
      .snapshots()
      .map((s) => s.docs
          .where((d) {
            if (d.id == me.uid) return false;
            final role = (d.data()['role'] ?? '').toString();
            return role != 'patient';
          })
          .map((d) {
            final data = d.data();
            return {
              'type': 'user',
              'id': d.id,
              'name': data['name'] ?? '',
              'email': data['email'] ?? '',
              'role': data['role'] ?? '',
              'active': data['active'] ?? true,
            };
          })
          .toList());
});

final pendingInvitesProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) async* {
  final me = await ref.watch(currentUserProvider.future);
  if (me?.clinicId == null) {
    yield [];
    return;
  }

  yield* FirebaseFirestore.instance
      .collection('invites')
      .where('clinicId', isEqualTo: me!.clinicId)
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .map((s) => s.docs.map((d) {
            final data = d.data();
            return {
              'type': 'invite',
              'id': d.id,
              'name': data['name'] ?? '',
              'email': data['email'] ?? '',
              'role': data['role'] ?? '',
            };
          }).toList());
});

// ═══════════════════════════════════════════════════════════════════
// SCREEN
// ═══════════════════════════════════════════════════════════════════

class TeamListScreen extends ConsumerWidget {
  const TeamListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teamAsync = ref.watch(teamProvider);
    final invitesAsync = ref.watch(pendingInvitesProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Team'),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const AddStaffScreen()),
        ),
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add Staff'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'ACTIVE STAFF',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            teamAsync.when(
              loading: () => Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: CircularProgressIndicator(
                    color: colors.primary,
                  ),
                ),
              ),
              error: (e, _) => Text(
                'Error: $e',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.error,
                ),
              ),
              data: (team) {
                final active =
                    team.where((m) => (m['active'] ?? true) == true).toList();
                final inactive =
                    team.where((m) => (m['active'] ?? true) != true).toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (active.isEmpty)
                      const EmptyState(
                        icon: Icons.people_outline,
                        title: 'No active team members',
                        subtitle:
                            'Tap "Add Staff" to invite your first receptionist or doctor.',
                      )
                    else
                      ...active.map(
                        (m) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _MemberTile(member: m),
                        ),
                      ),
                    if (inactive.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          'INACTIVE STAFF',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      ...inactive.map(
                        (m) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _MemberTile(member: m),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
            const SizedBox(height: 28),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'PENDING INVITES',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            invitesAsync.when(
              loading: () => const SizedBox.shrink(),
              error: (e, _) => const SizedBox.shrink(),
              data: (invites) {
                if (invites.isEmpty) {
                  return GlassCard(
                    child: Text(
                      'No pending invites. Everyone you added has signed up.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  );
                }

                return Column(
                  children: invites
                      .map(
                        (m) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _InviteTile(invite: m),
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// MEMBER TILE (with deactivate / reactivate)
// ═══════════════════════════════════════════════════════════════════

class _MemberTile extends ConsumerWidget {
  final Map<String, dynamic> member;

  const _MemberTile({required this.member});

  bool get _isActive => (member['active'] ?? true) == true;

  Future<void> _setActive({
    required String uid,
    required bool active,
  }) async {
    await FirebaseFirestore.instance.collection('users').doc(uid).update({
      'active': active,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedByUid': FirebaseAuth.instance.currentUser?.uid,
    });
  }

  Future<void> _confirmToggle(BuildContext context) async {
    final name = (member['name'] ?? 'this staff member').toString();
    final uid = (member['id'] ?? '').toString();
    if (uid.isEmpty) return;

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final willDeactivate = _isActive;

    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: colors.surfaceContainerLow,
        title: Text(
          willDeactivate ? 'Deactivate staff?' : 'Reactivate staff?',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          willDeactivate
              ? '$name will be signed out and unable to log in until reactivated.'
              : '$name will be able to log in again.',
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
              backgroundColor:
                  willDeactivate ? colors.error : colors.tertiary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dctx, true),
            child: Text(willDeactivate ? 'Deactivate' : 'Reactivate'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _setActive(uid: uid, active: !willDeactivate);

      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            willDeactivate ? '$name deactivated' : '$name reactivated',
          ),
          backgroundColor: colors.tertiary,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed: $e'),
          backgroundColor: colors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = _isActive;
    final name = (member['name'] ?? '').toString();
    final role = (member['role'] ?? '').toString();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final statusColor = active ? colors.secondary : colors.onSurfaceVariant;

    return Opacity(
      opacity: active ? 1.0 : 0.55,
      child: GlassCard(
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: statusColor.withValues(alpha: 0.2),
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (!active) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.onSurfaceVariant.withValues(
                              alpha: 0.15,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'INACTIVE',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    (member['email'] ?? '').toString(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                role.toUpperCase(),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: active ? 'Deactivate' : 'Reactivate',
              icon: Icon(
                active
                    ? Icons.person_off_rounded
                    : Icons.person_add_alt_1_rounded,
                color: active ? colors.error : colors.tertiary,
                size: 20,
              ),
              onPressed: () => _confirmToggle(context),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════
// INVITE TILE
// ═══════════════════════════════════════════════════════════════════

class _InviteTile extends StatelessWidget {
  final Map<String, dynamic> invite;

  const _InviteTile({required this.invite});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      borderColor: colors.tertiary.withValues(alpha: 0.4),
      child: Row(
        children: [
          Icon(
            Icons.hourglass_top_rounded,
            color: colors.tertiary,
            size: 20,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (invite['name'] ?? '').toString(),
                  style: theme.textTheme.bodyLarge,
                ),
                Text(
                  (invite['email'] ?? '').toString(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 4,
            ),
            decoration: BoxDecoration(
              color: colors.tertiary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              (invite['role'] ?? '').toString().toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.tertiary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
