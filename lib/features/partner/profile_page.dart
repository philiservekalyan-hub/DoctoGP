import 'package:flutter/material.dart';
import '../../core/auth/auth_service.dart';

class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: [
      ListTile(title: Text(AuthService.partnerName), subtitle: Text('Tier: ${AuthService.tier}')),
      const ListTile(title: Text('Contract'), subtitle: Text('—')),
      ListTile(
        title: const Text('Open full dashboard on web'),
        trailing: const Icon(Icons.open_in_new),
        onTap: () { /* call SSO handoff endpoint and launch URL */ },
      ),
    ]);
  }
}