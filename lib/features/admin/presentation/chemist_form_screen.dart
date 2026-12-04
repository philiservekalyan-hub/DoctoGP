
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/chemist_model.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../shared/widgets/clinic_app_bar.dart';
import 'chemists_admin_screen.dart' show allChemistsProvider;

// Clinics excluding labs, for linked-clinic metadata.
final _clinicsForPickerProvider = StreamProvider.autoDispose<
    List<QueryDocumentSnapshot<Map<String, dynamic>>>>((ref) {
  return FirebaseFirestore.instance
      .collection('clinics')
      .where('type', isNotEqualTo: 'lab')
      .snapshots()
      .map((s) => s.docs);
});

// Active chemist subscription plans from the admin pricing master.
final _activeChemistPricingProvider = StreamProvider.autoDispose<
    List<QueryDocumentSnapshot<Map<String, dynamic>>>>((ref) {
  return FirebaseFirestore.instance
      .collection('subscriptionPricing')
      .where('entityType', isEqualTo: 'chemist')
      .where('isActive', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs);
});

const Map<String, String> _billingCycles = {
  'monthly': 'Monthly',
  'quarterly': 'Quarterly (3 months)',
  'halfYearly': 'Half-yearly (6 months)',
  'yearly': 'Yearly (12 months)',
};

const Map<String, int> _defaultMonths = {
  'monthly': 1,
  'quarterly': 3,
  'halfYearly': 6,
  'yearly': 12,
};

const Map<String, int> _defaultDays = {
  'monthly': 30,
  'quarterly': 90,
  'halfYearly': 180,
  'yearly': 365,
};

class ChemistFormScreen extends ConsumerStatefulWidget {
  final ChemistModel? existing;

  const ChemistFormScreen({
    super.key,
    this.existing,
  });

  @override
  ConsumerState<ChemistFormScreen> createState() =>
      _ChemistFormScreenState();
}

