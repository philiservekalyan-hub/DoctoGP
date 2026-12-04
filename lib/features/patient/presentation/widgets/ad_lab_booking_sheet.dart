
// lib/features/patient/presentation/widgets/ad_lab_booking_sheet.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/utils/booking_reference.dart';

class AdLabBookingSheet extends StatefulWidget {
  final String adId;
  final String labClinicId;

  /// Human-readable clinic code (e.g. "SBL-001"). When present, the sheet
  /// resolves it to a fresh clinic doc ID before writing the order.
  final String? labClinicCode;

  final String labName;
  final String? labPhone;
  final String? labAddress;
  final String? headline;
  final String? body;
  final Map<String, dynamic> patient;

  const AdLabBookingSheet({
    super.key,
    required this.adId,
    required this.labClinicId,
    this.labClinicCode,
    required this.labName,
    required this.patient,
    this.labPhone,
    this.labAddress,
    this.headline,
    this.body,
  });

  @override
  State<AdLabBookingSheet> createState() => _AdLabBookingSheetState();
}

class _AdLabBookingSheetState extends State<AdLabBookingSheet> {
  bool _submitting = false;
  bool _sent = false;
  String? _error;
  String? _bookingRef;

  String? _resolvedClinicId;
  Future<String>? _resolveFuture;

  @override
  void initState() {
    super.initState();
    _resolveFuture = _resolveLabClinicId();
  }

  /// Resolve labClinicCode to clinics/{docId}.
  /// Falls back to labClinicId when the code is unavailable or unmatched.
  Future<String> _resolveLabClinicId() async {
    final code = widget.labClinicCode?.trim();

    if (code != null && code.isNotEmpty) {
      try {
        final snap = await FirebaseFirestore.instance
            .collection('clinics')
            .where('clinicCode', isEqualTo: code)
            .limit(1)
            .get();

        if (snap.docs.isNotEmpty) {
          return snap.docs.first.id;
        }

        debugPrint(
          '[BOOKING] no clinic with code "$code" — falling back to labClinicId',
        );
      } catch (e) {
        debugPrint('[BOOKING] clinic code lookup failed: $e');
      }
    }

    return widget.labClinicId;
  }

  double? _extractPrice(String? text) {
    if (text == null || text.isEmpty) return null;

    final match = RegExp(
      r'(?:₹|Rs\.?|INR)\s*(\d{2,6}(?:\.\d{1,2})?)',
      caseSensitive: false,
    ).firstMatch(text);

    if (match == null) return null;

    return double.tryParse(match.group(1) ?? '');
  }

  Future<void> _sendBooking() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final patientDocId = widget.patient['patientDocId'] as String?;

      if (patientDocId == null || patientDocId.isEmpty) {
        setState(() {
          _error =
              'No patient profile linked. Please complete your profile.';
          _submitting = false;
        });
        return;
      }

      // Resolve the clinic ID, reusing the cached result if available.
      _resolvedClinicId ??= await _resolveFuture!;
      final clinicId = _resolvedClinicId!;

      final now = FieldValue.serverTimestamp();
      final price = _extractPrice(widget.headline);

      final orderRef =
          FirebaseFirestore.instance.collection('labOrders').doc();

      final bookingRef = bookingRefFromDocId(orderRef.id);

      await orderRef.set({
        'labClinicId': clinicId,
        'labClinicCode': widget.labClinicCode,
        'labName': widget.labName,
        'patientDocId': patientDocId,
        'patientId': widget.patient['patientId'],
        'patientName': widget.patient['fullName'] ?? 'Patient',
        'patientPhone': widget.patient['phone'] ?? '',
        'patientAuthUid': widget.patient['authUid'],
        'tests': [
          {
            'name': widget.headline ?? 'Lab test',
            if (price != null) 'unitPrice': price,
          }
        ],
        'instructions': widget.body,
        'status': 'ordered',
        'released': false,
        'orderedAt': now,
        'createdAt': now,
        'updatedAt': now,
        'source': 'ad_booking',
        'sourceAdId': widget.adId,
        'attributionAt': now,
        'bookingRef': bookingRef,
      });

