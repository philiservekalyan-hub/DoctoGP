import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/sync_service.dart';

class QuoteEntryPage extends StatefulWidget {
  final String leadId;
  const QuoteEntryPage({super.key, required this.leadId});
  @override
  State<QuoteEntryPage> createState() => _QuoteEntryPageState();
}

class _QuoteEntryPageState extends State<QuoteEntryPage> {
  final _amount = TextEditingController();
  // In real app, fetch floor/list from API for selected plan.
  static const double floorPrice = 2000;
  static const double listPrice = 3000;

  double get _entered => double.tryParse(_amount.text) ?? 0;
  bool get _belowFloor => _entered > 0 && _entered < floorPrice;

  Future<void> _submit() async {
    if (_belowFloor) return;
    await SyncService.enqueue('/quotes', {
      'lead_id': widget.leadId, 'plan': 'Standard',
      'proposed_amount': _entered, 'term': 'monthly',
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Quote submitted for approval')));
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Enter Quote')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          const ListTile(title: Text('Plan: Standard'), subtitle: Text('Floor: ₹2000 · List: ₹3000')),
          TextField(
            controller: _amount, keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Subscription amount (₹)',
              errorText: _belowFloor ? 'Minimum subscription is ₹2000' : null,
              helperText: _entered > 0 ? 'Variance: ₹${(_entered - floorPrice).toStringAsFixed(0)}' : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _belowFloor || _entered == 0 ? null : _submit,
            child: const Text('Submit for Approval'),
          ),
        ]),
      ),
    );
  }
}