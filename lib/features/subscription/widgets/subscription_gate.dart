
// lib/features/subscription/widgets/subscription_gate.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/subscription_access.dart';
import '../../../core/providers/subscription_providers.dart';
import '../../../core/widgets/glass_card.dart';

/// Wraps a widget that requires a specific feature. If the current
/// subscription state doesn't allow that feature, renders an upgrade
/// card instead.
class SubscriptionGate extends ConsumerWidget {
  final String entityType;
  final String entityId;
  final String planType;
  final SubscriptionFeature feature;
  final Widget child;
  final VoidCallback onUpgrade;

  const SubscriptionGate({
    super.key,
    required this.entityType,
    required this.entityId,
    required this.planType,
    required this.feature,
    required this.child,
    required this.onUpgrade,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final access = ref.watch(
      subscriptionAccessProvider((
        entityType: entityType,
        entityId: entityId,
        planType: planType,
      )),
    );

    if (access.allows(feature)) return child;

    return GlassCard(
      borderColor: colors.tertiary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: colors.tertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _featureName(feature),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _featureDescription(feature),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onUpgrade,
              icon: const Icon(
                Icons.arrow_forward_rounded,
                size: 18,
              ),
              label: const Text('Renew subscription'),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _featureName(SubscriptionFeature f) {
    switch (f) {
      case SubscriptionFeature.addNewPatient:
        return 'Add new patient';
      case SubscriptionFeature.createLabOrder:
        return 'Create lab order';
      case SubscriptionFeature.createChemistOrder:
        return 'Place chemist order';
      case SubscriptionFeature.placeOrderAsPatient:
        return 'Ordering unavailable';
      default:
        return 'This feature';
    }
  }

  String _featureDescription(SubscriptionFeature f) {
    switch (f) {
      case SubscriptionFeature.addNewPatient:
        return 'Registering new patients requires an active subscription. '
            'Your existing patients remain fully accessible.';
      case SubscriptionFeature.createLabOrder:
        return 'New lab orders require an active subscription. You can '
            'still view and process existing orders.';
      case SubscriptionFeature.createChemistOrder:
        return 'New chemist orders require an active subscription. You can '
            'still view and process existing orders.';
      case SubscriptionFeature.placeOrderAsPatient:
        return 'This provider is currently inactive and is not accepting '
            'new orders. Please choose another provider.';
      default:
        return 'This feature requires an active subscription.';
    }
  }
}

// ──────────────────────────────────────────────────────────────
// InactiveEntityCard — visible but non-actionable wrapper
// ──────────────────────────────────────────────────────────────

class InactiveEntityCard extends StatelessWidget {
  final Widget child;
  final String message;
  final IconData icon;
  final bool dimContent;

  const InactiveEntityCard({
    super.key,
    required this.child,
    required this.message,
    this.icon = Icons.block_rounded,
    this.dimContent = true,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Stack(
      children: [
        Opacity(
          opacity: dimContent ? 0.45 : 1,
          child: child,
        ),
        Positioned.fill(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(message),
                  backgroundColor: colors.tertiary,
                ),
              ),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surface.withOpacity(.92),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colors.tertiary,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        color: colors.tertiary,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Inactive — action disabled',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(
                              color: colors.tertiary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ──────────────────────────────────────────────────────────────
// InactiveBadge — small pill for patient-facing dashboards
// ──────────────────────────────────────────────────────────────

class InactiveBadge extends StatelessWidget {
  const InactiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: colors.error.withOpacity(.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        'Inactive',
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.error,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
