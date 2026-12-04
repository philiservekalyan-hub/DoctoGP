
// lib/features/chemist/presentation/prescription_order_screen.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/appointment_model.dart';
import '../../../core/models/chemist_model.dart';
import '../../../core/models/consultation_model.dart';
import '../../../core/models/prescription_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/utils/contact_utils.dart';
import '../../patient/presentation/patient_dashboard.dart'
    show currentPatientProvider;
import 'patient_order_tracking_screen.dart';

/// Fetch pharmacies that can deliver to the supplied pincode.
final nearbyChemistsProvider =
    FutureProvider.autoDispose.family<List<ChemistModel>, String>(
  (ref, pincode) async {
    final normalizedPincode = pincode.trim();
    if (normalizedPincode.isEmpty) return <ChemistModel>[];

    return ref
        .read(chemistServiceProvider)
        .fetchChemistsForPincode(normalizedPincode);
  },
);

/// Watch pharmacies saved by this patient.
final patientChemistsProvider =
    StreamProvider.autoDispose.family<List<ChemistModel>, String>(
  (ref, patientDocId) {
    if (patientDocId.trim().isEmpty) {
      return Stream<List<ChemistModel>>.value(<ChemistModel>[]);
    }

    return ref
        .read(chemistServiceProvider)
        .watchPatientChemists(patientDocId);
  },
);

class _DraftItem {
  final Medication med;
  int quantity;

  _DraftItem(this.med) : quantity = 1;
}

class PrescriptionOrderScreen extends ConsumerStatefulWidget {
  final AppointmentModel? appointment;
  final ConsultationModel? consultation;

  const PrescriptionOrderScreen({
    super.key,
    this.appointment,
    this.consultation,
  });

  @override
  ConsumerState<PrescriptionOrderScreen> createState() =>
      _PrescriptionOrderScreenState();
}

