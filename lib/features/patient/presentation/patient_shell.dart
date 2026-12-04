import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/pill_guard_waitlist_service.dart';
import 'patient_dashboard.dart';
import 'pill_reminder_screen.dart';
import 'my_reports_screen.dart';

class PatientShell extends ConsumerStatefulWidget {
  const PatientShell({super.key});

  @override
  ConsumerState<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends ConsumerState<PatientShell> {
  int _index = 0;

  /// Pill Guard device + service are still under testing.
  /// Flip to true once the backend and hardware are live.
  static const bool _pillGuardEnabled = false;

  final _screens = const [
    PatientDashboard(),
    PillReminderScreen(),
    MyReportsScreen(),
  ];

  void _onTabTapped(int i) {
    // Block the Pill Guard tab while disabled and show the advert.
    if (!_pillGuardEnabled && i == 1) {
      _showPillGuardAdvert();
      return;
    }
    setState(() => _index = i);
  }

  void _showPillGuardAdvert() {
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(
            '💊 Pill Guard: never miss a dose. Launching soon!',
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'Learn more',
            onPressed: _openPillGuardInfoSheet,
          ),
        ),
      );
  }

  void _openPillGuardInfoSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _PillGuardInfoSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: _screens,
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(
            top: BorderSide(color: colors.outlineVariant),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _index,
          onTap: _onTabTapped,
          backgroundColor: colors.surface,
          selectedItemColor: colors.primary,
          unselectedItemColor: colors.onSurfaceVariant,
          selectedLabelStyle: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
          unselectedLabelStyle: theme.textTheme.labelSmall,
          type: BottomNavigationBarType.fixed,
          items: [
            const BottomNavigationBarItem(
              icon: Icon(Icons.dashboard_outlined),
              activeIcon: Icon(Icons.dashboard_rounded),
              label: 'Home',
            ),
            BottomNavigationBarItem(
              // Greyed-out icon when disabled, plus a "Beta" badge
              // so users understand why tapping shows the advert.
              icon: _pillGuardEnabled
                  ? const Icon(Icons.medication_outlined)
                  : Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(
                          Icons.medication_outlined,
                          color:
                              colors.onSurfaceVariant.withOpacity(.45),
                        ),
                        Positioned(
                          right: -6,
                          top: -4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: colors.tertiary.withOpacity(.85),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'Beta',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                height: 1.1,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
              activeIcon: const Icon(Icons.medication_rounded),
              label: 'Pill Guard',
            ),
            const BottomNavigationBarItem(
              icon: Icon(Icons.description_outlined),
              activeIcon: Icon(Icons.description_rounded),
              label: 'Reports',
            ),
          ],
        ),
      ),
    );
  }
}

/// Riverpod provider: is the current patient already on the waitlist?
final _onWaitlistProvider = StreamProvider.autoDispose<bool>((ref) {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return Stream.value(false);
  return FirebaseFirestore.instance
      .collection('pillGuardWaitlist')
      .where('patientAuthUid', isEqualTo: user.uid)
      .where('status', isEqualTo: 'waiting')
      .limit(1)
      .snapshots()
      .map((snap) => snap.docs.isNotEmpty);
});

/// Detailed Pill Guard advertisement / info sheet with waitlist capture.
class _PillGuardInfoSheet extends ConsumerStatefulWidget {
  const _PillGuardInfoSheet();

  @override
  ConsumerState<_PillGuardInfoSheet> createState() =>
      _PillGuardInfoSheetState();
}

class _PillGuardInfoSheetState extends ConsumerState<_PillGuardInfoSheet> {
  final _waitlistService = PillGuardWaitlistService();
  bool _submitting = false;

