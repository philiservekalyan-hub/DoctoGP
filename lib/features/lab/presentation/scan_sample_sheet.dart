
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Result of a successful scan — the barcode value.
class ScanResult {
  final String barcode;
  final bool fromCamera;

  const ScanResult(this.barcode, {required this.fromCamera});
}

class ScanSampleSheet extends StatefulWidget {
  const ScanSampleSheet({super.key});

  @override
  State<ScanSampleSheet> createState() => _ScanSampleSheetState();
}

class _ScanSampleSheetState extends State<ScanSampleSheet> {
  int _tab = 0;

  final _hardwareCtrl = TextEditingController();
  final _hardwareFocus = FocusNode();

  bool _scanHandled = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _hardwareFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _hardwareCtrl.dispose();
    _hardwareFocus.dispose();
    super.dispose();
  }

  void _submit(String raw, {required bool fromCamera}) {
    if (_scanHandled) return;

    final value = raw.trim();
    if (value.isEmpty) return;

    _scanHandled = true;
    HapticFeedback.mediumImpact();

    if (mounted) {
      Navigator.of(context).pop(
        ScanResult(value, fromCamera: fromCamera),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),

          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: colors.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(
              children: [
                Text(
                  'Scan sample',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                  color: colors.onSurfaceVariant,
                  tooltip: 'Close scanner',
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(
                  child: _tabButton(
                    index: 0,
                    icon: Icons.qr_code_scanner_rounded,
                    label: 'Camera',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _tabButton(
                    index: 1,
                    icon: Icons.usb_rounded,
                    label: 'Hardware scanner',
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Expanded(
            child: _tab == 0 ? _cameraTab() : _hardwareTab(),
          ),
        ],
      ),
    );
  }

  Widget _tabButton({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = _tab == index;

    return GestureDetector(
      onTap: () {
        setState(() {
          _tab = index;

          if (index == 1) {
            _hardwareFocus.requestFocus();
          }
        });
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? colors.primary
                : colors.outlineVariant,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: selected
                  ? colors.onPrimaryContainer
                  : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: selected
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                  fontWeight: selected
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cameraTab() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: MobileScanner(
                onDetect: (capture) {
                  for (final barcode in capture.barcodes) {
                    final value = barcode.rawValue;

                    if (value != null && value.isNotEmpty) {
                      _submit(value, fromCamera: true);
                      break;
                    }
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Point the camera at the sample label barcode',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _hardwareTab() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: colors.outlineVariant,
                      ),
                    ),
                    child: Icon(
                      Icons.usb_rounded,
                      size: 56,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Ready for scanner',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Scan the sample label with your USB or Bluetooth '
                    'barcode scanner. The barcode value will appear below.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),

          // Hidden focus target — hardware scanners type here.
          Opacity(
            opacity: 0,
            child: SizedBox(
              height: 1,
              child: TextField(
                controller: _hardwareCtrl,
                focusNode: _hardwareFocus,
                autofocus: true,
                onSubmitted: (value) {
                  _submit(value, fromCamera: false);
                },
                onChanged: (value) {
                  // Support scanners that do not send Enter.
                  if (value.length >= 8) {
                    Future.delayed(
                      const Duration(milliseconds: 200),
                      () {
                        if (mounted &&
                            !_scanHandled &&
                            _hardwareCtrl.text == value) {
                          _submit(value, fromCamera: false);
                        }
                      },
                    );
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
