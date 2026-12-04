
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../core/models/appointment_model.dart';
import '../../../core/services/dashboard_service.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class NurseVitalsScreen extends ConsumerStatefulWidget {
  const NurseVitalsScreen({super.key});

  @override
  ConsumerState<NurseVitalsScreen> createState() =>
      _NurseVitalsScreenState();
}

class _NurseVitalsScreenState extends ConsumerState<NurseVitalsScreen> {
  AppointmentModel? _selected;
  bool _saving = false;

  final _bp = TextEditingController();
  final _temp = TextEditingController();
  final _pulse = TextEditingController();
  final _weight = TextEditingController();
  final _spo2 = TextEditingController();

  @override
  void dispose() {
    _bp.dispose();
    _temp.dispose();
    _pulse.dispose();
    _weight.dispose();
    _spo2.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final apptAsync = ref.watch(todayAppointmentsProvider);

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: const ClinicAppBar(title: 'Record Vitals'),
      body: SafeArea(
        child: apptAsync.when(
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
          data: (list) {
            if (list.isEmpty) {
              return const EmptyState(
                icon: Icons.monitor_heart_outlined,
                title: 'No patients waiting',
                subtitle:
                    'Vitals can be recorded once a patient is checked in.',
              );
            }

            if (_selected == null) {
              return _patientSelector(context, list);
            }

            return _vitalsForm(context);
          },
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────
  // Patient selector
  // ─────────────────────────────────────────────────────────────

  Widget _patientSelector(
    BuildContext context,
    List<AppointmentModel> list,
  ) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: list.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, i) {
        final appointment = list[i];

        return GlassCard(
          onTap: () => setState(() => _selected = appointment),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: colors.primaryContainer,
                child: Text(
                  appointment.patientName.isNotEmpty
                      ? appointment.patientName[0].toUpperCase()
                      : '?',
                  style: textTheme.titleMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appointment.patientName,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${appointment.patientId} • ${appointment.tokenLabel}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────
  // Vitals form
  // ─────────────────────────────────────────────────────────────

  Widget _vitalsForm(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final appointment = _selected!;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        GlassCard(
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: colors.primaryContainer,
                child: Text(
                  appointment.patientName.isNotEmpty
                      ? appointment.patientName[0].toUpperCase()
                      : '?',
                  style: textTheme.titleMedium?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      appointment.patientName,
                      style: textTheme.titleMedium?.copyWith(
                        color: colors.onSurface,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${appointment.patientId} • ${appointment.tokenLabel}'
                      '${appointment.doctorName.isNotEmpty ? " • ${appointment.doctorName}" : ""}',
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() => _selected = null),
                child: Text(
                  'Change',
                  style: TextStyle(color: colors.primary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        LabeledField(
          label: 'Blood Pressure',
          child: DarkTextField(
            controller: _bp,
            hint: 'e.g. 120/80',
            icon: Icons.favorite_outline,
          ),
        ),
        LabeledField(
          label: 'Temperature (°F)',
          child: DarkTextField(
            controller: _temp,
            hint: 'e.g. 98.6',
            keyboardType: TextInputType.number,
            icon: Icons.thermostat_outlined,
          ),
        ),
        LabeledField(
          label: 'Pulse (bpm)',
          child: DarkTextField(
            controller: _pulse,
            hint: 'e.g. 78',
            keyboardType: TextInputType.number,
            icon: Icons.monitor_heart_outlined,
          ),
        ),
        LabeledField(
          label: 'SpO₂ (%)',
          child: DarkTextField(
            controller: _spo2,
            hint: 'e.g. 98',
            keyboardType: TextInputType.number,
            icon: Icons.air_outlined,
          ),
        ),
        LabeledField(
          label: 'Weight (kg)',
          child: DarkTextField(
            controller: _weight,
            hint: 'e.g. 72',
            keyboardType: TextInputType.number,
            icon: Icons.scale_outlined,
          ),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _saving ? null : _saveVitals,
            child: _saving
                ? SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.onPrimary,
                    ),
                  )
                : const Text('Save Vitals'),
          ),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────
  // Save — fully linked across patient / doctor / clinic / visit
  // ─────────────────────────────────────────────────────────────

  Future<void> _saveVitals() async {
    final appointment = _selected;
    if (appointment == null) return;

    final hasAny = [
      _bp.text,
      _temp.text,
      _pulse.text,
      _spo2.text,
      _weight.text,
    ].any((value) => value.trim().isNotEmpty);

    if (!hasAny) {
      _showSnack(
        'Enter at least one vital sign',
        isError: true,
      );
      return;
    }

    final user = ref.read(currentUserProvider).valueOrNull;

    setState(() => _saving = true);

    try {
      // Clinic details from the current user context.
      final clinicCode = user?.clinicCode ?? '';
      final clinicDisplayName = user?.clinicName ?? '';

      final payload = <String, dynamic>{
        // Linkage
        'appointmentDocId': appointment.docId,
        'appointmentCode': appointment.appointmentCode,
        'patientDocId': appointment.patientDocId,
        'patientId': appointment.patientId,
        'patientName': appointment.patientName,
        'patientPhone': appointment.patientPhone,
        'doctorDocId': appointment.doctorDocId,
        'doctorName': appointment.doctorName,
        'clinicId': appointment.clinicId,
        'clinicCode': clinicCode,
        'clinicDisplayName': clinicDisplayName,
        'chiefComplaint': appointment.chiefComplaint,
        'type': appointment.type,
        'tokenLabel': appointment.tokenLabel,

        // Audit
        'recordedByUid': user?.uid,
        'recordedByName': user?.name,
        'recordedAt': FieldValue.serverTimestamp(),

        // Clinical
        'bp': _bp.text.trim().isEmpty ? null : _bp.text.trim(),
        'temp': double.tryParse(_temp.text.trim()),
        'pulse': int.tryParse(_pulse.text.trim()),
        'spo2': int.tryParse(_spo2.text.trim()),
        'weight': double.tryParse(_weight.text.trim()),
      };

      // Save to top-level /vitals collection.
      await FirebaseFirestore.instance
          .collection('vitals')
          .add(payload);

      if (!mounted) return;

      _showSnack(
        'Vitals saved',
        isSuccess: true,
      );

      _bp.clear();
      _temp.clear();
      _pulse.clear();
      _spo2.clear();
      _weight.clear();

      setState(() => _selected = null);
    } on FirebaseException catch (e) {
      if (!mounted) return;

      _showSnack(
        'Save failed: ${e.message ?? e.code}',
        isError: true,
      );
    } catch (e) {
      if (!mounted) return;

      _showSnack(
        'Save failed: $e',
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  // ─────────────────────────────────────────────────────────────
  // Theme-aware snackbar
  // ─────────────────────────────────────────────────────────────

  void _showSnack(
    String message, {
    bool isError = false,
    bool isSuccess = false,
  }) {
    if (!mounted) return;

    final colors = Theme.of(context).colorScheme;

    final backgroundColor = isError
        ? colors.error
        : isSuccess
            ? colors.primary
            : colors.surfaceContainerHighest;

    final foregroundColor = isError
        ? colors.onError
        : isSuccess
            ? colors.onPrimary
            : colors.onSurface;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(color: foregroundColor),
        ),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
