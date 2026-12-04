
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/models/appointment_model.dart';
import '../../../core/models/patient_model.dart';
import '../../../core/services/patient_service.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/providers/service_providers.dart';

// -----------------------------------------------------------------
// Live doctors for a clinic — from Firestore `users` collection
// -----------------------------------------------------------------
final clinicDoctorsProvider = StreamProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, clinicId) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('clinicId', isEqualTo: clinicId)
      .where('role', isEqualTo: 'doctor')
      .where('active', isEqualTo: true)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs.map((doc) {
          final data = doc.data();

          return {
            'id': doc.id,
            'name': data['name'] ?? 'Doctor',
            'specialization':
                data['specialization'] ?? 'General Physician',
          };
        }).toList(),
      );
});

class BookAppointmentScreen extends ConsumerStatefulWidget {
  final PatientModel? preselectedPatient;

  const BookAppointmentScreen({
    super.key,
    this.preselectedPatient,
  });

  @override
  ConsumerState<BookAppointmentScreen> createState() =>
      _BookAppointmentScreenState();
}

class _BookAppointmentScreenState
    extends ConsumerState<BookAppointmentScreen> {
  final _complaint = TextEditingController();

  PatientModel? _patient;
  String? _doctorDocId;
  String _doctorName = '';
  DateTime? _slot;
  String _type = 'in_person';
  bool _saving = false;

  // -----------------------------------------------------------------
  // Theme helpers
  // -----------------------------------------------------------------

  ColorScheme get _cs => Theme.of(context).colorScheme;

  TextTheme get _tt => Theme.of(context).textTheme;

  Color get _border => _cs.outlineVariant;

  Color get _muted => _cs.onSurfaceVariant;

  Color get _elevated => _cs.surfaceContainerHighest;

  TextStyle get _body =>
      _tt.bodyMedium ?? const TextStyle();

  TextStyle get _caption =>
      _tt.bodySmall ?? const TextStyle();

  @override
  void initState() {
    super.initState();
    _patient = widget.preselectedPatient;
  }

  @override
  void dispose() {
    _complaint.dispose();
    super.dispose();
  }

  // -----------------------------------------------------------------
  // Date and time selection
  // -----------------------------------------------------------------

  Future<void> _pickSlot() async {
    final now = DateTime.now();

    final date = await showDatePicker(
      context: context,
      initialDate: _slot != null && _slot!.isAfter(now)
          ? _slot!
          : now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 30)),
    );

    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: _slot != null
          ? TimeOfDay.fromDateTime(_slot!)
          : const TimeOfDay(hour: 10, minute: 0),
    );

    if (time == null || !mounted) return;

    final selectedSlot = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );

    if (selectedSlot.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Please select a future date and time.',
          ),
          backgroundColor: _cs.error,
        ),
      );
      return;
    }

    setState(() {
      _slot = selectedSlot;
    });
  }

  // -----------------------------------------------------------------
  // Patient selection
  // -----------------------------------------------------------------

  Future<void> _pickPatient() async {
    final result = await Navigator.of(context).push<PatientModel>(
      MaterialPageRoute(
        builder: (_) => const _PatientPickerScreen(),
      ),
    );

    if (result != null && mounted) {
      setState(() => _patient = result);
    }
  }

  // -----------------------------------------------------------------
  // Appointment booking
  // -----------------------------------------------------------------

  Future<void> _save() async {
    if (_patient == null || _doctorDocId == null || _slot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Select patient, doctor and slot',
          ),
          backgroundColor: _cs.error,
        ),
      );
      return;
    }

    if (_slot!.isBefore(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Please select a future appointment slot.',
          ),
          backgroundColor: _cs.error,
        ),
      );
      return;
    }

    setState(() => _saving = true);

    try {
      final currentUser =
          await ref.read(currentUserProvider.future);

      if (currentUser == null || currentUser.clinicId == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text(
                'No clinic linked to your account',
              ),
              backgroundColor: _cs.error,
            ),
          );
        }
        return;
      }

      final slotPeriod =
          AppointmentModel.periodFromHour(_slot!.hour);

      final appt = await ref
          .read(appointmentServiceProvider)
          .bookAppointment(
            clinicId: currentUser.clinicId!,
            patientDocId: _patient!.docId,
            patientId: _patient!.patientId,
            patientName: _patient!.fullName,
            patientPhone: _patient!.phone,
            doctorDocId: _doctorDocId!,
            doctorName: _doctorName,
            slot: _slot!,
            slotPeriod: slotPeriod,
            chiefComplaint: _complaint.text.trim().isEmpty
                ? null
                : _complaint.text.trim(),
            type: _type,
          );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) {
          final dialogTheme = Theme.of(dialogContext);
          final colors = dialogTheme.colorScheme;
          final textTheme = dialogTheme.textTheme;

          return AlertDialog(
            title: const Text('Appointment Confirmed'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _confirmationRow(
                  'Patient',
                  '${appt.patientName} (${appt.patientId})',
                  colors,
                  textTheme,
                ),
                _confirmationRow(
                  'Doctor',
                  appt.doctorName,
                  colors,
                  textTheme,
                ),
                _confirmationRow(
                  'Slot',
                  DateFormat('EEE, dd MMM • hh:mm a')
                      .format(appt.slot),
                  colors,
                  textTheme,
                ),
                _confirmationRow(
                  'Period',
                  _periodLabel(
                    appt.slotPeriod ?? slotPeriod,
                  ),
                  colors,
                  textTheme,
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'TOKEN',
                        style: textTheme.labelSmall?.copyWith(
                          color: colors.onPrimaryContainer,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        appt.tokenLabel,
                        style: textTheme.headlineMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ref: ${appt.appointmentCode}',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(),
                child: const Text('OK'),
              ),
            ],
          );
        },
      );

      if (!mounted) return;

      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: _cs.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  // -----------------------------------------------------------------
  // Confirmation dialog row
  // -----------------------------------------------------------------

  Widget _confirmationRow(
    String label,
    String value,
    ColorScheme colors,
    TextTheme textTheme,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _periodLabel(String period) {
    switch (period) {
      case 'morning':
        return 'Morning (9:00 – 12:00)';
      case 'afternoon':
        return 'Afternoon (13:00 – 16:00)';
      case 'evening':
        return 'Evening (17:00 – 20:00)';
      default:
        return period;
    }
  }

  // -----------------------------------------------------------------
  // Main screen
  // -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentUserProvider);

    return Scaffold(
      backgroundColor: _cs.surface,
      appBar: AppBar(
        title: const Text('Book Appointment'),
      ),
      body: userAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(
            color: _cs.primary,
          ),
        ),
        error: (e, _) => Center(
          child: Text(
            'Error: $e',
            style: _tt.bodyMedium?.copyWith(
              color: _cs.error,
            ),
          ),
        ),
        data: (user) {
          final clinicId = user?.clinicId ?? '';

          if (clinicId.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No clinic linked to your account.',
                  style: _tt.bodyMedium?.copyWith(
                    color: _muted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final doctorsAsync =
              ref.watch(clinicDoctorsProvider(clinicId));

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              // Patient selection
              LabeledField(
                label: 'Patient',
                required: true,
                child: InkWell(
                  onTap: _pickPatient,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _elevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.person_search_outlined,
                          color: _muted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _patient == null
                              ? Text(
                                  'Tap to select patient',
                                  style: _body.copyWith(
                                    color: _muted,
                                  ),
                                )
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _patient!.fullName,
                                      style: _body.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: _cs.onSurface,
                                      ),
                                    ),
                                    Text(
                                      '${_patient!.patientId} • ${_patient!.phone}',
                                      style: _caption.copyWith(
                                        color: _muted,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: _muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Doctor dropdown — live from Firestore
              LabeledField(
                label: 'Doctor',
                required: true,
                child: doctorsAsync.when(
                  loading: () => Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _elevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _cs.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          'Loading doctors...',
                          style: _body.copyWith(color: _muted),
                        ),
                      ],
                    ),
                  ),
                  error: (e, _) => Text(
                    'Error: $e',
                    style: _body.copyWith(
                      color: _cs.error,
                    ),
                  ),
                  data: (doctors) {
                    if (doctors.isEmpty) {
                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _elevated,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: _cs.tertiary,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'No doctors added yet. Ask the owner to invite doctors.',
                                style: _body.copyWith(
                                  color: _muted,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    // Keep dropdown value valid when the live
                    // Firestore list changes.
                    final selectedDoctorExists = doctors.any(
                      (doctor) => doctor['id'] == _doctorDocId,
                    );

                    final selectedDoctorId =
                        selectedDoctorExists ? _doctorDocId : null;

                    if (!selectedDoctorExists &&
                        _doctorDocId != null) {
                      WidgetsBinding.instance
                          .addPostFrameCallback((_) {
                        if (mounted) {
                          setState(() {
                            _doctorDocId = null;
                            _doctorName = '';
                          });
                        }
                      });
                    }

                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                      ),
                      decoration: BoxDecoration(
                        color: _elevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _border),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: selectedDoctorId,
                          isExpanded: true,
                          hint: Text(
                            'Select doctor',
                            style: _body.copyWith(color: _muted),
                          ),
                          dropdownColor: _elevated,
                          style: _body.copyWith(
                            color: _cs.onSurface,
                          ),
                          items: doctors.map((doctor) {
                            return DropdownMenuItem<String>(
                              value: doctor['id'] as String,
                              child: Text(
                                '${doctor['name']} • ${doctor['specialization']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (value) {
                            if (value == null) return;

                            final doctor = doctors.firstWhere(
                              (item) => item['id'] == value,
                            );

                            setState(() {
                              _doctorDocId =
                                  doctor['id'] as String;
                              _doctorName =
                                  doctor['name'] as String;
                            });
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Date and time
              LabeledField(
                label: 'Date & Time',
                required: true,
                child: InkWell(
                  onTap: _pickSlot,
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _elevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.schedule_rounded,
                          color: _muted,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(
                                _slot == null
                                    ? 'Pick a slot'
                                    : DateFormat(
                                        'EEE, dd MMM • hh:mm a',
                                      ).format(_slot!),
                                style: _body.copyWith(
                                  color: _slot == null
                                      ? _muted
                                      : _cs.onSurface,
                                ),
                              ),
                              if (_slot != null)
                                Text(
                                  _periodLabel(
                                    AppointmentModel.periodFromHour(
                                      _slot!.hour,
                                    ),
                                  ),
                                  style: _caption.copyWith(
                                    color: _muted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.calendar_month_outlined,
                          color: _muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Appointment type
              LabeledField(
                label: 'Type',
                child: Row(
                  children: [
                    _typeChip(
                      'in_person',
                      'In Person',
                      Icons.meeting_room_outlined,
                    ),
                    const SizedBox(width: 10),
                    _typeChip(
                      'teleconsult',
                      'Teleconsult',
                      Icons.videocam_outlined,
                    ),
                  ],
                ),
              ),

              // Chief complaint
              LabeledField(
                label: 'Chief Complaint',
                child: TextField(
                  controller: _complaint,
                  maxLines: 3,
                  style: _body.copyWith(
                    color: _cs.onSurface,
                  ),
                  decoration: InputDecoration(
                    hintText: 'e.g. Fever for 3 days',
                    hintStyle: _caption.copyWith(
                      color: _muted,
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 20),

              // Confirm booking
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('Confirm Booking'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  // -----------------------------------------------------------------
  // Appointment type selector
  // -----------------------------------------------------------------

  Widget _typeChip(
    String value,
    String label,
    IconData icon,
  ) {
    final selected = _type == value;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _type = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: selected
                ? _cs.primaryContainer
                : _elevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? _cs.primary : _border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? _cs.onPrimaryContainer
                    : _muted,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: _body.copyWith(
                    color: selected
                        ? _cs.onPrimaryContainer
                        : _cs.onSurface,
                    fontWeight: selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------
// Patient picker — filtered by clinic
// -----------------------------------------------------------------

final _patientListProvider =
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

class _PatientPickerScreen extends ConsumerStatefulWidget {
  const _PatientPickerScreen();

  @override
  ConsumerState<_PatientPickerScreen> createState() =>
      _PatientPickerScreenState();
}

class _PatientPickerScreenState
    extends ConsumerState<_PatientPickerScreen> {
  final _search = TextEditingController();

  String _q = '';

  // Theme helpers
  ColorScheme get _cs => Theme.of(context).colorScheme;

  TextTheme get _tt => Theme.of(context).textTheme;

  Color get _border => _cs.outlineVariant;

  Color get _muted => _cs.onSurfaceVariant;

  Color get _elevated => _cs.surfaceContainerHighest;

  TextStyle get _body =>
      _tt.bodyMedium ?? const TextStyle();

  TextStyle get _caption =>
      _tt.bodySmall ?? const TextStyle();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final patientsAsync = ref.watch(_patientListProvider);

    return Scaffold(
      backgroundColor: _cs.surface,
      appBar: AppBar(
        title: const Text('Select Patient'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: _search,
              onChanged: (value) {
                setState(() => _q = value.trim());
              },
              style: _body.copyWith(
                color: _cs.onSurface,
              ),
              decoration: InputDecoration(
                hintText: 'Search by name or PT-...',
                prefixIcon: Icon(
                  Icons.search,
                  color: _muted,
                ),
                suffixIcon: _q.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _search.clear();
                          setState(() => _q = '');
                        },
                        icon: Icon(
                          Icons.close,
                          color: _muted,
                        ),
                      )
                    : null,
              ),
            ),

            const SizedBox(height: 16),

            Expanded(
              child: patientsAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(
                    color: _cs.primary,
                  ),
                ),
                error: (e, _) => Center(
                  child: Text(
                    '$e',
                    style: _body.copyWith(
                      color: _cs.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                data: (list) {
                  final filtered = _q.isEmpty
                      ? list
                      : list.where((patient) {
                          final search = _q.toLowerCase();

                          return patient.fullName
                                  .toLowerCase()
                                  .contains(search) ||
                              patient.patientId
                                  .toLowerCase()
                                  .contains(search) ||
                              patient.phone.contains(_q);
                        }).toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.person_search_outlined,
                            size: 42,
                            color: _muted,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No patients found',
                            style: _body.copyWith(
                              color: _muted,
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 10),
                    itemBuilder: (_, index) {
                      final patient = filtered[index];

                      return ListTile(
                        tileColor: _elevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: _border),
                        ),
                        leading: CircleAvatar(
                          backgroundColor: _cs.primaryContainer,
                          child: Text(
                            patient.fullName.isNotEmpty
                                ? patient.fullName[0].toUpperCase()
                                : '?',
                            style: _body.copyWith(
                              color: _cs.onPrimaryContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        title: Text(
                          patient.fullName,
                          style: _body.copyWith(
                            color: _cs.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${patient.patientId} • ${patient.phone}',
                          style: _caption.copyWith(
                            color: _muted,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: _muted,
                        ),
                        onTap: () {
                          Navigator.of(context).pop(patient);
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
