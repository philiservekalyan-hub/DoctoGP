import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../core/services/sync_service.dart';

class LogActivitySheet extends StatefulWidget {
  const LogActivitySheet({super.key});
  @override
  State<LogActivitySheet> createState() => _LogActivitySheetState();
}

class _LogActivitySheetState extends State<LogActivitySheet> {
  String _type = 'call';
  String _outcome = 'connected';
  final _note = TextEditingController();

  Future<void> _save() async {
    await SyncService.enqueue('/activities', {
      'id': const Uuid().v4(), 'type': _type, 'outcome': _outcome,
      'note': _note.text, 'at': DateTime.now().toIso8601String(),
    });
    if (mounted) Navigator.pop(context);
  }

 @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom, left: 16, right: 16, top: 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          value: _type, decoration: const InputDecoration(labelText: 'Type'),
          items: ['call', 'visit', 'demo', 'whatsapp', 'note']
              .map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
          onChanged: (v) => setState(() => _type = v!),
        ),
        DropdownButtonFormField<String>(
          value: _outcome, decoration: const InputDecoration(labelText: 'Outcome'),
          items: ['connected', 'not_reachable', 'interested', 'not_interested', 'follow_up']
              .map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(),
          onChanged: (v) => setState(() => _outcome = v!),
        ),
        TextField(controller: _note, decoration: const InputDecoration(labelText: 'Note'), maxLines: 2),
        const SizedBox(height: 12),
        ElevatedButton(onPressed: _save, child: const Text('Save')),
      ]),
    );
  }
}