
import 'package:flutter/material.dart';

class FormSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color? accent;
  final List<Widget> children;
  final bool initiallyExpanded;

  const FormSection({
    super.key,
    required this.title,
    required this.icon,
    required this.children,
    this.accent,
    this.initiallyExpanded = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final effectiveAccent = accent ?? colors.primary;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: colors.outlineVariant,
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Theme(
          data: theme.copyWith(
            dividerColor: Colors.transparent,
            splashColor: effectiveAccent.withOpacity(0.06),
            highlightColor: effectiveAccent.withOpacity(0.04),
          ),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            tilePadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 8,
            ),
            childrenPadding: const EdgeInsets.fromLTRB(
              18,
              4,
              18,
              18,
            ),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            iconColor: effectiveAccent,
            collapsedIconColor: colors.onSurfaceVariant,
            backgroundColor: colors.surface,
            collapsedBackgroundColor: colors.surface,
            leading: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: effectiveAccent.withOpacity(0.12),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                color: effectiveAccent,
                size: 19,
              ),
            ),
            title: Text(
              title,
              style: textTheme.titleMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            children: children,
          ),
        ),
      ),
    );
  }
}