  Future<void> _showInterestForm() async {
    // Pre-fill from the currently logged-in patient profile if available.
    final patient = ref.read(currentPatientProvider).valueOrNull;
    final user = FirebaseAuth.instance.currentUser;

    final nameCtrl = TextEditingController(
      text: (patient?['fullName'] ?? user?.displayName ?? '').toString(),
    );
    final phoneCtrl = TextEditingController(
      text: (patient?['phone'] ?? '').toString(),
    );
    final emailCtrl = TextEditingController(
      text: (patient?['email'] ?? user?.email ?? '').toString(),
    );
    bool consent = true;

    final submitted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setDialogState) => AlertDialog(
          title: const Text('Notify me when Pill Guard launches'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'We\'ll contact you once Pill Guard is ready. '
                  'Your details are used only for this purpose.',
                  style: TextStyle(fontSize: 12.5, height: 1.4),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Full name',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number',
                    hintText: 'e.g. 9876543210',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () =>
                      setDialogState(() => consent = !consent),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                        value: consent,
                        onChanged: (v) =>
                            setDialogState(() => consent = v ?? false),
                      ),
                      const Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'I agree to be contacted about Pill Guard '
                            'when it launches.',
                            style: TextStyle(fontSize: 12.5, height: 1.35),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: consent
                  ? () => Navigator.pop(dctx, true)
                  : null,
              child: const Text('Notify me'),
            ),
          ],
        ),
      ),
    );

    if (!mounted) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      emailCtrl.dispose();
      return;
    }
    if (submitted != true) {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      emailCtrl.dispose();
      return;
    }

    final name = nameCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    final email = emailCtrl.text.trim();
    nameCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();

    if (name.isEmpty || phone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter your name and phone number.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await _waitlistService.joinWaitlist(
        fullName: name,
        phone: phone,
        email: email,
        patientDocId: (patient?['patientDocId'] ?? '').toString(),
        patientId: (patient?['patientId'] ?? '').toString(),
        clinicId: (patient?['clinicId'] ?? '').toString(),
        source: 'bottom_nav_sheet',
      );
      if (!mounted) return;

      // Close the info sheet, then confirm.
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '🎉 You\'re on the list! We\'ll contact you when Pill Guard '
            'launches.',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not save your interest: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isOnList = ref.watch(_onWaitlistProvider).valueOrNull ?? false;

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      expand: false,
      builder: (context, scrollController) {
        return SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),

              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.primary.withOpacity(.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.medication_rounded,
                        color: colors.primary, size: 26),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Text('Pill Guard',
                        style: TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w700)),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colors.tertiary.withOpacity(.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text('Beta',
                        style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.tertiary)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Never miss a dose again.',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface.withOpacity(.75)),
              ),
              const SizedBox(height: 20),

              // Bullets
              _bullet(context, Icons.alarm_rounded, 'On-time reminders',
                  'Get a clear reminder when each dose is due — no more guessing.'),
              _bullet(context, Icons.verified_rounded, 'Confirms you took it',
                  'The Pill Guard device records when a dose is actually taken.'),
              _bullet(context, Icons.warning_amber_rounded,
                  'Warns about missed doses',
                  'If a dose is skipped, Pill Guard lets you know so you can catch up safely.'),
              _bullet(context, Icons.block_rounded, 'Prevents double dosing',
                  'Already took it? Avoid accidentally taking the same medicine twice.'),
              _bullet(context, Icons.family_restroom_rounded,
                  'Family care made easier',
                  'Stay aware of whether an elderly parent or child is taking their medicines.'),
              _bullet(context, Icons.lock_rounded, 'Your data stays private',
                  'Your medication record is shared only with your doctor, with your consent.'),

              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.tertiary.withOpacity(.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.tertiary.withOpacity(.25)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline_rounded,
                        color: colors.tertiary, size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Pill Guard is currently under testing. '
                        'The device and service will be activated here once ready. '
                        'Until then, keep taking your medicines as advised.',
                        style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: colors.onSurface.withOpacity(.8)),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 18),

              // Primary CTA — capture interest OR show "on list"
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: (_submitting || isOnList)
                      ? null
                      : _showInterestForm,
                  icon: Icon(
                    isOnList
                        ? Icons.check_circle_rounded
                        : Icons.notifications_active_rounded,
                    size: 18,
                  ),
                  label: Text(
                    _submitting
                        ? 'Saving…'
                        : isOnList
                            ? 'You\'re on the list'
                            : 'Notify me when Pill Guard launches',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    disabledBackgroundColor:
                        isOnList ? Colors.green.shade600 : null,
                    disabledForegroundColor:
                        isOnList ? Colors.white : null,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Maybe later'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _bullet(
      BuildContext context, IconData icon, String title, String body) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.primary.withOpacity(.08),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: colors.primary, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 3),
                Text(body,
                    style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: colors.onSurface.withOpacity(.75))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}