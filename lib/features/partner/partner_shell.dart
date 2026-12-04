import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../shared/widgets/sync_indicator.dart';
import 'today_page.dart';
import 'funnel_page.dart';
import 'capture_page.dart';
import 'wallet_snapshot_page.dart';
import 'profile_page.dart';

class PartnerShell extends StatelessWidget {
  final int currentIndex;
  const PartnerShell({super.key, required this.currentIndex});

  static const _tabs = ['/today', '/funnel', '/capture', '/wallet', '/profile'];

  @override
  Widget build(BuildContext context) {
    final pages = const [TodayPage(), FunnelPage(), SizedBox(), WalletSnapshotPage(), ProfilePage()];
    return Scaffold(
      appBar: AppBar(
        title: const Text('STAT Partner'),
        actions: const [SyncIndicator(), SizedBox(width: 8)],
      ),
      body: currentIndex == 2 ? const SizedBox() : pages[currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: currentIndex,
        onDestinationSelected: (i) {
          if (i == 2) { context.push('/capture'); return; }
          context.go(_tabs[i]);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.today), label: 'Today'),
          NavigationDestination(icon: Icon(Icons.filter_alt), label: 'Funnel'),
          NavigationDestination(icon: Icon(Icons.add_a_photo), label: 'Capture'),
          NavigationDestination(icon: Icon(Icons.wallet), label: 'Wallet'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}