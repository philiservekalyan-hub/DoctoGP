
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class PoweredByFooter extends StatelessWidget {
  const PoweredByFooter({super.key});

  static const String _appName = 'STAT';
  static const String _supportEmail = 'support@stat.net.in';
  static const String _supportPhone = '+919819492047';
  static const String _supportUrl = 'https://stat.net.in';

  Future<void> _launch(BuildContext context, Uri uri) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );

      if (!launched && context.mounted) {
        _showError(context);
      }
    } catch (_) {
      if (context.mounted) {
        _showError(context);
      }
    }
  }

  void _showError(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Unable to open the requested link.'),
          backgroundColor: colors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(
          top: BorderSide(
            color: colors.outlineVariant,
            width: 1,
          ),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.verified_rounded,
                size: 14,
                color: colors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                'Powered by $_appName',
                style: textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  letterSpacing: 0.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              _contactChip(
                context: context,
                icon: Icons.email_outlined,
                label: _supportEmail,
                tooltip: 'Email support',
                onTap: () => _launch(
                  context,
                  Uri(
                    scheme: 'mailto',
                    path: _supportEmail,
                  ),
                ),
              ),
              _contactChip(
                context: context,
                icon: Icons.phone_outlined,
                label: _supportPhone,
                tooltip: 'Call support',
                onTap: () => _launch(
                  context,
                  Uri(
                    scheme: 'tel',
                    path: _supportPhone,
                  ),
                ),
              ),
              _contactChip(
                context: context,
                icon: Icons.language_outlined,
                label: _supportUrl.replaceFirst('https://', ''),
                tooltip: 'Visit STAT website',
                onTap: () => _launch(
                  context,
                  Uri.parse(_supportUrl),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _contactChip({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 4,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 13,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
