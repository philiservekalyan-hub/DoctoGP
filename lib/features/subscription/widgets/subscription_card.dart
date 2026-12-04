
// lib/features/subscription/widgets/subscription_card.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/subscription_access.dart';
import '../../../core/providers/subscription_providers.dart';
import '../../../core/widgets/glass_card.dart';

// ───────────────────────────────────────────────────────────────────
// Canonical subscription provider
// One subscription document per entity.
// Lookup is by entityType + entityId, NOT planType.
// ───────────────────────────────────────────────────────────────────

class SubscriptionEntityKey {
  final String entityType;
  final String entityId;

  const SubscriptionEntityKey(
    this.entityType,
    this.entityId,
  );

  @override
  bool operator ==(Object other) =>
      other is SubscriptionEntityKey &&
      other.entityType == entityType &&
      other.entityId == entityId;

  @override
  int get hashCode => Object.hash(entityType, entityId);
}

final rawSubscriptionProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, SubscriptionEntityKey>((ref, key) {
  return FirebaseFirestore.instance
      .collection('subscriptions')
      .where('entityType', isEqualTo: key.entityType)
      .where('entityId', isEqualTo: key.entityId)
      .limit(1)
      .snapshots()
      .map((snap) {
    if (snap.docs.isEmpty) return null;

    final doc = snap.docs.first;

    return <String, dynamic>{
      'docId': doc.id,
      ...doc.data(),
    };
  });
});

// ───────────────────────────────────────────────────────────────────
// Card
// ───────────────────────────────────────────────────────────────────

class SubscriptionCard extends ConsumerWidget {
  /// 'clinic' | 'lab' | 'chemist'
  final String entityType;
  final String? entityIdOverride;

  /// Override the display label.
  final String? productLabel;

  const SubscriptionCard({
    super.key,
    required this.entityType,
    this.entityIdOverride,
    this.productLabel,
  });

