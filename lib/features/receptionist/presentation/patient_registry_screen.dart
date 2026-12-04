
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/services/patient_service.dart';
import '../../../core/services/dashboard_service.dart';
import '../../../core/models/patient_model.dart';
import '../../../core/models/subscription_access.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/providers/subscription_providers.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import 'add_patient_screen.dart';
import 'book_appointment_screen.dart';

final _patientsStreamProvider =
    StreamProvider.autoDispose<List<PatientModel>>((ref) async* {
  final user = await ref.watch(currentUserProvider.future);

  if (user == null || user.clinicId == null) {
    yield [];
    return;
  }

  yield* ref
      .read(patientServiceProvider)
      .watchPatients(clinicId: user.clinicId!);
});

class PatientRegistryScreen extends ConsumerStatefulWidget {
  const PatientRegistryScreen({super.key});

  @override
  ConsumerState<PatientRegistryScreen> createState() =>
      _PatientRegistryScreenState();
}

class _PatientRegistryScreenState
    extends ConsumerState<PatientRegistryScreen> {
  final _searchController = TextEditingController();

  Timer? _debounce;
  String _query = '';

  List<PatientModel> _clinicMatches = const [];
  List<LabCustomerMatch> _labMatches = const [];
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);
  }

  void _onSearchChanged() {
    _debounce?.cancel();

    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;

      final text = _searchController.text.trim();
      if (text == _query) return;

      setState(() {
        _query = text;
        _clinicMatches = const [];
        _labMatches = const [];
        _searching = text.isNotEmpty;
      });

      if (text.isEmpty) return;

      final clinicId =
          ref.read(currentUserProvider).valueOrNull?.clinicId ?? '';

      if (clinicId.isEmpty) {
        ref.read(currentUserProvider.future).then((user) {
          if (!mounted || _query != text) return;

          final id = user?.clinicId ?? '';

          if (id.isEmpty) {
            setState(() => _searching = false);
            return;
          }

          _performSearch(id, text);
        });

        return;
      }

      _performSearch(clinicId, text);
    });
  }

  Future<void> _performSearch(String clinicId, String query) async {
    final q = query.toLowerCase();

    List<PatientModel> clinicMatches = [];

    try {
      final snap = await FirebaseFirestore.instance
          .collection('patients')
          .where('clinicId', isEqualTo: clinicId)
          .get();

      final all = snap.docs
          .map((d) => PatientModel.fromMap(d.id, d.data()))
          .toList();

      clinicMatches = all.where((p) {
        return p.fullName.toLowerCase().contains(q) ||
            p.patientId.toLowerCase().contains(q) ||
            p.phone.toLowerCase().contains(q);
      }).toList();
    } catch (e) {
      debugPrint('[search] patients fetch error: $e');
    }

    List<LabCustomerMatch> labMatches = [];

    try {
      final snap = await FirebaseFirestore.instance
          .collection('labCustomers')
          .where('sourceClinicId', isEqualTo: clinicId)
          .limit(200)
          .get();

      for (final doc in snap.docs) {
        final d = doc.data();

        final fullName = (d['fullName'] ?? '').toString();
        final displayId = (d['displayPatientId'] ?? '').toString();
        final phone = (d['phone'] ?? '').toString();
        final email = (d['email'] ?? '').toString();

        final hit = fullName.toLowerCase().contains(q) ||
            displayId.toLowerCase().contains(q) ||
            phone.toLowerCase().contains(q) ||
            email.toLowerCase().contains(q);

        if (!hit) continue;

        String labName = '';
        final labClinicId = (d['labClinicId'] ?? '').toString();

        if (labClinicId.isNotEmpty) {
          try {
            final labDoc = await FirebaseFirestore.instance
                .collection('clinics')
                .doc(labClinicId)
                .get();

            labName = (labDoc.data()?['name'] ?? '').toString();
          } catch (_) {}
        }

        labMatches.add(
          LabCustomerMatch(
            customerDocId: doc.id,
            displayPatientId: displayId,
            fullName: fullName,
            phone: phone,
            email: email,
            labClinicId: labClinicId,
            labName: labName.isEmpty ? 'Linked lab' : labName,
          ),
        );
      }
    } catch (e) {
      debugPrint('[search] labCustomers fetch error: $e');
    }

    if (!mounted || _query != query) return;

    setState(() {
      _clinicMatches = clinicMatches;
      _labMatches = labMatches;
      _searching = false;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  bool _canAddPatient(String clinicId) {
    final access = ref.read(
      subscriptionAccessProvider(
        (
          entityType: 'clinic',
          entityId: clinicId,
          planType: 'clinic_monthly',
        ),
      ),
    );

    return access.allows(SubscriptionFeature.addNewPatient);
  }

  Future<void> _openAddPatient({LabCustomerMatch? prefill}) async {
    final user = ref.read(currentUserProvider).valueOrNull;
    final clinicId = user?.clinicId ?? '';

    if (clinicId.isEmpty) {
      _showSnack('No clinic linked to your account', isError: true);
      return;
    }

    if (!_canAddPatient(clinicId)) {
      await _showUpgradeDialog(clinicId);
      return;
    }

    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => prefill == null
            ? const AddPatientScreen()
            : AddPatientScreen(prefill: prefill),
      ),
    );

    if (result == true && mounted) {
      _showSnack('Patient added successfully');

      _searchController.clear();

      setState(() {
        _query = '';
        _clinicMatches = const [];
        _labMatches = const [];
        _searching = false;
      });
    }
  }

  Future<void> _showUpgradeDialog(String clinicId) async {
    final renew = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;

        return AlertDialog(
          backgroundColor: colors.surface,
          title: Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: colors.tertiary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Subscription inactive',
                  style: textTheme.titleLarge?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Registering new patients requires an active subscription.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Your existing patients remain fully accessible — you can '
                'check them in, view records, collect fees, and manage their '
                'appointments.',
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Renew to resume new registrations, staff invitations, '
                'analytics, and bulk exports.',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.primary,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Not now'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Renew now'),
            ),
          ],
        );
      },
    );

    if (renew == true && mounted) {
      context.push(
        '/subscription/checkout'
        '?entityType=clinic&entityId=$clinicId&planType=clinic_monthly',
      );
    }
  }

  Future<void> _openBookAppointment(PatientModel patient) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            BookAppointmentScreen(preselectedPatient: patient),
      ),
    );

    if (result == true && mounted) {
      _showSnack('Appointment booked');
    }
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;

    final colors = Theme.of(context).colorScheme;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? colors.error : colors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    final clinicId = user?.clinicId ?? '';

    final colors = Theme.of(context).colorScheme;

    final blocked = clinicId.isEmpty
        ? false
        : !ref
            .watch(
              subscriptionAccessProvider(
                (
                  entityType: 'clinic',
                  entityId: clinicId,
                  planType: 'clinic_monthly',
                ),
              ),
            )
            .allows(SubscriptionFeature.addNewPatient);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Patients'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              style: TextStyle(
                color: colors.onSurface,
              ),
              decoration: InputDecoration(
                hintText:
                    'Search by name, phone, or ID (also lab customers)',
                hintStyle: TextStyle(
                  color: colors.onSurfaceVariant,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: colors.onSurfaceVariant,
                ),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: Icon(
                          Icons.close_rounded,
                          color: colors.onSurfaceVariant,
                          size: 18,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          _debounce?.cancel();

                          setState(() {
                            _query = '';
                            _clinicMatches = const [];
                            _labMatches = const [];
                            _searching = false;
                          });
                        },
                      ),
              ),
            ),
            const SizedBox(height: 16),

            _AddPatientInlineAction(
              blocked: blocked,
              onTap: blocked
                  ? () => _showUpgradeDialog(clinicId)
                  : () => _openAddPatient(),
            ),

            const SizedBox(height: 16),

            Expanded(
              child: clinicId.isEmpty
                  ? const EmptyState(
                      icon: Icons.local_hospital_outlined,
                      title: 'No clinic linked',
                      subtitle: 'Contact your admin to link your account.',
                    )
                  : _query.isEmpty
                      ? _buildFullList()
                      : _buildSearchResults(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFullList() {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final patientsAsync = ref.watch(_patientsStreamProvider);

    return patientsAsync.when(
      loading: () => Center(
        child: CircularProgressIndicator(
          color: colors.primary,
        ),
      ),
      error: (e, _) => Center(
        child: Text(
          'Error: $e',
          style: textTheme.bodyMedium?.copyWith(
            color: colors.error,
          ),
        ),
      ),
      data: (patients) {
        if (patients.isEmpty) {
          return const EmptyState(
            icon: Icons.people_outline_rounded,
            title: 'No patients yet',
            subtitle: 'Tap "Add Patient" to register the first patient.',
          );
        }

        return _patientListView(patients);
      },
    );
  }

  Widget _buildSearchResults() {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (_searching) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(
            color: colors.primary,
          ),
          const SizedBox(height: 12),
          Text(
            'Searching…',
            style: textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    final hasClinic = _clinicMatches.isNotEmpty;
    final hasLab = _labMatches.isNotEmpty;

    if (!hasClinic && !hasLab) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No matches for "$_query"',
        subtitle:
            'Try a different name, phone, or patient ID. We also searched '
            'lab customers referred by your clinic.',
      );
    }

    return ListView(
      children: [
        if (hasLab) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8, top: 4),
            child: Text(
              'Found in lab records',
              style: textTheme.titleSmall?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final m in _labMatches)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _labMatchCard(m),
            ),
          if (hasClinic) const SizedBox(height: 8),
        ],
        if (hasClinic) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8, top: 4),
            child: Text(
              'Registered with your clinic',
              style: textTheme.titleSmall?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          for (final p in _clinicMatches)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _patientRow(p),
            ),
        ],
      ],
    );
  }

  Widget _patientListView(List<PatientModel> patients) {
    return ListView.separated(
      itemCount: patients.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _patientRow(patients[i]),
    );
  }

  Widget _patientRow(PatientModel p) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GlassCard(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openBookAppointment(p),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              CircleAvatar(
                backgroundColor: colors.secondaryContainer,
                child: Text(
                  p.fullName.isNotEmpty
                      ? p.fullName[0].toUpperCase()
                      : '?',
                  style: TextStyle(
                    color: colors.onSecondaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p.fullName,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          p.patientId,
                          style: TextStyle(
                            color: colors.onPrimaryContainer,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      p.phone,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontSize: 11,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: () => _openBookAppointment(p),
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.primary,
                  side: BorderSide(color: colors.primary),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 0),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  'Book',
                  style: textTheme.labelMedium?.copyWith(
                    color: colors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _labMatchCard(LabCustomerMatch m) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return GlassCard(
      borderColor: colors.secondary.withOpacity(0.4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.science_outlined,
                    color: colors.onSecondaryContainer,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.fullName,
                        style: textTheme.titleMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${m.displayPatientId} • ${m.labName}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${m.phone} • ${m.email}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final user =
                    ref.watch(currentUserProvider).valueOrNull;
                final clinicId = user?.clinicId ?? '';

                if (clinicId.isEmpty) {
                  return const SizedBox.shrink();
                }

                final access = ref.watch(
                  subscriptionAccessProvider(
                    (
                      entityType: 'clinic',
                      entityId: clinicId,
                      planType: 'clinic_monthly',
                    ),
                  ),
                );

                final blocked = !access.allows(
                  SubscriptionFeature.addNewPatient,
                );

                final buttonColor =
                    blocked ? colors.tertiary : colors.secondary;

                return SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (blocked) {
                        await _showUpgradeDialog(clinicId);
                        return;
                      }

                      await _openAddPatient(prefill: m);
                    },
                    icon: Icon(
                      blocked
                          ? Icons.lock_outline_rounded
                          : Icons.person_add_alt_1_rounded,
                      size: 16,
                    ),
                    label: Text(
                      blocked
                          ? 'Renew to register as clinic patient'
                          : 'Register as clinic patient',
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: buttonColor,
                      side: BorderSide(color: buttonColor),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------
// Inline Add Patient action — replaces the FAB on the Patients tab
// ----------------------------------------------------------------

class _AddPatientInlineAction extends StatelessWidget {
  final bool blocked;
  final VoidCallback onTap;

  const _AddPatientInlineAction({
    required this.blocked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final backgroundColors = blocked
        ? [
            colors.tertiaryContainer,
            colors.tertiaryContainer.withOpacity(0.75),
          ]
        : [
            colors.primary,
            colors.primary.withOpacity(0.82),
          ];

    final foregroundColor =
        blocked ? colors.onTertiaryContainer : colors.onPrimary;

    final shadowColor = blocked ? colors.tertiary : colors.primary;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: backgroundColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: shadowColor.withOpacity(0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: foregroundColor.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    blocked
                        ? Icons.lock_outline_rounded
                        : Icons.person_add_alt_1_rounded,
                    color: foregroundColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        blocked ? 'Renew to add patients' : 'Add Patient',
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        blocked
                            ? 'Subscription inactive — renew to register new patients'
                            : 'Register a new walk-in patient',
                        style: TextStyle(
                          color: foregroundColor.withOpacity(0.82),
                          fontSize: 11,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: foregroundColor,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
