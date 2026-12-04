
import 'package:flutter/material.dart';

import '../../../core/widgets/empty_state.dart';

class MyReportsScreen extends StatelessWidget {
  const MyReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('My Reports'),
      ),
      body: const EmptyState(
        icon: Icons.science_rounded,
        title: 'No reports available',
        subtitle:
            'Reports from your diagnostic tests will appear here once ready.',
      ),
    );
  }
}
