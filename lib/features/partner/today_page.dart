import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class TodayPage extends StatelessWidget {
  const TodayPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Today', style: Theme.of(context).textTheme.headlineSmall),
        IconButton(onPressed: () => context.push('/notifications'), icon: const Icon(Icons.notifications)),
      ]),
      const SizedBox(height: 12),
      const Card(child: ListTile(title: Text('No tasks yet'), subtitle: Text('Capture a new clinic to start'))),
      const SizedBox(height: 12),
      ElevatedButton.icon(onPressed: () => context.push('/capture'),
          icon: const Icon(Icons.add_a_photo), label: const Text('Capture new clinic')),
    ]);
  }
}