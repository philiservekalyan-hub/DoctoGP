import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'log_activity_sheet.dart';

class LeadDetailPage extends StatelessWidget {
  final String leadId;
  const LeadDetailPage({super.key, required this.leadId});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Lead')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Lead ID: $leadId'),
        const SizedBox(height: 12),
        ElevatedButton.icon(onPressed: () => context.push('/quote/new?leadId=$leadId'),
            icon: const Icon(Icons.request_quote), label: const Text('Enter / Edit Quote')),
        const SizedBox(height: 8),
       OutlinedButton.icon(
  onPressed: () => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => const LogActivitySheet(),
  ),
  icon: const Icon(Icons.note_add),
  label: const Text('Log Activity'),
),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () {}, icon: const Icon(Icons.arrow_forward),
            label: const Text('Advance Stage')),
      ]),
    );
  }
}

