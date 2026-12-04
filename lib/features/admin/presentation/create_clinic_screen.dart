
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/admin_service.dart';
import '../../../core/widgets/form_section.dart';
import '../../../core/widgets/labeled_field.dart';
import '../../../core/widgets/tag_input.dart';
import '../../../shared/widgets/clinic_app_bar.dart';

class CreateClinicScreen extends ConsumerStatefulWidget {
  final bool embedded;

  const CreateClinicScreen({super.key, this.embedded = false});

  @override
  ConsumerState<CreateClinicScreen> createState() =>
      _CreateClinicScreenState();
}

class _CreateClinicScreenState
    extends ConsumerState<CreateClinicScreen> {
  final _formKey = GlobalKey<FormState>();

  String _type = 'clinic';

  // Identity
  final _clinicCode = TextEditingController();
  final _name = TextEditingController();
  final _displayName = TextEditingController();
  final _tagline = TextEditingController();

  // Contact
  final _primaryPhone = TextEditingController();
  final _secondaryPhone = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _whatsappNumber = TextEditingController();

  // Address
  final _line1 = TextEditingController();
  final _line2 = TextEditingController();
  final _area = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _pincode = TextEditingController();

  // Registration
  final _clinicRegNumber = TextEditingController();
  final _gstNumber = TextEditingController();
  final _panNumber = TextEditingController();
  final _dltEntityId = TextEditingController();

  // Financial
  final _consultationFee =
      TextEditingController(text: '500');
  final _followUpFee =
      TextEditingController(text: '250');
  final _teleconsultFee =
      TextEditingController(text: '400');
  final _upiId = TextEditingController();
  final List<String> _paymentMethods = ['cash', 'upi'];

  // Appointment defaults
  final _slotDuration =
      TextEditingController(text: '15');
  final _maxAdvanceDays =
      TextEditingController(text: '30');
  final _confirmationWindow =
      TextEditingController(text: '24');
  final _tokenPrefix =
      TextEditingController(text: 'A');

  // Owner
  final _ownerEmail = TextEditingController();
  final _ownerName = TextEditingController();
  final _ownerPhone = TextEditingController();

  bool _ownerIsDoctor = false;

  // Subscription pricing
  String? _selectedPricingPlanId;
  Map<String, dynamic>? _selectedPricingPlan;
  String _billingCycle = 'monthly';

  bool _whatsappEnabled = true;
  bool _acceptsInsurance = false;
  bool _saving = false;

  static const Map<String, String> _billingCycleLabels = {
    'monthly': 'Monthly',
    'quarterly': 'Quarterly',
    'halfYearly': 'Half-yearly',
    'yearly': 'Yearly',
  };

  @override
  void dispose() {
    for (final controller in [
      _name,
      _displayName,
      _tagline,
      _primaryPhone,
      _secondaryPhone,
      _email,
      _website,
      _whatsappNumber,
      _line1,
      _line2,
      _area,
      _city,
      _state,
      _pincode,
      _clinicRegNumber,
      _gstNumber,
      _panNumber,
      _dltEntityId,
      _consultationFee,
      _followUpFee,
      _teleconsultFee,
      _upiId,
      _slotDuration,
      _maxAdvanceDays,
      _confirmationWindow,
      _tokenPrefix,
      _ownerEmail,
      _ownerName,
      _ownerPhone,
      _clinicCode,
    ]) {
      controller.dispose();
    }

    super.dispose();
  }

  String _generateCode() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final suffix =
        (now % 100000).toString().padLeft(5, '0');

    return _type == 'lab'
        ? 'DGP-LAB-$suffix'
        : 'DGP-CLN-$suffix';
  }

  List<MapEntry<String, String>> _availableBillingCycles(
    Map<String, dynamic>? plan,
  ) {
    final rawOptions = plan?['pricingOptions'];

    if (rawOptions is! Map) {
      return [];
    }

    return _billingCycleLabels.entries
        .where((entry) => rawOptions.containsKey(entry.key))
        .toList();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      final colors = Theme.of(context).colorScheme;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Please fill required fields'),
          backgroundColor: colors.error,
        ),
      );
      return;
    }

    if (_selectedPricingPlanId == null ||
        _selectedPricingPlan == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a subscription plan'),
        ),
      );
      return;
    }

    final availableCycles =
        _availableBillingCycles(_selectedPricingPlan);

    if (availableCycles.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The selected plan has no configured billing options.',
          ),
        ),
      );
      return;
    }

    if (!availableCycles.any(
      (cycle) => cycle.key == _billingCycle,
    )) {
      setState(() {
        _billingCycle = availableCycles.first.key;
      });
    }

    setState(() => _saving = true);

    try {
      // -------------------------------------------------------
      // 1. Re-fetch and validate the master pricing plan.
      // -------------------------------------------------------

      final pricingPlanSnap = await FirebaseFirestore.instance
          .collection('subscriptionPricing')
          .doc(_selectedPricingPlanId)
          .get();

      if (!pricingPlanSnap.exists) {
        throw Exception(
          'Selected subscription plan no longer exists.',
        );
      }

      final pricingPlan = pricingPlanSnap.data()!;

      if (pricingPlan['isActive'] != true) {
        throw Exception(
          'Selected subscription plan is inactive.',
        );
      }

      if (pricingPlan['entityType'] != _type) {
        throw Exception(
          'Selected subscription plan does not match $_type.',
        );
      }

      final pricingOptionsRaw =
          pricingPlan['pricingOptions'];

      if (pricingOptionsRaw is! Map) {
        throw Exception(
          'Subscription pricing options are missing.',
        );
      }

      final selectedOptionRaw =
          pricingOptionsRaw[_billingCycle];

      if (selectedOptionRaw is! Map) {
        throw Exception(
          'The selected billing cycle is not configured.',
        );
      }

      final selectedOption =
          Map<String, dynamic>.from(selectedOptionRaw);

      final amount =
          (selectedOption['amount'] as num?)?.toDouble();

      final months =
          (selectedOption['months'] as num?)?.toInt();

      final durationRaw = pricingPlan['durationDays'];

      if (durationRaw is! Map) {
        throw Exception(
          'Subscription duration configuration is missing.',
        );
      }

      final durationMap =
          Map<String, dynamic>.from(durationRaw);

      final durationDays =
          (durationMap[_billingCycle] as num?)?.toInt();

      if (amount == null ||
          amount <= 0 ||
          months == null ||
          months <= 0 ||
          durationDays == null ||
          durationDays <= 0) {
        throw Exception(
          'Subscription pricing or duration configuration is invalid.',
        );
      }

      final planCode =
          (pricingPlan['planCode'] ?? '').toString().trim();

      final planName =
          (pricingPlan['planName'] ?? '').toString().trim();

      if (planCode.isEmpty || planName.isEmpty) {
        throw Exception(
          'Subscription plan code or name is missing.',
        );
      }

      final planDescription =
          (pricingPlan['description'] ?? '').toString();

      final planFeatures = pricingPlan['features'] is List
          ? List<String>.from(pricingPlan['features'])
          : <String>[];

      final discountPercent =
          (selectedOption['discountPercent'] as num?)
                  ?.toDouble() ??
              0;

      // -------------------------------------------------------
      // 2. Prepare clinic/lab entity data.
      // -------------------------------------------------------

      final entityCode = _clinicCode.text.trim().isEmpty
          ? _generateCode()
          : _clinicCode.text.trim().toUpperCase();

      final data = <String, dynamic>{
        'type': _type,
        'name': _name.text.trim(),
        'displayName': _displayName.text.trim().isEmpty
            ? _name.text.trim()
            : _displayName.text.trim(),
        'tagline': _tagline.text.trim().isEmpty
            ? null
            : _tagline.text.trim(),

        'clinicCode': entityCode,

        // Contact
        'primaryPhone': _primaryPhone.text.trim(),
        'secondaryPhone':
            _secondaryPhone.text.trim().isEmpty
                ? null
                : _secondaryPhone.text.trim(),
        'email': _email.text.trim().isEmpty
            ? null
            : _email.text.trim().toLowerCase(),
        'website': _website.text.trim().isEmpty
            ? null
            : _website.text.trim(),
        'whatsappNumber':
            _whatsappNumber.text.trim().isEmpty
                ? null
                : _whatsappNumber.text.trim(),

        // Owner information
        'clinicOwnerName': _ownerName.text.trim(),
        'ownerEmail': _ownerEmail.text.trim().isEmpty
            ? null
            : _ownerEmail.text.trim().toLowerCase(),
        'ownerPhone': _ownerPhone.text.trim().isEmpty
            ? null
            : _ownerPhone.text.trim(),

        'orgType': _type,
        'ownerIsDoctor':
            _ownerIsDoctor || _type == 'clinic',
        'ownerIsLabOwner': _type == 'lab',

        // Address
        'practiceAddress': {
          'line1': _line1.text.trim(),
          'line2': _line2.text.trim().isEmpty
              ? null
              : _line2.text.trim(),
          'area': _area.text.trim(),
          'city': _city.text.trim(),
          'state': _state.text.trim(),
          'pincode': _pincode.text.trim(),
          'country': 'India',
        },

        // Registration
        'clinicRegistrationNumber':
            _clinicRegNumber.text.trim().isEmpty
                ? null
                : _clinicRegNumber.text.trim(),
        'gstNumber': _gstNumber.text.trim().isEmpty
            ? null
            : _gstNumber.text.trim(),
        'panNumber': _panNumber.text.trim().isEmpty
            ? null
            : _panNumber.text.trim(),
        'dltEntityId': _dltEntityId.text.trim().isEmpty
            ? null
            : _dltEntityId.text.trim(),

        'timezone': 'Asia/Kolkata',
        'whatsappEnabled': _whatsappEnabled,
        'pushNotificationsEnabled': true,
        'emailEnabled': true,

        // Subscription metadata
        'subscriptionPlan': planCode,
        'subscriptionPlanId': _selectedPricingPlanId,
        'subscriptionPlanCode': planCode,
        'subscriptionPlanName': planName,
        'subscriptionBillingCycle': _billingCycle,
        'subscriptionStatus': 'pending_payment',

        // Clinic-only settings
        if (_type == 'clinic') ...{
          'currency': 'INR',
          'taxPercent': 18,
          'consultationFee':
              int.tryParse(_consultationFee.text.trim()) ?? 500,
          'followUpFee':
              int.tryParse(_followUpFee.text.trim()) ?? 250,
          'teleconsultFee':
              int.tryParse(_teleconsultFee.text.trim()) ?? 400,
          'acceptsInsurance': _acceptsInsurance,
          'paymentMethods': List<String>.from(_paymentMethods),
          'upiId': _upiId.text.trim().isEmpty
              ? null
              : _upiId.text.trim(),
          'slotDurationMinutes':
              int.tryParse(_slotDuration.text.trim()) ?? 15,
          'maxAdvanceBookingDays':
              int.tryParse(_maxAdvanceDays.text.trim()) ?? 30,
          'confirmationWindowHours':
              int.tryParse(_confirmationWindow.text.trim()) ?? 24,
          'tokenPrefix': _tokenPrefix.text.trim().isEmpty
              ? 'A'
              : _tokenPrefix.text.trim().toUpperCase(),
          'featureFlags': {
            'teleconsult': true,
            'abdm': false,
          },
        },
      };

      // -------------------------------------------------------
      // 3. Create the clinic or lab.
      // -------------------------------------------------------

      final clinicId = await ref
          .read(adminServiceProvider)
          .createClinic(data);

      if (clinicId.isEmpty) {
        throw Exception(
          'Clinic/Lab creation did not return a valid ID.',
        );
      }

      // -------------------------------------------------------
      // 4. Create one canonical subscription document.
      //
      // The document ID is based on entity type and entity ID.
      // Payment webhook will activate this document.
      // -------------------------------------------------------

      final subscriptionRef = FirebaseFirestore.instance
          .collection('subscriptions')
          .doc('${_type}__$clinicId');

      await subscriptionRef.set({
        'entityType': _type,
        'entityId': clinicId,
        'entityName': _name.text.trim(),
        'entityCode': entityCode,

        // Master pricing plan reference
        'pricingPlanId': _selectedPricingPlanId,
        'planCode': planCode,
        'planName': planName,
        'planType': '${_type}_$_billingCycle',

        // Plan details snapshot
        'description': planDescription,
        'features': planFeatures,

        // Billing selection
        'billingCycle': _billingCycle,
        'billingMonths': months,
        'durationDays': durationDays,
        'discountPercent': discountPercent,

        // Total amount payable
        'amountInr': amount,
        'planAmount': amount,
        'currency': 'INR',

        // Payment has not yet been verified.
        'currentPeriodStart': null,
        'currentPeriodEnd': null,

        'status': 'pending_payment',
        'autoRenew': false,
        'cancelAtPeriodEnd': false,
        'gracePeriodDays': 7,

        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // -------------------------------------------------------
      // 5. Attach owner, if an email was provided.
      // -------------------------------------------------------

      String? ownerAttachMessage;

      if (_ownerEmail.text.trim().isNotEmpty) {
        String? uid;

        try {
          uid = await ref
              .read(adminServiceProvider)
              .findUserIdByEmail(
                _ownerEmail.text.trim(),
              );
        } catch (e) {
          debugPrint(
            'createClinic: findUserIdByEmail failed '
            'email=${_ownerEmail.text.trim()} error=$e',
          );
        }

        if (uid == null) {
          ownerAttachMessage =
              '${_type == 'lab' ? 'Lab' : 'Clinic'} created. '
              'Owner email not found in users. '
              'They must sign up first, then you can link them.';
        } else {
          final effectiveIsDoctor =
              _ownerIsDoctor || _type == 'clinic';

          try {
            await ref
                .read(adminServiceProvider)
                .attachClinicToUser(
                  userId: uid,
                  clinicId: clinicId,
                  role: 'owner',
                  orgType: _type,
                  isDoctor: effectiveIsDoctor,
                  isLabOwner: _type == 'lab',
                );

            final ownerSnap = await FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .get();

            final ownerData = ownerSnap.data() ?? {};

            final missing = <String>[
              if (ownerData['orgType'] != _type) 'orgType',
              if (ownerData['clinicId'] != clinicId) 'clinicId',
              if (ownerData['role'] != 'owner') 'role',
              if (ownerData['isDoctor'] != effectiveIsDoctor)
                'isDoctor',
              if (ownerData['isLabOwner'] != (_type == 'lab'))
                'isLabOwner',
              if (ownerData['active'] != true) 'active',
            ];

            debugPrint(
              'createClinic: owner linked uid=$uid '
              'clinic=$clinicId orgType=$_type '
              'isDoctor=$effectiveIsDoctor '
              'isLabOwner=${_type == 'lab'} '
              'missing=${missing.isEmpty ? "none" : missing.join(",")}',
            );

            ownerAttachMessage = missing.isEmpty
                ? 'Owner account linked.'
                : 'Owner link partially failed. Missing on user doc: '
                    '${missing.join(", ")}. Check Firestore rules.';
          } catch (e) {
            debugPrint(
              'createClinic: attachClinicToUser FAILED '
              'uid=$uid clinic=$clinicId orgType=$_type '
              'isDoctor=$effectiveIsDoctor error=$e',
            );

            ownerAttachMessage =
                '${_type == 'lab' ? 'Lab' : 'Clinic'} created, '
                'but owner link failed: $e';
          }
        }
      }

      // -------------------------------------------------------
      // 6. Show confirmation.
      // -------------------------------------------------------

      if (!mounted) return;

      final colors = Theme.of(context).colorScheme;
      final theme = Theme.of(context);

      final billingLabel =
          _billingCycleLabels[_billingCycle] ?? _billingCycle;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: colors.surfaceContainer,
          title: Text(
            _type == 'lab' ? 'Lab Created' : 'Clinic Created',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _type == 'lab' ? 'Lab ID' : 'Clinic ID',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              SelectableText(
                clinicId,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _name.text.trim(),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Subscription: $planName ($billingLabel)',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                'Amount: ₹${amount.toStringAsFixed(2)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                'Status: Pending Payment',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              if (ownerAttachMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  ownerAttachMessage,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );

      // -------------------------------------------------------
      // 7. Reset form.
      // -------------------------------------------------------

      if (!mounted) return;

      _formKey.currentState?.reset();

      for (final controller in [
        _name,
        _displayName,
        _tagline,
        _primaryPhone,
        _secondaryPhone,
        _email,
        _website,
        _whatsappNumber,
        _line1,
        _line2,
        _area,
        _city,
        _state,
        _pincode,
        _clinicRegNumber,
        _gstNumber,
        _panNumber,
        _dltEntityId,
        _upiId,
        _ownerEmail,
        _ownerName,
        _ownerPhone,
        _clinicCode,
      ]) {
        controller.clear();
      }

      setState(() {
        _selectedPricingPlanId = null;
        _selectedPricingPlan = null;
        _billingCycle = 'monthly';

        _ownerIsDoctor = false;
        _whatsappEnabled = true;
        _acceptsInsurance = false;

        _paymentMethods
          ..clear()
          ..addAll(['cash', 'upi']);

        _consultationFee.text = '500';
        _followUpFee.text = '250';
        _teleconsultFee.text = '400';
        _slotDuration.text = '15';
        _maxAdvanceDays.text = '30';
        _confirmationWindow.text = '24';
        _tokenPrefix.text = 'A';
      });

      if (!widget.embedded && mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;

      debugPrint('createClinic: save failed: $e');

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor:
              Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final title =
        _type == 'lab' ? 'Create Lab' : 'Create Clinic';

    final body = Form(
      key: _formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionType(),
          const SizedBox(height: 8),
          _sectionIdentity(),
          _sectionContact(),
          _sectionAddress(),
          _sectionRegistration(),

          if (_type == 'clinic') ...[
            _sectionFinancial(),
            _sectionAppointments(),
          ],

          _sectionPlan(),
          _sectionOwner(),

          const SizedBox(height: 20),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(Icons.check_rounded),
              label: Text(
                _saving
                    ? 'Creating...'
                    : (_type == 'lab'
                        ? 'Create Lab'
                        : 'Create Clinic'),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                disabledBackgroundColor:
                    colors.surfaceContainerHighest,
                disabledForegroundColor:
                    colors.onSurfaceVariant,
                padding:
                    const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),

          const SizedBox(height: 40),
        ],
      ),
    );

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: ClinicAppBar(
        title: title,
        showBackButton: !widget.embedded,
      ),
      body: SafeArea(child: body),
    );
  }

  // ============================================================
  // ENTITY TYPE
  // ============================================================

  Widget _sectionType() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Entity Type',
      icon: Icons.category_outlined,
      accent: colors.secondary,
      children: [
        Row(
          children: [
            Expanded(
              child: _typeTile(
                value: 'clinic',
                icon: Icons.local_hospital_outlined,
                label: 'Clinic',
                subtitle:
                    'GP doctors, patients, appointments',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _typeTile(
                value: 'lab',
                icon: Icons.science_outlined,
                label: 'Lab',
                subtitle: 'Diagnostic tests and reports',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _typeTile({
    required String value,
    required IconData icon,
    required String label,
    required String subtitle,
  }) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final selected = _type == value;

    return GestureDetector(
      onTap: () {
        if (_type == value || _saving) return;

        setState(() {
          _type = value;
          _selectedPricingPlanId = null;
          _selectedPricingPlan = null;
          _billingCycle = 'monthly';

          if (value != 'lab') {
            _ownerIsDoctor = false;
          }
        });
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? colors.primaryContainer
              : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? colors.primary
                : colors.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              color: selected
                  ? colors.primary
                  : colors.onSurfaceVariant,
              size: 22,
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: selected
                    ? FontWeight.w600
                    : FontWeight.w400,
                color: selected
                    ? colors.primary
                    : colors.onSurface,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // IDENTITY
  // ============================================================

  Widget _sectionIdentity() {
    final colors = Theme.of(context).colorScheme;
    final isLab = _type == 'lab';

    return FormSection(
      title: isLab ? 'Lab Identity' : 'Clinic Identity',
      icon: isLab
          ? Icons.science_outlined
          : Icons.business_rounded,
      accent: colors.secondary,
      children: [
        LabeledField(
          label: isLab ? 'Lab Name' : 'Clinic Name',
          required: true,
          child: DarkTextField(
            controller: _name,
            hint: isLab
                ? 'e.g. Bhaskar Path Lab'
                : 'e.g. Sharma Family Clinic',
            icon: isLab
                ? Icons.science_outlined
                : Icons.local_hospital_outlined,
            validator: (v) =>
                (v == null || v.trim().isEmpty)
                    ? 'Required'
                    : null,
          ),
        ),

        LabeledField(
          label: 'Display Name (short form)',
          child: DarkTextField(
            controller: _displayName,
            hint: isLab
                ? 'e.g. Bhaskar Lab'
                : 'e.g. Sharma Clinic',
            icon: Icons.short_text_rounded,
          ),
        ),

        LabeledField(
          label: 'Tagline',
          child: DarkTextField(
            controller: _tagline,
            hint: isLab
                ? 'e.g. Accurate reports, on time'
                : 'e.g. Caring for families since 2005',
            icon: Icons.format_quote_rounded,
          ),
        ),

        LabeledField(
          label: isLab
              ? 'Lab Owner Name'
              : 'Clinic Owner Name',
          child: DarkTextField(
            controller: _ownerName,
            hint: 'e.g. Dr. Ananya Sharma',
            icon: Icons.person_outline_rounded,
          ),
        ),

        LabeledField(
          label: isLab
              ? 'Owner Email (optional)'
              : 'Owner Email (optional)',
          child: DarkTextField(
            controller: _ownerEmail,
            hint: 'owner@example.in',
            icon: Icons.alternate_email_rounded,
            keyboardType: TextInputType.emailAddress,
          ),
        ),

        LabeledField(
          label: isLab
              ? 'Lab Code (staff use this to join)'
              : 'Clinic Code (staff use this to join)',
          child: DarkTextField(
            controller: _clinicCode,
            hint: 'Leave blank to auto-generate',
            icon: Icons.qr_code_rounded,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // CONTACT
  // ============================================================

  Widget _sectionContact() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Contact',
      icon: Icons.contact_phone_outlined,
      accent: colors.primary,
      initiallyExpanded: false,
      children: [
        LabeledField(
          label: 'Primary Phone',
          required: true,
          child: DarkTextField(
            controller: _primaryPhone,
            hint: '+91 80 4567 8900',
            keyboardType: TextInputType.phone,
            icon: Icons.phone_outlined,
            validator: (v) =>
                (v == null || v.trim().isEmpty)
                    ? 'Required'
                    : null,
          ),
        ),

        LabeledField(
          label: 'Secondary Phone',
          child: DarkTextField(
            controller: _secondaryPhone,
            hint: '+91 80 4567 8901',
            keyboardType: TextInputType.phone,
            icon: Icons.phone_iphone_outlined,
          ),
        ),

        LabeledField(
          label: 'Email',
          child: DarkTextField(
            controller: _email,
            hint: 'hello@example.in',
            keyboardType: TextInputType.emailAddress,
            icon: Icons.alternate_email_rounded,
          ),
        ),

        LabeledField(
          label: 'WhatsApp Number',
          child: DarkTextField(
            controller: _whatsappNumber,
            hint: '+91 98765 43210',
            keyboardType: TextInputType.phone,
            icon: Icons.chat_rounded,
          ),
        ),

        LabeledField(
          label: 'Website',
          child: DarkTextField(
            controller: _website,
            hint: 'https://example.in',
            keyboardType: TextInputType.url,
            icon: Icons.language_rounded,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // ADDRESS
  // ============================================================

  Widget _sectionAddress() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Address',
      icon: Icons.location_on_outlined,
      accent: colors.tertiary,
      initiallyExpanded: false,
      children: [
        LabeledField(
          label: 'Address Line 1',
          required: true,
          child: DarkTextField(
            controller: _line1,
            hint: 'Building / street',
            validator: (v) =>
                (v == null || v.trim().isEmpty)
                    ? 'Required'
                    : null,
          ),
        ),

        LabeledField(
          label: 'Address Line 2',
          child: DarkTextField(
            controller: _line2,
            hint: 'Landmark (optional)',
          ),
        ),

        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Area',
                child: DarkTextField(
                  controller: _area,
                  hint: 'Indiranagar',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Pincode',
                required: true,
                child: DarkTextField(
                  controller: _pincode,
                  hint: '560001',
                  keyboardType: TextInputType.number,
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Required'
                          : null,
                ),
              ),
            ),
          ],
        ),

        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'City',
                required: true,
                child: DarkTextField(
                  controller: _city,
                  hint: 'Bengaluru',
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Required'
                          : null,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'State',
                required: true,
                child: DarkTextField(
                  controller: _state,
                  hint: 'Karnataka',
                  validator: (v) =>
                      (v == null || v.trim().isEmpty)
                          ? 'Required'
                          : null,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ============================================================
  // REGISTRATION
  // ============================================================

  Widget _sectionRegistration() {
    final colors = Theme.of(context).colorScheme;

    return FormSection(
      title: 'Registration & Compliance',
      icon: Icons.verified_outlined,
      accent: colors.tertiary,
      initiallyExpanded: false,
      children: [
        LabeledField(
          label: 'Registration Number',
          child: DarkTextField(
            controller: _clinicRegNumber,
            hint: 'MH/LAB/2026/1234',
            icon: Icons.badge_outlined,
          ),
        ),

        LabeledField(
          label: 'GST Number',
          child: DarkTextField(
            controller: _gstNumber,
            hint: '29ABCDE1234F1Z5',
            icon: Icons.receipt_outlined,
          ),
        ),

        LabeledField(
          label: 'PAN',
          child: DarkTextField(
            controller: _panNumber,
            hint: 'ABCDE1234F',
            icon: Icons.credit_card_outlined,
          ),
        ),

        LabeledField(
          label: 'DLT Entity ID (for SMS/WhatsApp)',
          child: DarkTextField(
            controller: _dltEntityId,
            hint: '1101234567890123456',
            icon: Icons.sim_card_outlined,
          ),
        ),
      ],
    );
  }

  // ============================================================
  // FINANCIAL SETTINGS - CLINICS ONLY
  // ============================================================

  Widget _sectionFinancial() {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return FormSection(
      title: 'Fees & Payment',
      icon: Icons.payments_outlined,
      accent: colors.secondary,
      initiallyExpanded: false,
      children: [
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Consultation Fee (₹)',
                child: DarkTextField(
                  controller: _consultationFee,
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Follow-up Fee (₹)',
                child: DarkTextField(
                  controller: _followUpFee,
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
          ],
        ),

        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Teleconsult Fee (₹)',
                child: DarkTextField(
                  controller: _teleconsultFee,
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'UPI ID',
                child: DarkTextField(
                  controller: _upiId,
                  hint: 'clinic@okhdfc',
                ),
              ),
            ),
          ],
        ),

        LabeledField(
          label: 'Payment Methods',
          child: TagInput(
            tags: _paymentMethods,
            hint: 'cash, upi, card',
            accent: colors.secondary,
            onChanged: (v) {
              setState(() {
                _paymentMethods
                  ..clear()
                  ..addAll(v);
              });
            },
          ),
        ),

        SwitchListTile(
          value: _acceptsInsurance,
          onChanged: (v) {
            setState(() => _acceptsInsurance = v);
          },
          activeThumbColor: colors.primary,
          title: Text(
            'Accepts Insurance',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
            ),
          ),
          contentPadding: EdgeInsets.zero,
        ),
      ],
    );
  }

  // ============================================================
  // APPOINTMENT SETTINGS - CLINICS ONLY
  // ============================================================

  Widget _sectionAppointments() {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return FormSection(
      title: 'Appointment Defaults',
      icon: Icons.schedule_rounded,
      accent: colors.secondary,
      initiallyExpanded: false,
      children: [
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Slot Duration (min)',
                child: DarkTextField(
                  controller: _slotDuration,
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Max Advance (days)',
                child: DarkTextField(
                  controller: _maxAdvanceDays,
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
          ],
        ),

        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Confirm Window (hrs)',
                child: DarkTextField(
                  controller: _confirmationWindow,
                  keyboardType: TextInputType.number,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Token Prefix',
                child: DarkTextField(
                  controller: _tokenPrefix,
                  hint: 'A',
                ),
              ),
            ),
          ],
        ),

        SwitchListTile(
          value: _whatsappEnabled,
          onChanged: (v) {
            setState(() => _whatsappEnabled = v);
          },
          activeThumbColor: colors.primary,
          title: Text(
            'Enable WhatsApp reminders',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
            ),
          ),
          contentPadding: EdgeInsets.zero,
        ),
      ],
    );
  }

  // ============================================================
  // OWNER
  // ============================================================

  Widget _sectionOwner() {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return FormSection(
      title: 'Owner / Staff (optional)',
      icon: Icons.person_add_alt_1_outlined,
      accent: colors.primary,
      initiallyExpanded: false,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'The owner must have already signed up. Enter their email '
            'to link them to this '
            '${_type == 'lab' ? 'lab' : 'clinic'}. '
            'You can also create the entity now and link its owner later.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),

        LabeledField(
          label: 'Owner Email',
          child: DarkTextField(
            controller: _ownerEmail,
            hint: 'owner@example.in',
            keyboardType: TextInputType.emailAddress,
            icon: Icons.alternate_email_rounded,
          ),
        ),

        LabeledField(
          label: 'Owner Name (for record)',
          child: DarkTextField(
            controller: _ownerName,
            hint: 'Dr. Ananya Sharma',
            icon: Icons.person_outline,
          ),
        ),

        LabeledField(
          label: 'Owner Phone',
          child: DarkTextField(
            controller: _ownerPhone,
            hint: '+91 98765 43210',
            keyboardType: TextInputType.phone,
            icon: Icons.phone_outlined,
          ),
        ),

        if (_type == 'lab')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SwitchListTile(
              value: _ownerIsDoctor,
              onChanged: (v) {
                setState(() => _ownerIsDoctor = v);
              },
              activeThumbColor: colors.primary,
              title: Text(
                'Owner also practises as a doctor',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
              subtitle: Text(
                'Enable if the owner is also a consulting doctor. '
                'They will be able to open the doctor dashboard '
                'from their owner dashboard.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }

  // ============================================================
  // SUBSCRIPTION PLAN
  // ============================================================

  Widget _sectionPlan() {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('subscriptionPricing')
          .where('entityType', isEqualTo: _type)
          .where('isActive', isEqualTo: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return FormSection(
            title: 'Subscription',
            icon: Icons.workspace_premium_outlined,
            accent: colors.tertiary,
            children: [
              Text(
                'Unable to load subscription plans: '
                '${snapshot.error}',
                style: TextStyle(color: colors.error),
              ),
            ],
          );
        }

        if (!snapshot.hasData) {
          return FormSection(
            title: 'Subscription',
            icon: Icons.workspace_premium_outlined,
            accent: colors.tertiary,
            children: const [
              Center(
                child: CircularProgressIndicator(),
              ),
            ],
          );
        }

        final plans = snapshot.data!.docs;

        final selectedExists = plans.any(
          (plan) => plan.id == _selectedPricingPlanId,
        );

        final selectedPlan = selectedExists
            ? plans.firstWhere(
                (plan) => plan.id == _selectedPricingPlanId,
              )
            : null;

        final currentPlanData = selectedPlan?.data();

        // Use the latest Firestore plan data for display.
        final effectivePlan =
            currentPlanData ?? _selectedPricingPlan;

        final billingCycles =
            _availableBillingCycles(effectivePlan);

        final effectiveCycle = billingCycles.any(
          (cycle) => cycle.key == _billingCycle,
        )
            ? _billingCycle
            : (billingCycles.isNotEmpty
                ? billingCycles.first.key
                : null);

        final pricingOptions =
            effectivePlan?['pricingOptions'] as Map?;

        final selectedOption = effectiveCycle == null
            ? null
            : pricingOptions?[effectiveCycle] as Map?;

        final amount =
            (selectedOption?['amount'] as num?)?.toDouble();

        final months =
            (selectedOption?['months'] as num?)?.toInt();

        final discount =
            (selectedOption?['discountPercent'] as num?)
                    ?.toDouble() ??
                0;

        final features =
            effectivePlan?['features'] as List? ?? [];

        return FormSection(
          title: 'Subscription',
          icon: Icons.workspace_premium_outlined,
          accent: colors.tertiary,
          initiallyExpanded: true,
          children: [
            if (plans.isEmpty)
              const Text(
                'No active subscription plans available. '
                'Please create a plan in Subscription Pricing first.',
                style: TextStyle(color: Colors.red),
              )
            else ...[
              LabeledField(
                label: 'Select Subscription Plan',
                required: true,
                child: DropdownButtonFormField<String>(
                  value: selectedExists
                      ? _selectedPricingPlanId
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                  hint: const Text('Choose a plan'),
                  items: plans.map((plan) {
                    final data = plan.data();

                    final planName =
                        data['planName']?.toString() ?? 'Unnamed';

                    final planCode =
                        data['planCode']?.toString() ?? '';

                    return DropdownMenuItem<String>(
                      value: plan.id,
                      child: Text(
                        '$planName ($planCode)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: _saving
                      ? null
                      : (id) {
                          if (id == null) return;

                          final selected = plans.firstWhere(
                            (plan) => plan.id == id,
                          );

                          final planData = selected.data();

                          final cycles =
                              _availableBillingCycles(planData);

                          setState(() {
                            _selectedPricingPlanId = id;
                            _selectedPricingPlan = planData;
                            _billingCycle = cycles.isNotEmpty
                                ? cycles.first.key
                                : 'monthly';
                          });
                        },
                ),
              ),

              if (_selectedPricingPlanId != null &&
                  !selectedExists)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'The previously selected plan is no longer active. '
                    'Please select another plan.',
                    style: TextStyle(color: colors.error),
                  ),
                ),

              if (_selectedPricingPlanId != null &&
                  selectedExists) ...[
                const SizedBox(height: 12),

                if (billingCycles.isEmpty)
                  Text(
                    'No billing cycles are configured for this plan.',
                    style: TextStyle(color: colors.error),
                  )
                else ...[
                  LabeledField(
                    label: 'Billing Cycle',
                    required: true,
                    child: DropdownButtonFormField<String>(
                      value: effectiveCycle,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                      ),
                      items: billingCycles.map((cycle) {
                        return DropdownMenuItem<String>(
                          value: cycle.key,
                          child: Text(cycle.value),
                        );
                      }).toList(),
                      onChanged: _saving
                          ? null
                          : (value) {
                              if (value == null) return;

                              setState(() {
                                _billingCycle = value;
                              });
                            },
                    ),
                  ),

                  const SizedBox(height: 12),

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            effectivePlan?['planName']
                                    ?.toString() ??
                                'Selected Plan',
                            style: theme.textTheme.titleMedium,
                          ),

                          if ((effectivePlan?['description'] ?? '')
                              .toString()
                              .isNotEmpty)
                            Padding(
                              padding:
                                  const EdgeInsets.only(top: 4),
                              child: Text(
                                effectivePlan!['description']
                                    .toString(),
                              ),
                            ),

                          const Divider(height: 24),

                          Text(
                            amount == null
                                ? 'Price not configured'
                                : '₹${amount.toStringAsFixed(2)}',
                            style: theme.textTheme.headlineSmall
                                ?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),

                          if (months != null)
                            Text(
                              'For $months month(s)',
                              style: theme.textTheme.bodySmall,
                            ),

                          if (discount > 0)
                            Padding(
                              padding:
                                  const EdgeInsets.only(top: 4),
                              child: Text(
                                '${discount.toStringAsFixed(0)}% billing discount applied',
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(
                                  color: colors.tertiary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),

                          if (features.isNotEmpty) ...[
                            const SizedBox(height: 12),

                            ...features.map(
                              (feature) => Padding(
                                padding:
                                    const EdgeInsets.only(bottom: 5),
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      size: 16,
                                      color: Colors.green,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        feature.toString(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ],
        );
      },
    );
  }
}
