
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/glass_card.dart';

class SubscriptionCheckoutScreen extends ConsumerStatefulWidget {
  final String entityType; // clinic | lab | chemist
  final String entityId;
  final String planType;

  const SubscriptionCheckoutScreen({
    super.key,
    required this.entityType,
    required this.entityId,
    required this.planType,
  });

  @override
  ConsumerState<SubscriptionCheckoutScreen> createState() =>
      _SubscriptionCheckoutScreenState();
}

class _SubscriptionCheckoutScreenState
    extends ConsumerState<SubscriptionCheckoutScreen> {
  bool _loading = true;
  bool _paying = false;
  Map<String, dynamic>? _doc;

  static const String _paymentPage =
      'https://stat.net.in/pay.html';

  late final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'asia-south1');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('subscriptions')
          .where('entityType', isEqualTo: widget.entityType)
          .where('entityId', isEqualTo: widget.entityId)
          .where('planType', isEqualTo: widget.planType)
          .limit(1)
          .get();

      if (!mounted) return;

      setState(() {
        _doc = snap.docs.isEmpty ? null : snap.docs.first.data();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;

      setState(() => _loading = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load subscription: $e')),
      );
    }
  }

  String get _productLabel => switch (widget.entityType) {
        'clinic' => 'Clinic',
        'lab' => 'Lab',
        'chemist' => 'Chemist',
        _ => 'Subscription',
      };

  String get _paymentFlow => switch (widget.entityType) {
        'clinic' => 'clinic-subscription',
        'lab' => 'lab-subscription',
        'chemist' => 'chemist-subscription',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      backgroundColor: colors.surface,
      appBar: AppBar(
        backgroundColor: colors.surface,
        elevation: 0,
        title: Text(
          'Renew ${_productLabel.toLowerCase()} subscription',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : _doc == null
                ? _emptyState()
                : _body(),
      ),
    );
  }

  Widget _emptyState() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: 48,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              'Your subscription hasn\'t been set up yet.\n'
              'Please contact your administrator to activate a plan.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final doc = _doc!;

    final planName =
        (doc['planName'] ?? doc['name'] ?? '$_productLabel plan').toString();

    final amount = (doc['planAmount'] as num?)?.toDouble() ??
        (doc['amount'] as num?)?.toDouble() ??
        (doc['price'] as num?)?.toDouble() ??
        0.0;

    final currency = (doc['currency'] ?? 'INR').toString();
    final cycle = (doc['billingCycle'] ?? 'monthly').toString();

    final periodEndRaw = doc['currentPeriodEnd'];
    final expiry =
        periodEndRaw is Timestamp ? periodEndRaw.toDate() : null;

    final status = (doc['status'] ?? '').toString();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$_productLabel plan',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                planName,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              _row(
                'Displayed amount',
                amount > 0
                    ? '$currency ${amount.toStringAsFixed(0)} / $cycle'
                    : 'Confirmed at checkout',
              ),
              if (expiry != null)
                _row(
                  'Current expiry',
                  DateFormat('d MMM yyyy').format(expiry),
                ),
              _row('Status', _statusLabel(status)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'The final payable amount is confirmed securely on the '
          'STAT payment page using the administrator-configured price.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              disabledBackgroundColor: colors.surfaceContainerHighest,
              disabledForegroundColor: colors.onSurfaceVariant,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: _paying || _paymentFlow.isEmpty
                ? null
                : _startPayment,
            icon: _paying
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.onPrimary,
                    ),
                  )
                : const Icon(Icons.lock_outline_rounded, size: 18),
            label: Text(
              _paying ? 'Preparing secure checkout…' : 'Continue to payment',
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            'Secure payment · Razorpay',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(String label, String value) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String s) => switch (s) {
        'active' => 'Active',
        'past_due' => 'Past due',
        'pending_payment' => 'Pending payment',
        'cancelled' => 'Cancelled',
        'expired' => 'Expired',
        '' => 'Not set',
        _ => s,
      };

  
Future<void> _startPayment() async {
  if (_paying) return;

  setState(() => _paying = true);

  try {
    debugPrint('========== PAYMENT DEBUG START ==========');
    debugPrint('[PAYMENT] Entity Type: ${widget.entityType}');
    debugPrint('[PAYMENT] Entity ID: ${widget.entityId}');
    debugPrint('[PAYMENT] Plan Type: ${widget.planType}');
    debugPrint('[PAYMENT] Payment Flow: $_paymentFlow');
    debugPrint('[PAYMENT] Calling createPaymentSession...');

    final callable = _functions.httpsCallable('createPaymentSession');

    final response = await callable.call({
      'role': widget.entityType,
      'entityId': widget.entityId,
      'flow': _paymentFlow,
    });

    debugPrint('[PAYMENT] Callable completed successfully.');
    debugPrint('[PAYMENT] Server response: ${response.data}');

    final data = Map<String, dynamic>.from(response.data as Map);
    final sessionId = data['sessionId']?.toString();

    if (sessionId == null || sessionId.isEmpty) {
      throw Exception('The server did not return a payment session.');
    }

    debugPrint('[PAYMENT] Session ID received.');
    debugPrint('[PAYMENT] Opening payment page: $_paymentPage');

    final uri = Uri.parse(_paymentPage).replace(
      queryParameters: {'session': sessionId},
    );

    if (!await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    )) {
      throw Exception('Could not open the secure payment page.');
    }

    debugPrint('[PAYMENT] Payment page opened successfully.');
    debugPrint('========== PAYMENT DEBUG END ==========');

  } on FirebaseFunctionsException catch (e, stack) {
    debugPrint('========== FIREBASE FUNCTION ERROR ==========');
    debugPrint('[PAYMENT] Error Code: ${e.code}');
    debugPrint('[PAYMENT] Error Message: ${e.message}');
    debugPrint('[PAYMENT] Error Details: ${e.details}');
    debugPrint('[PAYMENT] Stack Trace: $stack');
    debugPrint('==============================================');

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${e.code}: ${e.message ?? "Could not start payment."}'),
      ),
    );

  } catch (e, stack) {
    debugPrint('========== PAYMENT GENERAL ERROR ==========');
    debugPrint('[PAYMENT] Error: $e');
    debugPrint('[PAYMENT] Stack Trace: $stack');
    debugPrint('===========================================');

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Unable to start payment: $e')),
    );

  } finally {
    if (mounted) {
      setState(() => _paying = false);
    }
  }
}
}