      if (!mounted) return;

      setState(() {
        _submitting = false;
        _sent = true;
        _bookingRef = bookingRef;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _submitting = false;
        _error = 'Could not send booking: $e';
      });
    }
  }

  Future<void> _callLab() async {
    final phone = widget.labPhone?.trim() ?? '';
    if (phone.isEmpty) return;

    final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri(scheme: 'tel', path: cleaned);

    try {
      await launchUrl(uri);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: _sent ? _buildConfirmation() : _buildForm(),
      ),
    );
  }

  Widget _buildForm() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    final money = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );

    final price = _extractPrice(widget.headline);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Book at ${widget.labName}',
                style: textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(false),
              icon: const Icon(Icons.close_rounded),
              tooltip: 'Close',
            ),
          ],
        ),
        Text(
          'Send a booking request. The lab will call you to confirm '
          'your sample collection time.',
          style: textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 18),
        _infoCard(
          icon: Icons.science_rounded,
          iconColor: colors.secondary,
          label: 'Test',
          title: widget.headline ?? 'Lab test',
          subtitle: widget.body,
          trailing: price != null ? money.format(price) : null,
        ),
        const SizedBox(height: 12),
        _infoCard(
          icon: Icons.local_hospital_rounded,
          iconColor: colors.primary,
          label: 'Lab',
          title: widget.labName,
          subtitle: widget.labAddress,
          phone: widget.labPhone,
        ),
        const SizedBox(height: 16),
        if (_error != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: colors.errorContainer,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: colors.error.withOpacity(0.25),
              ),
            ),
            child: Text(
              _error!,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onErrorContainer,
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: ElevatedButton(
                onPressed: _submitting ? null : _sendBooking,
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                  minimumSize: const Size.fromHeight(46),
                ),
                child: _submitting
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.onPrimary,
                        ),
                      )
                    : const Text('Send booking request'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            'Payment is collected by the lab at sample collection.',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  Widget _buildConfirmation() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Center(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.tertiaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.check_rounded,
              color: colors.onTertiaryContainer,
              size: 34,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            'Booking request sent',
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'The lab has received your booking. Please call them to '
          'confirm your sample collection time.',
          textAlign: TextAlign.center,
          style: textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 18),
        if (_bookingRef != null)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              vertical: 14,
              horizontal: 16,
            ),
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colors.primary.withOpacity(0.3),
                width: 1,
              ),
            ),
            child: Column(
              children: [
                Text(
                  'BOOKING ID',
                  style: textTheme.labelSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 6),
                SelectableText(
                  _bookingRef!,
                  style: textTheme.titleLarge?.copyWith(
                    fontFamily: 'monospace',
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                    letterSpacing: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 6),
                Text(
                  'Show or mention this ID when you call the lab.',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onPrimaryContainer.withOpacity(0.8),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        _infoCard(
          icon: Icons.science_rounded,
          iconColor: colors.secondary,
          label: 'Test',
          title: widget.headline ?? 'Lab test',
          subtitle: widget.body,
        ),
        const SizedBox(height: 12),
        _infoCard(
          icon: Icons.local_hospital_rounded,
          iconColor: colors.primary,
          label: 'Lab',
          title: widget.labName,
          subtitle: widget.labAddress,
          phone: widget.labPhone,
        ),
        const SizedBox(height: 18),
        if ((widget.labPhone ?? '').isNotEmpty)
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _callLab,
              icon: const Icon(Icons.call_rounded, size: 18),
              label: Text('Call ${widget.labName}'),
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                minimumSize: const Size.fromHeight(46),
              ),
            ),
          ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Done'),
          ),
        ),
      ],
    );
  }

  Widget _infoCard({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String title,
    String? subtitle,
    String? phone,
    String? trailing,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final textTheme = theme.textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 18),
              const SizedBox(width: 8),
              Text(
                label,
                style: textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (trailing != null)
                Text(
                  trailing,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if ((subtitle ?? '').isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          if ((phone ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  Icons.phone_rounded,
                  size: 13,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  phone!,
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