class _ChemistFormScreenState
    extends ConsumerState<ChemistFormScreen> {
  late final TextEditingController _name;
  late final TextEditingController _owner;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _city;
  late final TextEditingController _pincode;
  late final TextEditingController _license;
  late final TextEditingController _pincodesServiced;
  late final TextEditingController _deliveryRadius;
  late final TextEditingController _deliveryFee;
  late final TextEditingController _minOrder;
  late final TextEditingController _discount;
  late final TextEditingController _upiId;

  late Set<String> _linkedClinicIds;

  bool _deliveryAvailable = false;
  bool _isActive = true;
  bool _saving = false;
  bool _inviting = false;
  bool _loadingSubscription = false;

  String? _savedDocId;
  String? _selectedPricingPlanId;
  String _billingCycle = 'monthly';

  Map<String, dynamic>? _existingSubscription;
  String? _subscriptionLoadError;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();

    final c = widget.existing;

    _name = TextEditingController(text: c?.name ?? '');
    _owner = TextEditingController(text: c?.ownerName ?? '');
    _phone = TextEditingController(text: c?.phone ?? '');
    _email = TextEditingController(text: c?.email ?? '');
    _address = TextEditingController(text: c?.address ?? '');
    _city = TextEditingController(text: c?.city ?? '');
    _pincode = TextEditingController(text: c?.pincode ?? '');
    _license = TextEditingController(text: c?.licenseNumber ?? '');

    _pincodesServiced = TextEditingController(
      text: (c?.serviceablePincodes ?? []).join(', '),
    );

    _deliveryRadius = TextEditingController(
      text: (c?.deliveryRadiusKm ?? 0) == 0
          ? ''
          : c!.deliveryRadiusKm.toStringAsFixed(0),
    );

    _deliveryFee = TextEditingController(
      text: (c?.deliveryFee ?? 0) == 0
          ? ''
          : c!.deliveryFee.toStringAsFixed(0),
    );

    _minOrder = TextEditingController(
      text: c?.minOrderAmount?.toStringAsFixed(0) ?? '',
    );

    _discount = TextEditingController(
      text: c?.discountPercent?.toStringAsFixed(0) ?? '',
    );

    _upiId = TextEditingController(text: c?.upiId ?? '');

    _linkedClinicIds = {...?c?.linkedClinicIds};
    _deliveryAvailable = c?.deliveryAvailable ?? false;
    _isActive = c?.isActive ?? true;
    _savedDocId = c?.docId;

    if (_isEdit) {
      _loadExistingSubscription();
    }
  }

  Future<void> _loadExistingSubscription() async {
    final chemistId = widget.existing!.docId;

    setState(() => _loadingSubscription = true);

    try {
      final snap = await FirebaseFirestore.instance
          .collection('subscriptions')
          .doc('chemist__$chemistId')
          .get();

      if (!mounted) return;

      setState(() {
        _existingSubscription =
            snap.exists ? snap.data() : null;
        _loadingSubscription = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _subscriptionLoadError = e.toString();
        _loadingSubscription = false;
      });
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _owner,
      _phone,
      _email,
      _address,
      _city,
      _pincode,
      _license,
      _pincodesServiced,
      _deliveryRadius,
      _deliveryFee,
      _minOrder,
      _discount,
      _upiId,
    ]) {
      controller.dispose();
    }

    super.dispose();
  }

  void _toast(
    String message, {
    bool isError = false,
  }) {
    if (!mounted) return;

    final colors = Theme.of(context).colorScheme;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor:
            isError ? colors.error : colors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Map<String, dynamic>? _getSelectedPlan(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> plans,
  ) {
    for (final doc in plans) {
      if (doc.id == _selectedPricingPlanId) {
        return {
          'docId': doc.id,
          ...doc.data(),
        };
      }
    }

    return null;
  }

  Map<String, dynamic>? _getCycleOption(
    Map<String, dynamic>? plan,
    String cycle,
  ) {
    if (plan == null) return null;

    final options = plan['pricingOptions'];

    if (options is Map && options[cycle] is Map) {
      return Map<String, dynamic>.from(
        options[cycle] as Map,
      );
    }

    // Backward compatibility for a monthly-only plan.
    if (cycle == 'monthly' && plan['amount'] is num) {
      return {
        'amount': plan['amount'],
        'months': 1,
        'discountPercent': 0,
      };
    }

    return null;
  }

  int _getDurationDays(
    Map<String, dynamic> plan,
    String cycle,
  ) {
    final durations = plan['durationDays'];

    if (durations is Map && durations[cycle] is num) {
      return (durations[cycle] as num).toInt();
    }

    return _defaultDays[cycle] ?? 30;
  }

  int _getBillingMonths(
    Map<String, dynamic> option,
    String cycle,
  ) {
    if (option['months'] is num) {
      return (option['months'] as num).toInt();
    }

    return _defaultMonths[cycle] ?? 1;
  }

  String _formatMoney(dynamic value) {
    if (value is! num) return '—';

    return '₹${value.toStringAsFixed(
      value % 1 == 0 ? 0 : 2,
    )}';
  }

  Future<String?> _saveChemist({
    List<QueryDocumentSnapshot<Map<String, dynamic>>>? plans,
  }) async {
    if (_name.text.trim().isEmpty) {
      _toast('Enter chemist name', isError: true);
      return null;
    }

    if (_pincode.text.trim().length != 6) {
      _toast(
        'Enter a 6-digit pincode for the pharmacy',
        isError: true,
      );
      return null;
    }

    if (_deliveryAvailable &&
        _pincodesServiced.text.trim().isEmpty) {
      _toast(
        'Add at least one serviceable pincode, or turn off delivery.',
        isError: true,
      );
      return null;
    }

    Map<String, dynamic>? plan;
    Map<String, dynamic>? option;

    // A new chemist must be assigned an active master plan.
    if (!_isEdit) {
      if (plans == null || plans.isEmpty) {
        _toast(
          'No active chemist plans found. Create one in Subscription Pricing.',
          isError: true,
        );
        return null;
      }

      plan = _getSelectedPlan(plans);

      if (plan == null) {
        _toast('Select a subscription plan.', isError: true);
        return null;
      }

      option = _getCycleOption(plan, _billingCycle);

      if (option == null ||
          option['amount'] is! num ||
          (option['amount'] as num) <= 0) {
        _toast(
          'The selected plan has no valid price for this billing cycle.',
          isError: true,
        );
        return null;
      }
    }

    setState(() => _saving = true);

    try {
      final db = FirebaseFirestore.instance;
      final chemists = db.collection('chemists');

      final chemistRef = _savedDocId == null
          ? chemists.doc()
          : chemists.doc(_savedDocId);

      final pincodes = _pincodesServiced.text
          .split(RegExp(r'[,\s]+'))
          .map((e) => e.trim())
          .where((e) => e.length == 6)
          .toSet()
          .toList();

      double parseDouble(TextEditingController controller) {
        return double.tryParse(controller.text.trim()) ?? 0;
      }

      double? parseOptionalDouble(
        TextEditingController controller,
      ) {
        final value = controller.text.trim();

        if (value.isEmpty) return null;

        return double.tryParse(value);
      }

      final data = <String, dynamic>{
        'name': _name.text.trim(),
        'ownerName': _owner.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'address': _address.text.trim(),
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        'licenseNumber': _license.text.trim(),
        'linkedClinicIds': _linkedClinicIds.toList(),
        'serviceablePincodes':
            _deliveryAvailable ? pincodes : <String>[],
        'deliveryAvailable': _deliveryAvailable,
        'deliveryRadiusKm':
            _deliveryAvailable ? parseDouble(_deliveryRadius) : 0,
        'deliveryFee':
            _deliveryAvailable ? parseDouble(_deliveryFee) : 0,
        'minOrderAmount':
            _deliveryAvailable
                ? parseOptionalDouble(_minOrder)
                : null,
        'discountPercent': parseOptionalDouble(_discount),
        'upiId': _upiId.text.trim(),
        'isActive': _isActive,
        'isVetted': true,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      final batch = db.batch();

      if (_isEdit) {
        // Business-detail edits must not reset subscription data.
        batch.update(chemistRef, data);
      } else {
        final selectedPlan = plan!;
        final selectedOption = option!;

        final amount = selectedOption['amount'] as num;
        final planCode =
            (selectedPlan['planCode'] ?? '').toString();
        final planName =
            (selectedPlan['planName'] ?? 'Subscription').toString();
        final pricingPlanId =
            selectedPlan['docId'].toString();

        final billingMonths = _getBillingMonths(
          selectedOption,
          _billingCycle,
        );

        final durationDays = _getDurationDays(
          selectedPlan,
          _billingCycle,
        );

        final discountPercent =
            (selectedOption['discountPercent'] as num?)
                    ?.toDouble() ??
                0;

        final features = selectedPlan['features'] is List
            ? List<dynamic>.from(
                selectedPlan['features'] as List,
              )
            : <dynamic>[];

        data.addAll({
          'subscriptionPlan': planCode,
          'subscriptionPlanCode': planCode,
          'subscriptionPlanId': pricingPlanId,
          'subscriptionPlanName': planName,
          'subscriptionBillingCycle': _billingCycle,
          'subscriptionStatus': 'pending_payment',
          'createdAt': FieldValue.serverTimestamp(),
        });

        batch.set(chemistRef, data);

        // One canonical subscription document per chemist.
        final subscriptionRef = db
            .collection('subscriptions')
            .doc('chemist__${chemistRef.id}');

        batch.set(subscriptionRef, {
          'entityType': 'chemist',
          'entityId': chemistRef.id,
          'entityName': _name.text.trim(),
          'entityCode': '',
          'pricingPlanId': pricingPlanId,
          'planCode': planCode,
          'planName': planName,
          'planType': 'chemist_$_billingCycle',
          'description':
              (selectedPlan['description'] ?? '').toString(),
          'features': features,
          'billingCycle': _billingCycle,
          'billingMonths': billingMonths,
          'durationDays': durationDays,
          'discountPercent': discountPercent,
          'planAmount': amount,
          'amountInr': amount,
          'currency':
              (selectedPlan['currency'] ?? 'INR').toString(),
          'status': 'pending_payment',
          'autoRenew': false,
          'cancelAtPeriodEnd': false,
          'gracePeriodDays': 7,
          'currentPeriodStart': null,
          'currentPeriodEnd': null,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();

      if (!_isEdit && mounted) {
        setState(() => _savedDocId = chemistRef.id);
      }

      ref.invalidate(allChemistsProvider);

      return chemistRef.id;
    } catch (e) {
      _toast('Save failed: $e', isError: true);
      return null;
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  /// Sends the invitation through the existing createChemistUser function.
  ///
  /// If this is a new chemist, save the business and subscription first.
  Future<void> _sendInvite() async {
    if (_email.text.trim().isEmpty ||
        !_email.text.contains('@')) {
      _toast(
        'Add a valid chemist email before inviting.',
        isError: true,
      );
      return;
    }

    if (_savedDocId == null) {
      try {
        final plans = await ref.read(
          _activeChemistPricingProvider.future,
        );

        final id = await _saveChemist(plans: plans);

        if (id == null || !mounted) return;
      } catch (e) {
        _toast(
          'Unable to load subscription plans: $e',
          isError: true,
        );
        return;
      }
    }

    if (!mounted || _savedDocId == null) return;

    setState(() => _inviting = true);

    final email = _email.text.trim().toLowerCase();

    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'asia-south1')
              .httpsCallable('createChemistUser');

      final response =
          await callable.call<Map<String, dynamic>>({
        'email': email,
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'chemistDocId': _savedDocId,
      });

      final resetLink = response.data['resetLink'] as String?;

      ref.invalidate(allChemistsProvider);

      if (!mounted) return;

      if (resetLink != null && resetLink.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) {
            final theme = Theme.of(dialogContext);

            return AlertDialog(
              title: const Text('Invite ready'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Send this link to $email via WhatsApp or SMS. '
                    'The chemist will set their own password.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    resetLink,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: resetLink),
                    );

                    Navigator.pop(dialogContext);
                    _toast('Link copied to clipboard');
                  },
                  child: const Text('Copy link'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext),
                  child: const Text('Done'),
                ),
              ],
            );
          },
        );
      } else {
        _toast('Invite sent to $email.');
      }

      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      _toast('Invite failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _inviting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final clinicsAsync = ref.watch(_clinicsForPickerProvider);
    final pricingAsync = ref.watch(_activeChemistPricingProvider);

    final canInvite =
        _email.text.trim().isNotEmpty &&
        _email.text.contains('@');

    final alreadyInvited =
        widget.existing?.inviteStatus == 'sent' ||
        widget.existing?.inviteStatus == 'activated';

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: ClinicAppBar(
        title: _isEdit ? 'Edit chemist' : 'Add chemist',
        showBackButton: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 140),
          children: [
            _section('Business details', [
              _field(_name, 'Pharmacy name'),
              _field(_owner, 'Owner name'),
              _field(
                _phone,
                'Phone',
                keyboard: TextInputType.phone,
              ),
              _field(
                _email,
                'Email',
                keyboard: TextInputType.emailAddress,
                onChanged: (_) => setState(() {}),
              ),
              _field(_license, 'Drug licence number'),
            ]),

            const SizedBox(height: 14),

            _section('Address', [
              _field(
                _address,
                'Street address',
                maxLines: 2,
              ),
              Row(
                children: [
                  Expanded(child: _field(_city, 'City')),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(
                      _pincode,
                      'Pincode',
                      keyboard: TextInputType.number,
                    ),
                  ),
                ],
              ),
            ]),

            const SizedBox(height: 14),

            _sectionWith(
              title: 'Delivery',
              tail: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _deliveryAvailable,
                activeTrackColor: colors.primary,
                title: const Text('Delivery available'),
                subtitle: Text(
                  _deliveryAvailable
                      ? 'Patient can place a home-delivery order.'
                      : 'Patients will see this as pickup-only.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                onChanged: (value) {
                  setState(() => _deliveryAvailable = value);
                },
              ),
              children: _deliveryAvailable
                  ? [
                      _field(
                        _deliveryRadius,
                        'Delivery service distance (km)',
                        keyboard:
                            const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      _field(
                        _pincodesServiced,
                        'Pincodes serviced (comma-separated)',
                        hint: 'e.g. 560001, 560002, 560034',
                      ),
                      _field(
                        _deliveryFee,
                        'Delivery fee (₹)',
                        keyboard:
                            const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                      _field(
                        _minOrder,
                        'Minimum order amount (₹, optional)',
                        keyboard:
                            const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                      ),
                    ]
                  : [
                      Text(
                        'Enable delivery to configure distance, '
                        'pincodes, and fee.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
            ),

            const SizedBox(height: 14),

            _section('Commercial', [
              _field(
                _discount,
                'Discount % (optional)',
                keyboard:
                    const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              _field(
                _upiId,
                'UPI ID',
                hint: 'e.g. pharmacy@okicici',
              ),
            ]),

            const SizedBox(height: 14),

            if (!_isEdit)
              pricingAsync.when(
                loading: () => const GlassCard(
                  child: Row(
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      ),
                      SizedBox(width: 12),
                      Text('Loading active chemist plans…'),
                    ],
                  ),
                ),
                error: (e, _) => GlassCard(
                  child: Text(
                    'Unable to load subscription plans: $e',
                  ),
                ),
                data: _buildNewSubscriptionSection,
              )
            else
              _buildExistingSubscriptionSection(),

            const SizedBox(height: 14),

            _section('Linked clinics (metadata)', [
              Text(
                'Partner clinics — shown as a badge to patients. '
                'Not used to gate delivery.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              clinicsAsync.when(
                loading: () => const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ),
                ),
                error: (e, _) => Text(
                  'Unable to load clinics: $e',
                ),
                data: (clinics) {
                  if (clinics.isEmpty) {
                    return const Text('No clinics available.');
                  }

                  return Column(
                    children: clinics.map((doc) {
                      final name =
                          (doc.data()['name'] ?? doc.id).toString();

                      final selected =
                          _linkedClinicIds.contains(doc.id);

                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: selected,
                        title: Text(name),
                        onChanged: (value) {
                          setState(() {
                            if (value == true) {
                              _linkedClinicIds.add(doc.id);
                            } else {
                              _linkedClinicIds.remove(doc.id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  );
                },
              ),
            ]),

            const SizedBox(height: 14),

            GlassCard(
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _isActive,
                activeTrackColor: colors.primary,
                title: const Text('Active'),
                subtitle: const Text(
                  'Inactive chemists will not appear to patients. '
                  'This is separate from subscription status.',
                ),
                onChanged: (value) {
                  setState(() => _isActive = value);
                },
              ),
            ),

            const SizedBox(height: 14),

            GlassCard(
              borderColor: colors.tertiary.withOpacity(0.4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 18,
                        color: colors.tertiary,
                      ),
                      const SizedBox(width: 9),
                      Text(
                        'Login invitation',
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    alreadyInvited
                        ? 'Login already sent to '
                            '${widget.existing?.email ?? _email.text.trim()}. '
                            'The chemist sets their own password via the '
                            'emailed link.'
                        : 'Send the chemist an email to set their own '
                            'password. On first login they land on the '
                            'chemist dashboard.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: (_inviting || !canInvite)
                          ? null
                          : _sendInvite,
                      icon: _inviting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(
                              Icons.mail_outline_rounded,
                              size: 16,
                            ),
                      label: Text(
                        _inviting
                            ? 'Sending invite…'
                            : alreadyInvited
                                ? 'Re-send invite'
                                : 'Send invite',
                      ),
                    ),
                  ),
                  if (!_isEdit && _savedDocId == null)
                    Text(
                      'You can save the chemist and subscription '
                      'before sending the invitation.',
                      style: theme.textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving
                ? null
                : () async {
                    if (_isEdit) {
                      final id = await _saveChemist();

                      if (id != null && mounted) {
                        Navigator.pop(context);
                      }
                    } else {
                      await pricingAsync.when(
                        data: (plans) async {
                          final id = await _saveChemist(
                            plans: plans,
                          );

                          if (id != null && mounted) {
                            Navigator.pop(context);
                          }
                        },
                        loading: () async {
                          _toast(
                            'Subscription plans are still loading.',
                            isError: true,
                          );
                        },
                        error: (e, _) async {
                          _toast(
                            'Unable to load subscription plans: $e',
                            isError: true,
                          );
                        },
                      );
                    }
                  },
            icon: _saving
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      color: colors.onPrimary,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(_saving ? 'Saving…' : 'Save'),
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              minimumSize: const Size.fromHeight(50),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNewSubscriptionSection(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> plans,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final plan = _getSelectedPlan(plans);
    final option = _getCycleOption(plan, _billingCycle);
    final amount = option?['amount'];

    final discount =
        (option?['discountPercent'] as num?)?.toDouble() ?? 0;

    return GlassCard(
      borderColor: colors.primary.withOpacity(0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.workspace_premium_rounded,
                color: colors.primary,
              ),
              const SizedBox(width: 9),
              Text(
                'Subscription plan',
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Choose an active chemist plan. The subscription will '
            'remain pending until Razorpay payment is verified.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          if (plans.isEmpty)
            Text(
              'No active chemist plans found. Add one under '
              'Admin → Subscription Pricing before creating a chemist.',
              style: TextStyle(color: colors.error),
            )
          else ...[
            DropdownButtonFormField<String>(
              value: plans.any(
                (p) => p.id == _selectedPricingPlanId,
              )
                  ? _selectedPricingPlanId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Pricing plan',
                border: OutlineInputBorder(),
              ),
              hint: const Text('Select a plan'),
              items: plans.map((doc) {
                final data = doc.data();

                final name =
                    (data['planName'] ?? data['planCode'] ?? 'Plan')
                        .toString();

                final code =
                    (data['planCode'] ?? '').toString();

                return DropdownMenuItem<String>(
                  value: doc.id,
                  child: Text(
                    code.isEmpty ? name : '$name ($code)',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedPricingPlanId = value;
                  _billingCycle = 'monthly';
                });
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _billingCycle,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Billing cycle',
                border: OutlineInputBorder(),
              ),
              items: _billingCycles.entries.map((entry) {
                final cycleOption =
                    _getCycleOption(plan, entry.key);

                final price = cycleOption?['amount'];
                final available =
                    price is num && price > 0;

                return DropdownMenuItem<String>(
                  value: entry.key,
                  enabled: available,
                  child: Text(
                    available
                        ? entry.value
                        : '${entry.value} (not configured)',
                  ),
                );
              }).toList(),
              onChanged: plan == null
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _billingCycle = value);
                      }
                    },
            ),
            if (plan != null &&
                option != null &&
                amount is num) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withOpacity(0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${plan['planName'] ?? 'Plan'} · '
                      '${_billingCycles[_billingCycle]}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          _formatMoney(amount),
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (discount > 0) ...[
                          const SizedBox(width: 8),
                          Text(
                            '${discount.toStringAsFixed(0)}% discount',
                            style: TextStyle(color: colors.primary),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      'Duration: '
                      '${_getDurationDays(plan, _billingCycle)} days · '
                      '${_getBillingMonths(option, _billingCycle)} month(s)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildExistingSubscriptionSection() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sub = _existingSubscription;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.workspace_premium_rounded,
                color: colors.primary,
              ),
              const SizedBox(width: 9),
              Text(
                'Subscription',
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loadingSubscription)
            const LinearProgressIndicator()
          else if (_subscriptionLoadError != null)
            Text(
              'Unable to load subscription: $_subscriptionLoadError',
              style: TextStyle(color: colors.error),
            )
          else if (sub == null)
            Text(
              'No canonical subscription record found. Business '
              'details can still be edited here. Subscription setup '
              'should be handled separately.',
              style: theme.textTheme.bodySmall,
            )
          else ...[
            _detailRow(
              'Plan',
              (sub['planName'] ?? sub['planCode'] ?? '—').toString(),
            ),
            _detailRow(
              'Status',
              (sub['status'] ?? '—')
                  .toString()
                  .replaceAll('_', ' '),
            ),
            _detailRow(
              'Billing cycle',
              _billingCycles[sub['billingCycle']] ??
                  (sub['billingCycle'] ?? '—').toString(),
            ),
            _detailRow(
              'Amount',
              _formatMoney(
                sub['amountInr'] ?? sub['planAmount'],
              ),
            ),
            _detailRow(
              'Record ID',
              'chemist__${widget.existing!.docId}',
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Editing business details here will not alter the plan, '
            'payment status or subscription dates.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 105,
            child: Text(
              label,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(
    String title,
    List<Widget> children,
  ) {
    return _sectionWith(
      title: title,
      children: children,
    );
  }

  Widget _sectionWith({
    required String title,
    required List<Widget> children,
    Widget? tail,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          if (tail != null) tail,
          ...children,
        ],
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
    int maxLines = 1,
    String? hint,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboard,
        maxLines: maxLines,
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
        ),
      ),
    );
  }
}
