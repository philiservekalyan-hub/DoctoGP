import 'package:flutter/material.dart';
import '../../core/services/sync_service.dart';

class SyncStatusPage extends StatefulWidget {
  const SyncStatusPage({super.key});
  @override
  State<SyncStatusPage> createState() => _SyncStatusPageState();
}

class _SyncStatusPageState extends State<SyncStatusPage> {
  int _pending = 0;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    _pending = await SyncService.pendingCount();
    if (mounted) setState(() {});
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sync Status')),
      body: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text('$_pending pending items'),
        const SizedBox(height: 12),
        ElevatedButton(onPressed: () async { await SyncService.flush(); _load(); },
            child: const Text('Retry now')),
      ])),
    );
  }
}