import 'package:flutter/material.dart';

class WalletSnapshotPage extends StatelessWidget {
  const WalletSnapshotPage({super.key});
  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.all(16), children: const [
      Card(child: ListTile(title: Text('Accrued'), trailing: Text('₹0'))),
      Card(child: ListTile(title: Text('Approved'), trailing: Text('₹0'))),
      Card(child: ListTile(title: Text('Paid'), trailing: Text('₹0'))),
      Text('Full wallet available on web dashboard.', style: TextStyle(fontSize: 12)),
    ]);
  }
}