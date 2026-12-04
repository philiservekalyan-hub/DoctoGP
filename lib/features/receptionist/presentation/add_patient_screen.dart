
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/router.dart';
import '../../../core/models/patient_model.dart';
import '../../../core/services/patient_service.dart';
import '../../../core/widgets/dynamic_row_list.dart';
import '../../../core/widgets/form_section.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/tag_input.dart';
import '../../../core/providers/service_providers.dart';

class AddPatientScreen extends ConsumerStatefulWidget {
  /// Optional prefill from a lab customer match.
  final LabCustomerMatch? prefill;

  const AddPatientScreen({super.key, this.prefill});

  @override
  ConsumerState<AddPatientScreen> createState() => _AddPatientScreenState();
}

class _AddPatientScreenState extends ConsumerState<AddPatientScreen> {
  final _formKey = GlobalKey<FormState>();

  // Personal
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _address = TextEditingController();
  final _city = TextEditingController();
  final _pincode = TextEditingController();
  final _occupation = TextEditingController();
  final _emergencyName = TextEditingController();
  final _emergencyPhone = TextEditingController();
  final _referredBy = TextEditingController();

  String _gender = 'male';
  String? _maritalStatus;
  String? _bloodGroup;
  DateTime? _dob;

  // Medical
  final List<String> _allergies = [];
  final List<String> _chronicConditions = [];
  final _medicationNotes = TextEditingController();

  // Present medications
  final List<Map<String, dynamic>> _currentMedications = [];

  // Past history
  final List<Map<String, dynamic>> _pastMedicalHistory = [];
  final List<Map<String, dynamic>> _pastSurgeries = [];
  final List<Map<String, dynamic>> _pastTreatments = [];

  // Lifestyle
  String? _smoking;
  String? _alcohol;
  String? _diet;
  String? _activity;

  // Notes
  final _doctorNotes = TextEditingController();

  // Adoption
  LabCustomerMatch? _adopted;
  bool _saving = false;

  Color get _primary => Theme.of(context).colorScheme.primary;
  Color get _secondary => Theme.of(context).colorScheme.secondary;
  Color get _tertiary => Theme.of(context).colorScheme.tertiary;
  Color get _error => Theme.of(context).colorScheme.error;
  Color get _success => Theme.of(context).colorScheme.tertiary;
  Color get _info => Theme.of(context).colorScheme.primary;
  Color get _warning => Theme.of(context).colorScheme.error;