  String get _label {
    if (productLabel != null) return productLabel!;

    if (entityType.isEmpty) return 'Entity';

    return '${entityType[0].toUpperCase()}'
        '${entityType.substring(1)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final user = ref.watch(currentUserProvider).valueOrNull;

    // Clinic and lab accounts use clinicId.
    // Chemist accounts should pass entityIdOverride because their
    // linkedChemistDocId is stored separately from clinicId.
    final entityId = entityIdOverride ??
        (entityType == 'clinic' || entityType == 'lab'
            ? user?.clinicId
            : null);

    if (entityId == null || entityId.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    // Retained for compatibility with subscriptionAccessProvider.
    // The raw subscription lookup itself does not use planType.
    final legacyPlanType = '${entityType}_monthly';

    final rawAsync = ref.watch(
      rawSubscriptionProvider(
        SubscriptionEntityKey(entityType, entityId),
      ),
    );

    final access = ref.watch(
      subscriptionAccessProvider(
        (
          entityType: entityType,
          entityId: entityId,
          planType: legacyPlanType,
        ),
      ),
    );

    return rawAsync.when(
      loading: () => const GlassCard(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ),
      error: (_, __) => GlassCard(
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: colors.error,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Could not load subscription',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
      data: (raw) => _build(
        context,
        raw,
        access,
        entityId,
        legacyPlanType,
      ),
    );
  }

  Widget _build(
    BuildContext context,
    Map<String, dynamic>? raw,
    SubscriptionAccess access,
    String entityId,
    String fallbackPlanType,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final state = access.state;
    final autoRenew = raw?['autoRenew'] == true;

    final subscriptionDocId = raw?['docId']?.toString();

    final planName =
        (raw?['planName'] ?? raw?['name'] ?? '$_label plan').toString();

    final amount = (raw?['amountInr'] as num?)?.toDouble() ??
        (raw?['planAmount'] as num?)?.toDouble() ??
        (raw?['amount'] as num?)?.toDouble() ??
        (raw?['price'] as num?)?.toDouble();

    final currency = (raw?['currency'] ?? 'INR').toString();
    final cycle = _formatBillingCycle(
      (raw?['billingCycle'] ?? 'monthly').toString(),
    );

    // Use the canonical document's planType for checkout compatibility.
    final planType =
        (raw?['planType'] ?? fallbackPlanType).toString();

    final expiry = _readDate(raw?['currentPeriodEnd']);

    final expiringSoon = state == SubscriptionState.active &&
        expiry != null &&
        expiry.isAfter(DateTime.now()) &&
        expiry.difference(DateTime.now()).inDays <= 7;

    final meta = expiringSoon
        ? _Meta(
            title: 'Expiring soon',
            subtitle: '',
            badge: 'Action needed',
            icon: Icons.schedule_rounded,
            color: colors.tertiary,
            borderColor: colors.tertiary.withOpacity(.35),
            actionLabel: 'Renew now',
            actionIcon: Icons.payment_rounded,
            actionColor: colors.tertiary,
          )
        : _metaFor(state, autoRenew, colors);

    return GlassCard(
      borderColor: meta.borderColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: meta.color.withOpacity(.13),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  meta.icon,
                  color: meta.color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$_label subscription',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta.title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (meta.badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: meta.color.withOpacity(.13),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    meta.badge!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: meta.color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),

          if (raw != null) ...[
            const SizedBox(height: 12),
            _kv(context, 'Plan', planName),
            if (amount != null && amount > 0) ...[
              const SizedBox(height: 4),
              _kv(
                context,
                'Amount',
                '$currency ${amount.toStringAsFixed(2)} / $cycle',
              ),
            ],
            if (expiry != null) ...[
              const SizedBox(height: 4),
              _kv(
                context,
                'Valid until',
                DateFormat('d MMM yyyy').format(expiry),
              ),
            ],
            const SizedBox(height: 4),
            _kv(
              context,
              'Renewal preference',
              autoRenew ? 'Enabled' : 'Manual renewal',
            ),
          ] else ...[
            const SizedBox(height: 8),
            Text(
              meta.subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],

          if (meta.showAction) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: meta.actionColor,
                  foregroundColor: _foregroundFor(
                    meta.actionColor,
                    colors,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _onAction(
                  context,
                  state,
                  autoRenew,
                  entityId,
                  planType,
                  subscriptionDocId,
                  expiringSoon,
                ),
                icon: Icon(meta.actionIcon, size: 18),
                label: Text(meta.actionLabel),
              ),
            ),
          ],
        ],
      ),
    );
  }

  DateTime? _readDate(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return null;
  }

  String _formatBillingCycle(String cycle) {
    switch (cycle) {
      case 'monthly':
        return 'month';
      case 'quarterly':
        return '3 months';
      case 'halfYearly':
        return '6 months';
      case 'yearly':
        return 'year';
      default:
        return cycle;
    }
  }

  Color _foregroundFor(Color background, ColorScheme colors) {
    if (background == colors.error ||
        background == colors.tertiary ||
        background == colors.primary ||
        background == colors.secondary) {
      return Colors.white;
    }

    return colors.onSurface;
  }

  Widget _kv(
    BuildContext context,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  // ────────────────────────────────────────────────────────────────
  // Actions
  // ────────────────────────────────────────────────────────────────

  void _onAction(
    BuildContext context,
    SubscriptionState state,
    bool autoRenew,
    String entityId,
    String planType,
    String? subscriptionDocId,
    bool expiringSoon,
  ) {
    if (expiringSoon) {
      _openCheckout(context, entityId, planType);
      return;
    }

    switch (state) {
      case SubscriptionState.active:
        if (subscriptionDocId == null ||
            subscriptionDocId.isEmpty) {
          _openCheckout(context, entityId, planType);
          return;
        }

        _manageSheet(
          context,
          autoRenew,
          entityId,
          planType,
          subscriptionDocId,
        );
        break;

      case SubscriptionState.grace:
      case SubscriptionState.restricted:
      case SubscriptionState.cancelled:
      case SubscriptionState.pendingPayment:
        _openCheckout(context, entityId, planType);
        break;

      case SubscriptionState.none:
        _contactAdminDialog(context);
        break;
    }
  }

  void _openCheckout(
    BuildContext context,
    String entityId,
    String planType,
  ) {
    context.push(
      '/subscription/checkout'
      '?entityType=$entityType'
      '&entityId=$entityId'
      '&planType=$planType',
    );
  }

  void _manageSheet(
    BuildContext context,
    bool autoRenew,
    String entityId,
    String planType,
    String subscriptionDocId,
  ) {
    final colors = Theme.of(context).colorScheme;

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(20),
        ),
      ),
      builder: (bctx) {
        final theme = Theme.of(bctx);
        final sheetColors = theme.colorScheme;

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Renewal settings',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'This setting records your renewal preference only. '
                  'Automatic recurring Razorpay payments are not currently '
                  'enabled. You must complete renewal payment manually.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: sheetColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: sheetColors.primary,
                          side: BorderSide(
                            color: sheetColors.primary,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () {
                          Navigator.pop(bctx);
                          _openCheckout(
                            context,
                            entityId,
                            planType,
                          );
                        },
                        child: const Text('Renew now'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: autoRenew
                              ? sheetColors.error
                              : sheetColors.tertiary,
                          side: BorderSide(
                            color: autoRenew
                                ? sheetColors.error
                                : sheetColors.tertiary,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () {
                          Navigator.pop(bctx);

                          _toggleAutoRenew(
                            subscriptionDocId,
                            !autoRenew,
                          );
                        },
                        child: Text(
                          autoRenew
                              ? 'Turn off preference'
                              : 'Enable renewal preference',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _contactAdminDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (dctx) {
        final theme = Theme.of(dctx);
        final dialogColors = theme.colorScheme;

        return AlertDialog(
          backgroundColor: dialogColors.surface,
          title: Text(
            'Subscription not configured',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          content: Text(
            'Your subscription plan hasn\'t been set up yet. Please contact '
            'your DoctoGP administrator to assign a plan.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: dialogColors.onSurfaceVariant,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx),
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  // Update the exact canonical subscription document.
  // No query by planType is required.
  Future<void> _toggleAutoRenew(
    String subscriptionDocId,
    bool value,
  ) async {
    try {
      await FirebaseFirestore.instance
          .collection('subscriptions')
          .doc(subscriptionDocId)
          .update({
        'autoRenew': value,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (error) {
      debugPrint('Could not update renewal preference: $error');
    }
  }
}

// ───────────────────────────────────────────────────────────────────
// Meta
// ───────────────────────────────────────────────────────────────────

class _Meta {
  final String title;
  final String subtitle;
  final String? badge;
  final IconData icon;
  final Color color;
  final Color borderColor;
  final String actionLabel;
  final IconData actionIcon;
  final Color actionColor;
  final bool showAction;

  _Meta({
    required this.title,
    required this.subtitle,
    this.badge,
    required this.icon,
    required this.color,
    required this.borderColor,
    required this.actionLabel,
    required this.actionIcon,
    required this.actionColor,
    this.showAction = true,
  });
}

_Meta _metaFor(
  SubscriptionState state,
  bool autoRenew,
  ColorScheme colors,
) {
  switch (state) {
    case SubscriptionState.active:
      return _Meta(
        title: autoRenew
            ? 'Active · Renewal preference enabled'
            : 'Active · Manual renewal',
        subtitle: '',
        badge: 'Active',
        icon: Icons.check_circle_outline_rounded,
        color: colors.tertiary,
        borderColor: colors.tertiary.withOpacity(.25),
        actionLabel: 'Manage renewal',
        actionIcon: Icons.tune_rounded,
        actionColor: colors.primary,
      );

    case SubscriptionState.grace:
      return _Meta(
        title: 'Grace period',
        subtitle: '',
        badge: 'Grace',
        icon: Icons.schedule_rounded,
        color: colors.secondary,
        borderColor: colors.secondary.withOpacity(.35),
        actionLabel: 'Renew now',
        actionIcon: Icons.payment_rounded,
        actionColor: colors.secondary,
      );

    case SubscriptionState.restricted:
      return _Meta(
        title: 'Subscription inactive',
        subtitle: '',
        badge: 'Inactive',
        icon: Icons.lock_outline_rounded,
        color: colors.error,
        borderColor: colors.error.withOpacity(.35),
        actionLabel: 'Reactivate',
        actionIcon: Icons.refresh_rounded,
        actionColor: colors.error,
      );

    case SubscriptionState.pendingPayment:
      return _Meta(
        title: 'Payment pending',
        subtitle: '',
        badge: 'Pending',
        icon: Icons.pending_outlined,
        color: colors.primary,
        borderColor: colors.primary.withOpacity(.35),
        actionLabel: 'Complete payment',
        actionIcon: Icons.open_in_new_rounded,
        actionColor: colors.primary,
      );

    case SubscriptionState.cancelled:
      return _Meta(
        title: 'Cancelled',
        subtitle: '',
        badge: 'Cancelled',
        icon: Icons.block_rounded,
        color: colors.onSurfaceVariant,
        borderColor: colors.outlineVariant,
        actionLabel: 'Reactivate',
        actionIcon: Icons.refresh_rounded,
        actionColor: colors.primary,
      );

    case SubscriptionState.none:
      return _Meta(
        title: 'No subscription',
        subtitle: 'Your subscription hasn\'t been set up yet. '
            'Contact your administrator to assign a plan.',
        icon: Icons.workspace_premium_outlined,
        color: colors.onSurfaceVariant,
        borderColor: colors.outlineVariant,
        actionLabel: 'Contact admin',
        actionIcon: Icons.info_outline_rounded,
        actionColor: colors.primary,
      );
  }
}
