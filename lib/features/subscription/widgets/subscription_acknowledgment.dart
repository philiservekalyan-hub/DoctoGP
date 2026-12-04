
import 'package:flutter/material.dart';

Future<void> showSubscriptionAcknowledgment(BuildContext context) {
  final theme = Theme.of(context);
  final colors = theme.colorScheme;

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false, // must acknowledge
      child: AlertDialog(
        backgroundColor: colors.surface,
        title: Row(
          children: [
            Icon(
              Icons.lock_outline_rounded,
              color: colors.tertiary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Subscription inactive',
                style: theme.textTheme.titleLarge,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your clinic subscription is inactive. You can still:',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '• Open any existing patient record\n'
              '• Write consultations and prescriptions\n'
              '• View appointments, lab orders and invoices\n'
              '• Access the patient mobile app',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'You cannot register new patients, invite staff, view '
              'analytics, or export bulk data until you renew.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            Text(
              'Your clinical data is safe. You can export it at any time.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.primary,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Continue in restricted mode'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              // Caller navigates to checkout.
            },
            child: const Text('Renew now'),
          ),
        ],
      ),
    ),
  );
}
