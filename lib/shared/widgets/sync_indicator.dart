
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/sync_service.dart';

class SyncIndicator extends StatefulWidget {
  const SyncIndicator({super.key});

  @override
  State<SyncIndicator> createState() => _SyncIndicatorState();
}

class _SyncIndicatorState extends State<SyncIndicator> {
  int _pending = 0;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();

    _refresh();

    _refreshTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refresh(),
    );
  }

  Future<void> _refresh() async {
    try {
      final count = await SyncService.pendingCount();

      if (mounted) {
        setState(() {
          _pending = count;
        });
      }
    } catch (e) {
      debugPrint('SyncIndicator refresh failed: $e');
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final statusColor =
        _pending > 0 ? colors.tertiary : colors.primary;

    return TextButton.icon(
      onPressed: () => context.push('/sync'),
      icon: Icon(
        _pending > 0
            ? Icons.cloud_off_rounded
            : Icons.cloud_done_rounded,
        color: statusColor,
        size: 18,
      ),
      label: Text(
        _pending > 0 ? '$_pending pending' : 'Synced',
        style: TextStyle(
          fontSize: 12,
          color: colors.onSurface,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
