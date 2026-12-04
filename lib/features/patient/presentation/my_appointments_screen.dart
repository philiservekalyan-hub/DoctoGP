
import 'package:flutter/material.dart';

import '../../../core/widgets/empty_state.dart';

class MyAppointmentsScreen extends StatelessWidget {
  const MyAppointmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('My Appointments'),
      ),
      body: const EmptyState(
        icon: Icons.event_note_rounded,
        title: 'No appointments yet',
        subtitle: 'Book your first appointment with a doctor.',
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        onPressed: () {},
        icon: const Icon(Icons.add_rounded),
        label: const Text('Book'),
      ),
    );
  }
}
