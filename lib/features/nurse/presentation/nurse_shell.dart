
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/widgets/powered_by_footer.dart';
import 'nurse_dashboard.dart';
import 'nurse_patient_queue.dart';
import 'nurse_vitals_screen.dart';

class NurseShell extends ConsumerStatefulWidget {
  const NurseShell({super.key});

  @override
  ConsumerState<NurseShell> createState() => _NurseShellState();
}

class _NurseShellState extends ConsumerState<NurseShell> {
  int _index = 0;

  final _screens = const [
    NurseDashboard(),
    NursePatientQueue(),
    NurseVitalsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _index,
              children: _screens,
            ),
          ),
          const PoweredByFooter(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(
            top: BorderSide(
              color: colors.outlineVariant,
              width: 1,
            ),
          ),
        ),
        child: BottomNavigationBar(
          backgroundColor: colors.surface,
          currentIndex: _index,
          onTap: (i) => setState(() => _index = i),
          selectedItemColor: colors.primary,
          unselectedItemColor: colors.onSurfaceVariant,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.w600,
          ),
          type: BottomNavigationBarType.fixed,
          elevation: 0,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard_rounded),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.queue_outlined),
              activeIcon: Icon(Icons.queue_rounded),
              label: 'Queue',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.monitor_heart_outlined),
              activeIcon: Icon(Icons.monitor_heart_rounded),
              label: 'Vitals',
            ),
          ],
        ),
      ),
    );
  }
}
