
import 'package:flutter/material.dart';

import '../../../../core/models/ad_model.dart';

class AdStatusChip extends StatelessWidget {
  final AdStatus status;

  const AdStatusChip({
    super.key,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    final (bg, fg) = switch (status) {
      AdStatus.draft => (
          colorScheme.surfaceContainerHighest,
          colorScheme.onSurfaceVariant,
        ),
      AdStatus.pendingReview => (
          colorScheme.tertiaryContainer,
          colorScheme.onTertiaryContainer,
        ),
      AdStatus.approved => (
          colorScheme.primaryContainer,
          colorScheme.onPrimaryContainer,
        ),
      AdStatus.rejected => (
          colorScheme.errorContainer,
          colorScheme.onErrorContainer,
        ),
      AdStatus.paused => (
          colorScheme.secondaryContainer,
          colorScheme.onSecondaryContainer,
        ),
      AdStatus.archived => (
          colorScheme.surfaceContainerLow,
          colorScheme.onSurfaceVariant,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
