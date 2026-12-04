import 'package:flutter/material.dart';

class QuoteStatusPage extends StatelessWidget {
  final String quoteId;
  const QuoteStatusPage({super.key, required this.quoteId});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quote Status')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Quote ID: $quoteId', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Chip(label: Text('SUBMITTED')),
          const SizedBox(height: 8),
          const Text('Usually reviewed within 24–48h.'),
        ]),
      ),
    );
  }
}