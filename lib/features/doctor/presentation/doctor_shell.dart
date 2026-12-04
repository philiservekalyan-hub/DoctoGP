
// lib/features/doctor/presentation/doctor_shell.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'consultation_screen.dart';
import 'doctor_dashboard.dart';
import 'doctor_providers.dart';
import 'lab_order_history_screen.dart';
import 'lab_orders_screen.dart';
import 'consult_tab.dart';

class DoctorShell extends ConsumerWidget {
  const DoctorShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final tab = ref.watch(doctorTabProvider);
    final selected = ref.watch(selectedAppointmentProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      body: IndexedStack(
        index: tab,
        children: const [
          DoctorDashboard(),
          _ConsultTabHost(),
          LabOrdersScreen(),
          LabOrderHistoryScreen(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(
            top: BorderSide(
              color: colors.outlineVariant,
            ),
          ),
        ),
        child: BottomNavigationBar(
          backgroundColor: colors.surface,
          currentIndex: tab,
          onTap: (i) {
            ref.read(doctorTabProvider.notifier).state = i;
          },
          selectedItemColor: colors.primary,
          unselectedItemColor: colors.onSurfaceVariant,
          type: BottomNavigationBarType.fixed,
          selectedLabelStyle: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          unselectedLabelStyle: theme.textTheme.labelSmall,
          elevation: 0,
          items: [
            const BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard_rounded),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              icon: _ConsultIcon(
                hasSelection: selected != null,
                active: false,
              ),
              activeIcon: _ConsultIcon(
                hasSelection: selected != null,
                active: true,
              ),
              label: 'Consult',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.science_outlined),
              activeIcon: Icon(Icons.science_rounded),
              label: 'Lab orders',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.history_outlined),
              activeIcon: Icon(Icons.history_rounded),
              label: 'History',
            ),
          ],
        ),
      ),
    );
  }
}

class _ConsultIcon extends StatelessWidget {
  final bool hasSelection;
  final bool active;

  const _ConsultIcon({
    required this.hasSelection,
    required this.active,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final icon = Icon(
      active
          ? Icons.medical_services_rounded
          : Icons.medical_services_outlined,
    );

    if (!hasSelection) return icon;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          right: -2,
          top: -2,
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: colors.tertiary,
              shape: BoxShape.circle,
              border: Border.all(
                color: colors.surface,
                width: 1,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConsultTabHost extends ConsumerWidget {
  const _ConsultTabHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appt = ref.watch(selectedAppointmentProvider);

    if (appt == null) {
      return const ConsultTab();
    }

    return ConsultationScreen(
      key: ValueKey(appt.docId),
      appointment: appt,
    );
  }
}