class _PrescriptionOrderScreenState
    extends ConsumerState<PrescriptionOrderScreen> {
  late List<_DraftItem> _items;

  ChemistModel? _selectedChemist;

  late final TextEditingController _addressCtrl;
  late final TextEditingController _pincodeCtrl;

  final _deliveryNotesCtrl = TextEditingController();

  bool _submitting = false;

  @override
  void initState() {
    super.initState();

    if (widget.consultation != null) {
      _items = widget.consultation!.medications
          .map((m) => _DraftItem(m))
          .toList();
    } else {
      final patient = ref.read(currentPatientProvider).valueOrNull ?? {};
      final rawMeds = patient['currentMedications'];
      final meds = <_DraftItem>[];

      if (rawMeds is List) {
        for (final entry in rawMeds) {
          if (entry is Map) {
            final name = (entry['name'] ?? '').toString().trim();
            if (name.isEmpty) continue;

            meds.add(
              _DraftItem(
                Medication(
                  name: name,
                  dose: (entry['dose'] ?? '').toString(),
                  frequency: (entry['frequency'] ?? '').toString(),
                  duration: (entry['duration'] ?? '').toString(),
                ),
              ),
            );
          }
        }
      }

      _items = meds;
    }

    final patient = ref.read(currentPatientProvider).valueOrNull ?? {};

    final addr = [
      (patient['address'] ?? '').toString(),
      (patient['city'] ?? '').toString(),
    ].where((s) => s.trim().isNotEmpty).join(', ');

    _addressCtrl = TextEditingController(text: addr);
    _pincodeCtrl = TextEditingController(
      text: (patient['pincode'] ?? '').toString(),
    );
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _pincodeCtrl.dispose();
    _deliveryNotesCtrl.dispose();
    super.dispose();
  }

  // -----------------------------------------------------------------
  // Contact pharmacy
  // -----------------------------------------------------------------

  void _showContactSheet(ChemistModel chemist) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final colors = theme.colorScheme;

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Contact ${chemist.name}',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              if (chemist.fullAddress.isNotEmpty)
                Text(
                  chemist.fullAddress,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 12),
              if (chemist.phone.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.phone_rounded,
                    color: colors.primary,
                  ),
                  title: Text(
                    chemist.phone,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Tap to call',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);

                    final ok = await callNumber(chemist.phone);

                    if (!ok && mounted) {
                      _toast(
                        'Could not open dialer.',
                        isError: true,
                      );
                    }
                  },
                ),
              if (chemist.phone.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.chat_rounded,
                    color: colors.secondary,
                  ),
                  title: Text(
                    'WhatsApp',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Message ${chemist.name}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(sheetContext);

                    final ok = await whatsappNumber(
                      chemist.phone,
                      message:
                          'Hi, I have a question about my prescription on STAT.',
                    );

                    if (!ok && mounted) {
                      _toast(
                        'Could not open WhatsApp.',
                        isError: true,
                      );
                    }
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  // -----------------------------------------------------------------
  // Add medicine or health product
  // -----------------------------------------------------------------

  Future<void> _addMedicine() async {
    final nameCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');

    try {
      final added = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (sheetContext) {
          final theme = Theme.of(sheetContext);
          final colors = theme.colorScheme;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(sheetContext).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Add an item',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Add any product to this order — a medicine, supplement, '
                    'or health product.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Product name',
                      hintText:
                          'e.g. Paracetamol 500 mg, Vitamin D3, toothbrush',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: notesCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: qtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantity',
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              Navigator.pop(sheetContext, false),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            if (nameCtrl.text.trim().isEmpty) return;

                            final qty =
                                int.tryParse(qtyCtrl.text.trim()) ?? 1;

                            if (qty < 1) return;

                            Navigator.pop(sheetContext, true);
                          },
                          child: const Text('Add to order'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );

      if (!mounted) return;

      if (added == true) {
        final qty = int.tryParse(qtyCtrl.text.trim()) ?? 1;

        final newItem = _DraftItem(
          Medication(
            name: nameCtrl.text.trim(),
            dose: '',
            frequency: '',
            duration: notesCtrl.text.trim(),
          ),
        );

        newItem.quantity = qty < 1 ? 1 : qty;

        setState(() => _items.add(newItem));
      }
    } finally {
      // Defer disposal until the bottom sheet's closing animation finishes.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future.delayed(const Duration(milliseconds: 500), () {
          nameCtrl.dispose();
          notesCtrl.dispose();
          qtyCtrl.dispose();
        });
      });
    }
  }

  // -----------------------------------------------------------------
  // Place order
  // -----------------------------------------------------------------

  Future<void> _submit() async {
    if (_selectedChemist == null) {
      _toast('Select a chemist to place the order.', isError: true);
      return;
    }

    final patient = ref.read(currentPatientProvider).valueOrNull;

    if (patient == null) {
      _toast('Patient profile not found.', isError: true);
      return;
    }

    final included = _items.where((i) => i.quantity > 0).toList();

    if (included.isEmpty) {
      _toast('Add at least one medicine.', isError: true);
      return;
    }

    if (_addressCtrl.text.trim().isEmpty) {
      _toast('Please enter a delivery address.', isError: true);
      return;
    }

    setState(() => _submitting = true);

    try {
      final patientDobRaw = (patient['dob'] ?? '').toString();
      final dob = DateTime.tryParse(patientDobRaw);

      final ageYears = dob == null
          ? null
          : (DateTime.now().difference(dob).inDays / 365.25).floor();

      // Null-safe clinic lookup.
      final clinicId = widget.appointment?.clinicId ??
          (patient['clinicId'] ?? '').toString();

      String? clinicName;

      if (clinicId.isNotEmpty) {
        try {
          final clinicDoc = await FirebaseFirestore.instance
              .collection('clinics')
              .doc(clinicId)
              .get();

          clinicName = (clinicDoc.data()?['name'] ?? '').toString().isEmpty
              ? null
              : clinicDoc.data()!['name'].toString();
        } catch (_) {}
      }

      final orderId = await ref.read(chemistServiceProvider).placeOrder(
            patientDocId: patient['patientDocId'] as String,
            patientId: (patient['patientId'] ?? '').toString(),
            patientName: (patient['fullName'] ?? 'Patient').toString(),
            patientPhone: (patient['phone'] ?? '').toString(),
            patientAgeYears: ageYears,
            patientGender: (patient['gender'] ?? '').toString().isEmpty
                ? null
                : patient['gender'].toString(),
            deliveryAddress: _addressCtrl.text.trim(),
            deliveryNotes: _deliveryNotesCtrl.text.trim().isEmpty
                ? null
                : _deliveryNotesCtrl.text.trim(),
            consultationDocId: widget.consultation?.docId ?? 'refill',
            appointmentDocId: widget.appointment?.docId ?? '',
            doctorDocId: widget.appointment?.doctorDocId ?? '',
            doctorName: widget.appointment?.doctorName ?? '',
            doctorRegistrationNumber: null,
            doctorQualification: null,
            clinicId: clinicId,
            clinicName: clinicName,
            diagnosis: widget.consultation?.diagnosisText
                        ?.trim()
                        .isNotEmpty ==
                    true
                ? widget.consultation!.diagnosisText!.trim()
                : (widget.consultation?.diagnosis?.trim().isNotEmpty == true
                    ? widget.consultation!.diagnosis!.trim()
                    : null),
            rxFreeText:
                widget.consultation?.rx?.trim().isEmpty ?? true
                    ? null
                    : widget.consultation!.rx!.trim(),
            prescriptionDate: widget.consultation?.endedAt ??
                widget.appointment?.slot ??
                DateTime.now(),
            chemist: _selectedChemist!,
            items: included
                .map(
                  (i) => PrescriptionOrderItem(
                    name: i.med.name,
                    dose: i.med.dose,
                    frequency: i.med.frequency,
                    duration: i.med.duration,
                    quantity: i.quantity,
                  ),
                )
                .toList(),
          );

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => PatientOrderTrackingScreen(orderId: orderId),
        ),
      );
    } catch (e) {
      if (mounted) {
        _toast('Could not place order: $e', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  void _toast(
    String message, {
    bool isError = false,
    bool isWarning = false,
  }) {
    if (!mounted) return;

    final colors = Theme.of(context).colorScheme;

    final backgroundColor = isError
        ? colors.error
        : isWarning
            ? colors.tertiary
            : colors.primary;

    final foregroundColor = isError
        ? colors.onError
        : isWarning
            ? colors.onTertiary
            : colors.onPrimary;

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

  // -----------------------------------------------------------------
  // Main screen
  // -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final patient = ref.watch(currentPatientProvider).valueOrNull;
    final patientDocId = (patient?['patientDocId'] ?? '').toString();
    final patientPincode = (patient?['pincode'] ?? '').toString().trim();

    final typedPincode = _pincodeCtrl.text.trim();

    final effectivePincode =
        typedPincode.isNotEmpty ? typedPincode : patientPincode;

    final myPharmaciesAsync =
        ref.watch(patientChemistsProvider(patientDocId));

    final nearbyAsync =
        ref.watch(nearbyChemistsProvider(effectivePincode));

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Order prescription',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
          children: [
            _section(
              context: context,
              title: widget.consultation != null
                  ? 'Prescription & Items'
                  : 'Items',
              icon: Icons.shopping_bag_rounded,
              color: colors.secondary,
              child: Column(
                children: [
                  ..._items.map((item) => _itemRow(context, item)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _addMedicine,
                      icon: const Icon(
                        Icons.add_shopping_cart_rounded,
                        size: 16,
                      ),
                      label: const Text('Add another item'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colors.secondary,
                        side: BorderSide(color: colors.secondary),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _section(
              context: context,
              title: 'Delivery',
              icon: Icons.location_on_rounded,
              color: colors.tertiary,
              child: Column(
                children: [
                  TextField(
                    controller: _addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Address',
                      hintText: 'House, street, landmark',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _pincodeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: 'Delivery pincode',
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _deliveryNotesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Delivery notes (optional)',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _section(
              context: context,
              title: 'Your pharmacies',
              icon: Icons.bookmark_rounded,
              color: colors.primary,
              child: myPharmaciesAsync.when(
                loading: () => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(color: colors.primary),
                  ),
                ),
                error: (e, _) => Text(
                  'Unable to load: $e',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                  ),
                ),
                data: (list) {
                  if (list.isEmpty) {
                    return Text(
                      'You haven\'t saved any pharmacies yet. '
                      'Pick one from "Available near you" below.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    );
                  }

                  return Column(
                    children: list
                        .map((c) => _chemistTile(context, c, effectivePincode))
                        .toList(),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            _section(
              context: context,
              title: 'Available near you',
              icon: Icons.near_me_rounded,
              color: colors.tertiary,
              child: nearbyAsync.when(
                loading: () => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(color: colors.primary),
                  ),
                ),
                error: (e, _) => Text(
                  'Unable to load: $e',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                  ),
                ),
                data: (list) {
                  if (list.isEmpty) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          effectivePincode.isEmpty
                              ? 'Enter your delivery pincode to see '
                                  'pharmacies that can deliver to you.'
                              : 'No pharmacies deliver to $effectivePincode yet.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _openSearchSheet,
                            icon: const Icon(
                              Icons.search_rounded,
                              size: 16,
                            ),
                            label: const Text('Search by another pincode'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.tertiary,
                              side: BorderSide(color: colors.tertiary),
                            ),
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    children: [
                      ...list.map(
                        (c) => _chemistTile(context, c, effectivePincode),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: double.infinity,
                        child: TextButton.icon(
                          onPressed: _openSearchSheet,
                          icon: const Icon(
                            Icons.search_rounded,
                            size: 16,
                          ),
                          label: const Text('Search by another pincode'),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: ElevatedButton.icon(
            onPressed: _submitting ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              minimumSize: const Size.fromHeight(50),
            ),
            icon: _submitting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      color: colors.onPrimary,
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.check_rounded),
            label: Text(
              _submitting ? 'Placing order…' : 'Place order',
            ),
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Section card
  // -----------------------------------------------------------------

  Widget _section({
    required BuildContext context,
    required String title,
    required IconData icon,
    required Color color,
    required Widget child,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 9),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Medicine item row
  // -----------------------------------------------------------------

  Widget _itemRow(BuildContext context, _DraftItem item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final excluded = item.quantity == 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.med.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: excluded
                        ? colors.onSurfaceVariant
                        : colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    item.med.dose,
                    item.med.frequency,
                    item.med.duration,
                  ].where((s) => s.trim().isNotEmpty).join(' • '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          IconButton(
            onPressed: excluded
                ? null
                : () => setState(() => item.quantity = item.quantity - 1),
            icon: const Icon(Icons.remove_circle_outline_rounded),
            color: colors.onSurfaceVariant,
          ),
          SizedBox(
            width: 28,
            child: Text(
              '${item.quantity}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            onPressed: () =>
                setState(() => item.quantity = item.quantity + 1),
            icon: const Icon(Icons.add_circle_outline_rounded),
            color: colors.primary,
          ),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Chemist selection tile
  // -----------------------------------------------------------------

  Widget _chemistTile(
    BuildContext context,
    ChemistModel chemist,
    String patientPincode,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final selected = chemist.docId == _selectedChemist?.docId;
    final match = chemist.matchDelivery(patientPincode);

    final (statusText, statusColor, statusIcon) = switch (match) {
      DeliveryMatch.delivers => (
          'Delivers to your pincode',
          colors.primary,
          Icons.check_circle_rounded,
        ),
      DeliveryMatch.outside => (
          'Outside delivery area — pickup only',
          colors.tertiary,
          Icons.info_rounded,
        ),
      DeliveryMatch.pickupOnly => (
          'Pickup only — ${chemist.pincode}',
          colors.secondary,
          Icons.store_rounded,
        ),
      DeliveryMatch.unknown => (
          'Enter pincode to check',
          colors.onSurfaceVariant,
          Icons.help_outline_rounded,
        ),
    };

    final feeLabel = chemist.deliveryAvailable
        ? (chemist.deliveryFee > 0
            ? 'Delivery ₹${chemist.deliveryFee.toStringAsFixed(0)}'
            : 'Free delivery')
        : 'No delivery';

    final radiusLabel =
        chemist.deliveryAvailable && chemist.deliveryRadiusKm > 0
            ? ' · ${chemist.deliveryRadiusKm.toStringAsFixed(0)} km'
            : '';

    final discountLabel =
        chemist.discountPercent != null && chemist.discountPercent! > 0
            ? ' · ${chemist.discountPercent!.toStringAsFixed(0)}% off'
            : '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _selectedChemist = chemist),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected
                ? colors.primaryContainer.withOpacity(.35)
                : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected
                        ? colors.primary
                        : colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chemist.name,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (chemist.fullAddress.isNotEmpty)
                          Text(
                            chemist.fullAddress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (chemist.phone.trim().isNotEmpty)
                    IconButton(
                      tooltip: 'Contact chemist',
                      icon: Icon(
                        Icons.phone_rounded,
                        color: colors.tertiary,
                        size: 20,
                      ),
                      onPressed: () => _showContactSheet(chemist),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(statusIcon, size: 14, color: statusColor),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      statusText,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '$feeLabel$radiusLabel$discountLabel',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Search by pincode
  // -----------------------------------------------------------------

  Future<void> _openSearchSheet() async {
    final result = await showModalBottomSheet<ChemistModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ChemistSearchSheet(
        initialPincode: _pincodeCtrl.text.trim(),
      ),
    );

    if (!mounted || result == null) return;

    setState(() => _selectedChemist = result);

    final patient = ref.read(currentPatientProvider).valueOrNull;
    final patientDocId = patient?['patientDocId'] as String?;

    if (patientDocId != null) {
      try {
        await ref.read(chemistServiceProvider).addChemistToPatient(
              patientDocId: patientDocId,
              chemistDocId: result.docId,
            );
      } catch (_) {}
    }
  }
}

// =====================================================================
// Chemist search bottom sheet
// =====================================================================

class _ChemistSearchSheet extends ConsumerStatefulWidget {
  final String initialPincode;

  const _ChemistSearchSheet({
    this.initialPincode = '',
  });

  @override
  ConsumerState<_ChemistSearchSheet> createState() =>
      _ChemistSearchSheetState();
}

class _ChemistSearchSheetState extends ConsumerState<_ChemistSearchSheet> {
  late final TextEditingController _ctrl;

  List<ChemistModel> _results = [];

  bool _loading = false;
  bool _searched = false;

  @override
  void initState() {
    super.initState();

    _ctrl = TextEditingController(text: widget.initialPincode);

    if (widget.initialPincode.isNotEmpty) {
      _search();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final pincode = _ctrl.text.trim();

    if (pincode.length != 6) return;

    setState(() {
      _loading = true;
      _searched = true;
    });

    try {
      final results = await ref
          .read(chemistServiceProvider)
          .searchChemists(pincode: pincode);

      if (mounted) {
        setState(() => _results = results);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _results = []);
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Search by pincode',
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _ctrl,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              labelText: 'Pincode',
              counterText: '',
            ),
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _loading ? null : _search,
              icon: const Icon(Icons.search_rounded),
              label: Text(_loading ? 'Searching…' : 'Search'),
            ),
          ),
          const SizedBox(height: 12),
          if (_loading)
            Center(
              child: CircularProgressIndicator(color: colors.primary),
            )
          else if (_searched && _results.isEmpty)
            Text(
              'No pharmacies deliver to that pincode.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else
            ..._results.map(
              (chemist) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.local_pharmacy_rounded,
                  color: colors.primary,
                ),
                title: Text(
                  chemist.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                subtitle: Text(
                  '${chemist.fullAddress} · '
                  '${chemist.deliveryAvailable ? 'Delivery' : 'Pickup only'}'
                  '${chemist.deliveryFee > 0 ? ' · ₹${chemist.deliveryFee.toStringAsFixed(0)}' : ''}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                onTap: () => Navigator.pop(context, chemist),
              ),
            ),
        ],
      ),
    );
  }
}