  @override
  void initState() {
    super.initState();

    _adopted = widget.prefill;

    final p = widget.prefill;
    if (p != null) {
      _fullName.text = p.fullName;
      _phone.text = p.phone;
      _email.text = p.email;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _fullName,
      _phone,
      _email,
      _address,
      _city,
      _pincode,
      _occupation,
      _emergencyName,
      _emergencyPhone,
      _referredBy,
      _medicationNotes,
      _doctorNotes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // -----------------------------------------------------------------
  // Date picker
  // -----------------------------------------------------------------

  Future<void> _pickDob() async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final picked = await showDatePicker(
      context: context,
      initialDate: _dob ?? DateTime(1990, 1, 1),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: theme.copyWith(
            colorScheme: colors.copyWith(
              primary: colors.primary,
              onPrimary: colors.onPrimary,
              surface: colors.surface,
              onSurface: colors.onSurface,
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: colors.surface,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null && mounted) {
      setState(() => _dob = picked);
    }
  }

  // -----------------------------------------------------------------
  // Theme-aware dropdown
  // -----------------------------------------------------------------

  Widget _dropdown({
    required String? value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    String hint = 'Select',
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          hint: Text(
            hint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          dropdownColor: colors.surface,
          borderRadius: BorderRadius.circular(14),
          iconEnabledColor: colors.onSurfaceVariant,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurface,
          ),
          items: items.map((e) {
            return DropdownMenuItem<String>(
              value: e,
              child: Text(
                e,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            );
          }).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Save
  // -----------------------------------------------------------------

  Future<void> _save() async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (!_formKey.currentState!.validate()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please fill required fields'),
          backgroundColor: colors.error,
        ),
      );
      return;
    }

    final currentUser = await ref.read(currentUserProvider.future);

    if (currentUser == null || currentUser.clinicId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('No clinic linked to your account'),
            backgroundColor: colors.error,
          ),
        );
      }
      return;
    }

    if (!mounted) return;
    setState(() => _saving = true);

    // STEP 1: Search linked labs if not already adopted.
    List<LabCustomerMatch> matches = const [];
    LabCustomerMatch? adopted = _adopted;

    if (adopted == null) {
      try {
        matches = await ref
            .read(patientServiceProvider)
            .findLabCustomersAcrossLinkedLabs(
              clinicId: currentUser.clinicId!,
              phone: _phone.text.trim(),
              email: _email.text.trim().isEmpty
                  ? null
                  : _email.text.trim(),
            );
      } catch (e) {
        debugPrint('[AddPatient] linked lab search failed: $e');
      }

      // STEP 2: Ask receptionist to select an existing record.
      if (matches.isNotEmpty) {
        if (!mounted) return;

        setState(() => _saving = false);

        final confirmed = await _showAdoptionSheet(matches);

        if (confirmed.cancelled) return;

        if (confirmed.match != null) {
          adopted = confirmed.match;
          setState(() => _adopted = adopted);
        }

        setState(() => _saving = true);
      }
    }

    // STEP 3: Build patient model.
    final patient = PatientModel(
      docId: '',
      patientId: adopted?.displayPatientId ?? '',
      fullName: _fullName.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim().isEmpty ? null : _email.text.trim(),
      gender: _gender,
      dob: _dob,
      bloodGroup: _bloodGroup,
      maritalStatus: _maritalStatus,
      occupation:
          _occupation.text.trim().isEmpty ? null : _occupation.text.trim(),
      address:
          _address.text.trim().isEmpty ? null : _address.text.trim(),
      city: _city.text.trim().isEmpty ? null : _city.text.trim(),
      pincode:
          _pincode.text.trim().isEmpty ? null : _pincode.text.trim(),
      emergencyContactName: _emergencyName.text.trim().isEmpty
          ? null
          : _emergencyName.text.trim(),
      emergencyContactPhone: _emergencyPhone.text.trim().isEmpty
          ? null
          : _emergencyPhone.text.trim(),
      referredBy: _referredBy.text.trim().isEmpty
          ? null
          : _referredBy.text.trim(),
      allergies: _allergies,
      chronicConditions: _chronicConditions,
      currentMedicationNotes: _medicationNotes.text.trim().isEmpty
          ? null
          : _medicationNotes.text.trim(),
      currentMedications: _currentMedications,
      pastMedicalHistory: _pastMedicalHistory,
      pastSurgeries: _pastSurgeries,
      pastTreatments: _pastTreatments,
      smoking: _smoking,
      alcohol: _alcohol,
      diet: _diet,
      activityLevel: _activity,
      doctorNotes:
          _doctorNotes.text.trim().isEmpty ? null : _doctorNotes.text.trim(),
      clinicId: currentUser.clinicId,
      createdByUserId: currentUser.uid,
      active: true,
      linkedLabCustomerDocId: adopted?.customerDocId,
      linkedLabClinicId: adopted?.labClinicId,
      linkedLabCustomerDocIds:
          matches.map((m) => m.customerDocId).toList(),
    );

    try {
      final saved =
          await ref.read(patientServiceProvider).addPatient(patient);

      if (!mounted) return;

      await showDialog(
        context: context,
        builder: (dialogContext) {
          final dialogTheme = Theme.of(dialogContext);
          final dialogColors = dialogTheme.colorScheme;

          return AlertDialog(
            backgroundColor: dialogColors.surface,
            title: Text(
              'Patient Added',
              style: dialogTheme.textTheme.titleLarge?.copyWith(
                color: dialogColors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Patient ID',
                  style: dialogTheme.textTheme.labelMedium?.copyWith(
                    color: dialogColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  saved.patientId,
                  style: dialogTheme.textTheme.headlineSmall?.copyWith(
                    color: dialogColors.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${saved.fullName} • ${saved.phone}',
                  style: dialogTheme.textTheme.bodyMedium?.copyWith(
                    color: dialogColors.onSurfaceVariant,
                  ),
                ),
                if (saved.isLabAdopted) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: dialogColors.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: dialogColors.primary.withOpacity(.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.link_rounded,
                          color: dialogColors.primary,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Linked to existing lab record · history preserved',
                            style: dialogTheme.textTheme.bodySmall?.copyWith(
                              color: dialogColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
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
          backgroundColor: colors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // -----------------------------------------------------------------
  // Adoption confirmation sheet
  // -----------------------------------------------------------------

  Future<_AdoptionResult> _showAdoptionSheet(
    List<LabCustomerMatch> matches,
  ) async {
    final result = await showModalBottomSheet<_AdoptionResult>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colors = theme.colorScheme;

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.person_search_rounded,
                        color: colors.primary,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        matches.length == 1
                            ? 'A record already exists'
                            : '${matches.length} records found',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'This patient already has a record in a linked lab. '
                  'Using the existing ID keeps their history continuous.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),

                ...matches.map(
                  (m) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.of(sheetContext).pop(
                        _AdoptionResult(match: m),
                      ),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: colors.outlineVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m.fullName,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: colors.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${m.displayPatientId} • ${m.labName}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${m.phone} • ${m.email}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Icon(
                                  Icons.check_circle_rounded,
                                  color: colors.tertiary,
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Use this ID',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: colors.tertiary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                OutlinedButton.icon(
                  onPressed: () => Navigator.of(sheetContext).pop(
                    const _AdoptionResult(match: null),
                  ),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text(
                    'Not the same person — create new PT- ID',
                    textAlign: TextAlign.center,
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.onSurfaceVariant,
                    side: BorderSide(color: colors.outlineVariant),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    return result ?? const _AdoptionResult.cancelled();
  }

  // -----------------------------------------------------------------
  // Build
  // -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        title: const Text('Add Patient'),
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.primary,
                    ),
                  )
                : Icon(
                    Icons.check_rounded,
                    color: colors.primary,
                  ),
            label: Text(
              'Save',
              style: TextStyle(color: colors.primary),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_adopted != null) _adoptionBanner(),
            _sectionPersonal(),
            _sectionMedical(),
            _sectionCurrentMedication(),
            _sectionPastHistory(),
            _sectionPastTreatment(),
            _sectionLifestyle(),
            _sectionNotes(),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  _saving ? 'Saving...' : 'Save Patient',
                ),
              ),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Adoption banner
  // -----------------------------------------------------------------

  Widget _adoptionBanner() {
    final a = _adopted!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GlassCard(
        borderColor: colors.primary.withOpacity(.4),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                Icons.link_rounded,
                color: colors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Using existing lab ID',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${a.displayPatientId} • ${a.labName}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _adopted = null),
              style: TextButton.styleFrom(
                foregroundColor: colors.onSurfaceVariant,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 0),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // FORM SECTIONS
  // -----------------------------------------------------------------

  Widget _sectionPersonal() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return FormSection(
      title: 'Personal Details',
      icon: Icons.person_outline_rounded,
      accent: colors.primary,
      children: [
        LabeledField(
          label: 'Full Name',
          required: true,
          child: DarkTextField(
            controller: _fullName,
            hint: 'e.g. Rahul Mehta',
            icon: Icons.person_outline,
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
        ),
        LabeledField(
          label: 'Phone Number',
          required: true,
          child: DarkTextField(
            controller: _phone,
            hint: '+91 98xxxxxxxx',
            keyboardType: TextInputType.phone,
            icon: Icons.phone_outlined,
            validator: (v) =>
                (v == null || v.trim().length < 10) ? 'Required' : null,
          ),
        ),
        LabeledField(
          label: 'Email',
          child: DarkTextField(
            controller: _email,
            hint: 'patient@email.com',
            keyboardType: TextInputType.emailAddress,
            icon: Icons.alternate_email_rounded,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Gender',
                child: _dropdown(
                  value: _gender,
                  items: const ['male', 'female', 'other'],
                  onChanged: (v) => setState(() => _gender = v!),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Date of Birth',
                child: GestureDetector(
                  onTap: _pickDob,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.outlineVariant,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_outlined,
                          color: colors.onSurfaceVariant,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _dob == null
                                ? 'Select date'
                                : '${_dob!.day}/${_dob!.month}/${_dob!.year}',
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: _dob == null
                                  ? colors.onSurfaceVariant
                                  : colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Blood Group',
                child: _dropdown(
                  value: _bloodGroup,
                  items: const [
                    'A+', 'A-', 'B+', 'B-',
                    'AB+', 'AB-', 'O+', 'O-'
                  ],
                  onChanged: (v) => setState(() => _bloodGroup = v),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Marital Status',
                child: _dropdown(
                  value: _maritalStatus,
                  items: const [
                    'Single', 'Married', 'Divorced', 'Widowed'
                  ],
                  onChanged: (v) => setState(() => _maritalStatus = v),
                ),
              ),
            ),
          ],
        ),
        LabeledField(
          label: 'Occupation',
          child: DarkTextField(
            controller: _occupation,
            hint: 'e.g. Software Engineer',
            icon: Icons.work_outline_rounded,
          ),
        ),
        LabeledField(
          label: 'Address',
          child: DarkTextField(
            controller: _address,
            hint: 'Street, area',
            maxLines: 2,
            icon: Icons.home_outlined,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'City',
                child: DarkTextField(
                  controller: _city,
                  hint: 'City',
                  icon: Icons.location_city_outlined,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Pincode',
                child: DarkTextField(
                  controller: _pincode,
                  hint: '560001',
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
          ],
        ),
        LabeledField(
          label: 'Emergency Contact Name',
          child: DarkTextField(
            controller: _emergencyName,
            hint: 'Full name',
            icon: Icons.emergency_outlined,
          ),
        ),
        LabeledField(
          label: 'Emergency Contact Phone',
          child: DarkTextField(
            controller: _emergencyPhone,
            hint: '+91 98xxxxxxxx',
            keyboardType: TextInputType.phone,
            icon: Icons.phone_in_talk_outlined,
          ),
        ),
        LabeledField(
          label: 'Referred By (optional)',
          child: DarkTextField(
            controller: _referredBy,
            hint: 'Doctor or clinic name',
            icon: Icons.share_outlined,
          ),
        ),
      ],
    );
  }

  Widget _sectionMedical() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Medical Details',
      icon: Icons.monitor_heart_outlined,
      accent: colors.error,
      children: [
        LabeledField(
          label: 'Known Allergies',
          child: TagInput(
            tags: _allergies,
            hint: 'e.g. Penicillin',
            accent: colors.error,
            onChanged: (v) => setState(() {
              _allergies
                ..clear()
                ..addAll(v);
            }),
          ),
        ),
        LabeledField(
          label: 'Chronic Conditions',
          child: TagInput(
            tags: _chronicConditions,
            hint: 'e.g. Diabetes, Hypertension',
            accent: colors.tertiary,
            onChanged: (v) => setState(() {
              _chronicConditions
                ..clear()
                ..addAll(v);
            }),
          ),
        ),
        LabeledField(
          label: 'Additional Medical Notes',
          child: DarkTextField(
            controller: _medicationNotes,
            hint: 'Any notes the doctor should know',
            maxLines: 3,
          ),
        ),
      ],
    );
  }

  Widget _sectionCurrentMedication() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Present Medication',
      icon: Icons.medication_outlined,
      accent: colors.tertiary,
      initiallyExpanded: false,
      children: [
        DynamicRowList(
          items: _currentMedications,
          accent: colors.tertiary,
          addLabel: 'Add Medication',
          fields: const [
            FieldSpec(
              key: 'name',
              label: 'Medicine',
              hint: 'e.g. Metformin',
            ),
            FieldSpec(
              key: 'dose',
              label: 'Dose',
              hint: 'e.g. 500mg',
            ),
            FieldSpec(
              key: 'frequency',
              label: 'Frequency',
              hint: 'e.g. Twice daily',
            ),
            FieldSpec(
              key: 'since',
              label: 'Since',
              hint: 'e.g. 6 months',
            ),
          ],
          onChanged: (v) => setState(() {
            _currentMedications
              ..clear()
              ..addAll(v);
          }),
        ),
      ],
    );
  }

  Widget _sectionPastHistory() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Past Medical History',
      icon: Icons.history_rounded,
      accent: colors.secondary,
      initiallyExpanded: false,
      children: [
        LabeledField(
          label: 'Significant Illnesses',
          child: DynamicRowList(
            items: _pastMedicalHistory,
            accent: colors.secondary,
            addLabel: 'Add Illness',
            fields: const [
              FieldSpec(
                key: 'condition',
                label: 'Condition',
                hint: 'e.g. Typhoid',
              ),
              FieldSpec(
                key: 'year',
                label: 'Year',
                hint: 'e.g. 2018',
              ),
              FieldSpec(
                key: 'notes',
                label: 'Notes',
                hint: 'Optional',
              ),
            ],
            onChanged: (v) => setState(() {
              _pastMedicalHistory
                ..clear()
                ..addAll(v);
            }),
          ),
        ),
        const SizedBox(height: 16),
        LabeledField(
          label: 'Past Surgeries',
          child: DynamicRowList(
            items: _pastSurgeries,
            accent: colors.secondary,
            addLabel: 'Add Surgery',
            fields: const [
              FieldSpec(
                key: 'procedure',
                label: 'Procedure',
                hint: 'e.g. Appendectomy',
              ),
              FieldSpec(
                key: 'hospital',
                label: 'Hospital',
                hint: 'Hospital name',
              ),
              FieldSpec(
                key: 'year',
                label: 'Year',
                hint: 'e.g. 2021',
              ),
            ],
            onChanged: (v) => setState(() {
              _pastSurgeries
                ..clear()
                ..addAll(v);
            }),
          ),
        ),
      ],
    );
  }

  Widget _sectionPastTreatment() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Past Treatment',
      icon: Icons.medical_information_outlined,
      accent: colors.tertiary,
      initiallyExpanded: false,
      children: [
        DynamicRowList(
          items: _pastTreatments,
          accent: colors.tertiary,
          addLabel: 'Add Treatment',
          fields: const [
            FieldSpec(
              key: 'condition',
              label: 'Condition',
              hint: 'e.g. Pneumonia',
            ),
            FieldSpec(
              key: 'treatment',
              label: 'Treatment Given',
              hint: 'e.g. IV antibiotics, 5 days',
            ),
            FieldSpec(
              key: 'doctor',
              label: 'Doctor / Hospital',
              hint: 'Name',
            ),
            FieldSpec(
              key: 'year',
              label: 'Year',
              hint: 'e.g. 2023',
            ),
          ],
          onChanged: (v) => setState(() {
            _pastTreatments
              ..clear()
              ..addAll(v);
          }),
        ),
      ],
    );
  }

  Widget _sectionLifestyle() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Lifestyle',
      icon: Icons.self_improvement_rounded,
      accent: colors.primary,
      initiallyExpanded: false,
      children: [
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Smoking',
                child: _dropdown(
                  value: _smoking,
                  items: const ['Never', 'Occasional', 'Regular'],
                  onChanged: (v) => setState(() => _smoking = v),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Alcohol',
                child: _dropdown(
                  value: _alcohol,
                  items: const ['Never', 'Occasional', 'Regular'],
                  onChanged: (v) => setState(() => _alcohol = v),
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Diet',
                child: _dropdown(
                  value: _diet,
                  items: const [
                    'Vegetarian',
                    'Non-vegetarian',
                    'Vegan',
                    'Mixed',
                  ],
                  onChanged: (v) => setState(() => _diet = v),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Activity',
                child: _dropdown(
                  value: _activity,
                  items: const [
                    'Sedentary',
                    'Light',
                    'Moderate',
                    'Active',
                  ],
                  onChanged: (v) => setState(() => _activity = v),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _sectionNotes() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Doctor Notes',
      icon: Icons.notes_rounded,
      accent: colors.onSurfaceVariant,
      initiallyExpanded: false,
      children: [
        LabeledField(
          label: 'Additional Notes',
          child: DarkTextField(
            controller: _doctorNotes,
            hint: 'Any other observations',
            maxLines: 4,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------
// Adoption result type
// -----------------------------------------------------------------

class _AdoptionResult {
  final LabCustomerMatch? match;
  final bool cancelled;

  const _AdoptionResult({
    this.match,
    this.cancelled = false,
  });

  const _AdoptionResult.cancelled()
      : match = null,
        cancelled = true;
}
