
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class ManageSubscriptionsScreen extends StatefulWidget {
  const ManageSubscriptionsScreen({super.key});

  @override
  State<ManageSubscriptionsScreen> createState() =>
      _ManageSubscriptionsScreenState();
}

class _ManageSubscriptionsScreenState
    extends State<ManageSubscriptionsScreen>
    with SingleTickerProviderStateMixin {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  late final TabController _tabs;

  static const _entityTabs = [
    _EntityTab('Clinics', 'clinic', 'clinics'),
    _EntityTab('Labs', 'lab', 'clinics'),
    _EntityTab('Chemists', 'chemist', 'chemists'),
  ];

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage Subscriptions'),
        bottom: TabBar(
          controller: _tabs,
          tabs: _entityTabs.map((e) => Tab(text: e.label)).toList(),
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: _entityTabs.map(_buildEntityTab).toList(),
      ),
    );
  }

  Widget _buildEntityTab(_EntityTab tab) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _db.collection(tab.collection).snapshots(),
      builder: (context, entitySnapshot) {
        if (entitySnapshot.hasError) {
          return const Center(child: Text('Unable to load entities.'));
        }
        if (!entitySnapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final entities = entitySnapshot.data!.docs.where((doc) {
          final data = doc.data();

          if (tab.type == 'clinic') {
            return data['type'] != 'lab' &&
                data['orgType'] != 'lab' &&
                data['isLab'] != true;
          }

          if (tab.type == 'lab') {
            return data['type'] == 'lab' ||
                data['orgType'] == 'lab' ||
                data['isLab'] == true;
          }

          return true;
        }).toList();

        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _db
              .collection('subscriptions')
              .where('entityType', isEqualTo: tab.type)
              .snapshots(),
          builder: (context, subSnapshot) {
            if (subSnapshot.hasError) {
              return const Center(
                child: Text('Unable to load subscriptions.'),
              );
            }
            if (!subSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final canonical = <String, Map<String, dynamic>>{};

            for (final doc in subSnapshot.data!.docs) {
              final data = doc.data();
              final entityId = (data['entityId'] ?? '').toString();

              if (entityId.isNotEmpty &&
                  doc.id == '${tab.type}__$entityId') {
                canonical[entityId] = data;
              }
            }

            if (entities.isEmpty) {
              return Center(
                child: Text('No ${tab.label.toLowerCase()} found.'),
              );
            }

            final activeCount = canonical.values
                .where((s) => s['status'] == 'active')
                .length;

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${tab.label} (${entities.length})',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      '$activeCount Active',
                      style: const TextStyle(
                        color: Colors.green,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ...entities.map((entity) {
                  final data = entity.data();
                  final sub = canonical[entity.id];

                  final name = _entityName(data);
                  final code = _entityCode(data);

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                                    if (code.isNotEmpty)
                                      Text(
                                        code,
                                        style: Theme.of(context)
                                            .textTheme.bodySmall,
                                      ),
                                  ],
                                ),
                              ),
                              _statusChip(sub?['status']),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (sub == null)
                            const Text('No subscription assigned')
                          else ...[
                            Text(
                              '${sub['planName'] ?? 'Plan'} • '
                              '${_cycleLabel(sub['billingCycle'])}',
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Current paid amount: '
                              '${sub['amountInr'] == null ? 'Not paid yet' : '₹${_money(sub['amountInr'])}'}',
                            ),
                            Text(
                              'Starts: ${_date(sub['currentPeriodStart'])}',
                            ),
                            Text(
                              'Expires: ${_date(sub['currentPeriodEnd'])}',
                            ),
                            if (sub['status'] == 'pending_payment')
                              const Padding(
                                padding: EdgeInsets.only(top: 5),
                                child: Text(
                                  'Awaiting verified Razorpay payment',
                                  style: TextStyle(
                                    color: Colors.orange,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            if (sub['pendingPlan'] is Map)
                              const Padding(
                                padding: EdgeInsets.only(top: 5),
                                child: Text(
                                  'A plan change is awaiting payment',
                                  style: TextStyle(
                                    color: Colors.orange,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => _openEditor(
                                tab: tab,
                                entityId: entity.id,
                                entityName: name,
                                entityCode: code,
                                existing: sub,
                              ),
                              icon: const Icon(Icons.edit),
                              label: Text(
                                sub == null
                                    ? 'Assign Subscription'
                                    : 'Manage Subscription',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _openEditor({
    required _EntityTab tab,
    required String entityId,
    required String entityName,
    required String entityCode,
    required Map<String, dynamic>? existing,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SubscriptionEditor(
        entityType: tab.type,
        entityId: entityId,
        entityName: entityName,
        entityCode: entityCode,
        existing: existing,
      ),
    );
  }

  String _entityName(Map<String, dynamic> data) {
    return (data['name'] ??
            data['displayName'] ??
            data['clinicName'] ??
            data['chemistName'] ??
            'Unnamed account')
        .toString();
  }

  String _entityCode(Map<String, dynamic> data) {
    return (data['clinicCode'] ??
            data['code'] ??
            data['chemistCode'] ??
            '')
        .toString();
  }

  Widget _statusChip(dynamic status) {
    final value = (status ?? 'not assigned').toString();

    final color = switch (value) {
      'active' => Colors.green,
      'pending_payment' => Colors.orange,
      'suspended' => Colors.deepOrange,
      'expired' => Colors.red,
      _ => Colors.blueGrey,
    };

    return Chip(
      label: Text(
        value.replaceAll('_', ' ').toUpperCase(),
        style: const TextStyle(fontSize: 10),
      ),
      backgroundColor: color.withValues(alpha: 0.12),
      side: BorderSide.none,
      visualDensity: VisualDensity.compact,
    );
  }

  static String _money(dynamic value) {
    return NumberFormat('#,##0.00')
        .format((value as num?)?.toDouble() ?? 0);
  }

  static String _date(dynamic value) {
    if (value is Timestamp) {
      return DateFormat('dd MMM yyyy').format(value.toDate());
    }
    if (value is DateTime) {
      return DateFormat('dd MMM yyyy').format(value);
    }
    return 'Not set';
  }

  static String _cycleLabel(dynamic cycle) {
    switch (cycle) {
      case 'quarterly':
        return 'Quarterly';
      case 'halfYearly':
        return 'Half-yearly';
      case 'yearly':
        return 'Yearly';
      default:
        return 'Monthly';
    }
  }
}

class _EntityTab {
  final String label;
  final String type;
  final String collection;

  const _EntityTab(this.label, this.type, this.collection);
}

class _SubscriptionEditor extends StatefulWidget {
  final String entityType;
  final String entityId;
  final String entityName;
  final String entityCode;
  final Map<String, dynamic>? existing;

  const _SubscriptionEditor({
    required this.entityType,
    required this.entityId,
    required this.entityName,
    required this.entityCode,
    required this.existing,
  });

  @override
  State<_SubscriptionEditor> createState() =>
      _SubscriptionEditorState();
}

class _SubscriptionEditorState extends State<_SubscriptionEditor> {
  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final TextEditingController _reasonController = TextEditingController();

  String? _selectedPlanId;
  String _billingCycle = 'monthly';
  String _adminAction = 'keep_current';

  Map<String, dynamic>? _selectedPlan;

  bool _autoRenew = false;
  bool _loading = false;

  static const Map<String, String> _cycles = {
    'monthly': 'Monthly',
    'quarterly': 'Quarterly',
    'halfYearly': 'Half-yearly',
    'yearly': 'Yearly',
  };

  static const Map<String, String> _adminActions = {
    'keep_current': 'Keep current status',
    'suspended': 'Suspend subscription',
    'expired': 'Expire subscription',
  };

  @override
  void initState() {
    super.initState();

    final existing = widget.existing;

    if (existing != null) {
      _selectedPlanId =
          existing['pricingPlanId']?.toString();
      _billingCycle =
          existing['billingCycle']?.toString() ?? 'monthly';
      _autoRenew = existing['autoRenew'] == true;

      final pending = existing['pendingPlan'];

      if (pending is Map) {
        _selectedPlanId =
            pending['pricingPlanId']?.toString() ?? _selectedPlanId;
        _billingCycle =
            pending['billingCycle']?.toString() ?? _billingCycle;
      }
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _pricingOption() {
    final options = _selectedPlan?['pricingOptions'];
    if (options is! Map) return null;

    final option = options[_billingCycle];
    if (option is! Map) return null;

    return Map<String, dynamic>.from(option);
  }

  double _price() {
    return (_pricingOption()?['amount'] as num?)?.toDouble() ?? 0;
  }

  int _months() {
    return (_pricingOption()?['months'] as num?)?.toInt() ?? 1;
  }

  int _durationDays() {
    final durations = _selectedPlan?['durationDays'];
    if (durations is! Map) return 30;

    return (durations[_billingCycle] as num?)?.toInt() ?? 30;
  }

  bool _isSameSelection(Map<String, dynamic> current) {
    return current['pricingPlanId']?.toString() == _selectedPlanId &&
        (current['billingCycle']?.toString() ?? 'monthly') ==
            _billingCycle;
  }

  Future<void> _save() async {
    if (_loading) return;

    if (_selectedPlanId == null || _selectedPlan == null) {
      _message('Please select a subscription plan.');
      return;
    }

    if (_price() <= 0) {
      _message('The selected plan has an invalid price.');
      return;
    }

    if ((_selectedPlan!['entityType'] ?? '').toString() !=
        widget.entityType) {
      _message('Selected plan does not match this entity type.');
      return;
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null || uid.isEmpty) {
      _message('Admin session not found. Please sign in again.');
      return;
    }

    final reason = _reasonController.text.trim();
    final existing = widget.existing;
    final oldStatus = existing?['status']?.toString();
    final isNew = existing == null;

    final sameSelection =
        existing != null && _isSameSelection(existing);

    final isPendingPayment =
        oldStatus == 'pending_payment' || isNew;

    if (_adminAction != 'keep_current' && reason.isEmpty) {
      _message('Please enter a reason for this administrative action.');
      return;
    }

    setState(() => _loading = true);

    try {
      final canonicalId =
          '${widget.entityType}__${widget.entityId}';

      final ref = _db.collection('subscriptions').doc(canonicalId);
      final snapshot = await ref.get();

      final now = FieldValue.serverTimestamp();
      final batch = _db.batch();

      final selectedPlanData = {
        'pricingPlanId': _selectedPlanId,
        'planCode': _selectedPlan!['planCode'] ?? '',
        'planName': _selectedPlan!['planName'] ?? 'Standard',
        'planType': '${widget.entityType}_${_billingCycle}',
        'billingCycle': _billingCycle,
        'billingMonths': _months(),
        'durationDays': _durationDays(),
        'currency': _selectedPlan!['currency'] ?? 'INR',
      };

      final planChanged = !sameSelection;

      final data = <String, dynamic>{
        'entityType': widget.entityType,
        'entityId': widget.entityId,
        'entityName': widget.entityName,
        'entityCode': widget.entityCode,
        'autoRenew': _autoRenew,
        'updatedAt': now,
        'updatedBy': uid,
      };

      if (isNew) {
        // A new subscription is assigned but remains unpaid.
        data.addAll(selectedPlanData);
        data['status'] = 'pending_payment';

        // amountInr is deliberately not set here. It represents the
        // amount actually paid, not the current catalogue price.
        data['amountInr'] = FieldValue.delete();
        data['planAmount'] = FieldValue.delete();
        data['currentPeriodStart'] = FieldValue.delete();
        data['currentPeriodEnd'] = FieldValue.delete();
      } else if (isPendingPayment) {
        // A subscription that has never been activated can have its
        // selected plan changed while remaining pending payment.
        data.addAll(selectedPlanData);
        data['status'] = 'pending_payment';
        data['amountInr'] = FieldValue.delete();
        data['planAmount'] = FieldValue.delete();
        data['currentPeriodStart'] = FieldValue.delete();
        data['currentPeriodEnd'] = FieldValue.delete();
      } else if (planChanged) {
        // Existing paid subscription: do not replace its current plan,
        // amount, dates or status. Store the requested change separately.
        data['pendingPlan'] = {
          ...selectedPlanData,
          'quotedAmountInr': _price(),
          'requestedAt': Timestamp.now(),
          'requestedBy': uid,
        };
      } else {
        // Same plan and cycle: preserve the paid amount and dates.
        // In particular, do not copy the latest catalogue price here.
        data['pendingPlan'] = FieldValue.delete();
      }

      if (_adminAction != 'keep_current') {
        data['status'] = _adminAction;
        data['adminStatusReason'] = reason;
        data['adminStatusUpdatedAt'] = now;
        data['adminStatusUpdatedBy'] = uid;
      }

      batch.set(
        ref,
        {
          ...data,
          if (!snapshot.exists) 'createdAt': now,
        },
        SetOptions(merge: true),
      );

      // Keep older duplicate documents for history, but mark them as
      // superseded. The canonical document is the current record.
      final oldRecords = await _db
          .collection('subscriptions')
          .where('entityType', isEqualTo: widget.entityType)
          .where('entityId', isEqualTo: widget.entityId)
          .get();

      for (final doc in oldRecords.docs) {
        if (doc.id == canonicalId) continue;

        batch.update(doc.reference, {
          'status': 'superseded',
          'supersededBy': canonicalId,
          'updatedAt': now,
          'updatedBy': uid,
        });
      }

      final statusChanged = _adminAction != 'keep_current';
      final shouldAudit = isNew || planChanged || statusChanged;

      if (shouldAudit) {
        final auditRef =
            _db.collection('subscriptionAuditLogs').doc();

        String action;

        if (isNew) {
          action = 'subscription_assigned_pending_payment';
        } else if (statusChanged) {
          action = 'admin_subscription_status_changed';
        } else if (planChanged && isPendingPayment) {
          action = 'pending_subscription_plan_changed';
        } else {
          action = 'subscription_plan_change_requested';
        }

        batch.set(auditRef, {
          'subscriptionId': canonicalId,
          'entityType': widget.entityType,
          'entityId': widget.entityId,
          'action': action,
          'previousStatus': oldStatus ?? 'not_assigned',
          'newStatus': data['status'] ?? oldStatus,
          'previousPlanCode': existing?['planCode'],
          'requestedPlanCode': _selectedPlan!['planCode'],
          'previousBillingCycle': existing?['billingCycle'],
          'requestedBillingCycle': _billingCycle,
          'requestedAmountInr': _price(),
          'reason': reason.isNotEmpty
              ? reason
              : isNew
                  ? 'New subscription assignment; payment required'
                  : 'Plan change requested; payment required',
          'adminUid': uid,
          'createdAt': now,
        });
      }

      await batch.commit();

      if (!mounted) return;

      Navigator.pop(context);

      final message = isNew
          ? 'Subscription assigned. Razorpay payment is required.'
          : statusChanged
              ? 'Administrative status updated.'
              : planChanged && !isPendingPayment
                  ? 'Plan change saved. Current paid access is unchanged until payment.'
                  : planChanged
                      ? 'Pending subscription plan updated.'
                      : 'Subscription details saved. Existing paid amount and dates were preserved.';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } catch (e) {
      _message('Unable to save subscription: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _db
          .collection('subscriptionPricing')
          .where('entityType', isEqualTo: widget.entityType)
          .where('isActive', isEqualTo: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const SizedBox(
            height: 250,
            child: Center(
              child: Text('Unable to load master pricing plans.'),
            ),
          );
        }

        if (!snapshot.hasData) {
          return const SizedBox(
            height: 250,
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final plans = snapshot.data!.docs;

        if (_selectedPlanId != null) {
          for (final plan in plans) {
            if (plan.id == _selectedPlanId) {
              _selectedPlan = plan.data();
              break;
            }
          }
        }

        if (_selectedPlan == null && plans.isNotEmpty) {
          final existingCode = widget.existing?['planCode']?.toString();

          QueryDocumentSnapshot<Map<String, dynamic>>? initial;

          for (final plan in plans) {
            if (plan.data()['planCode'] == existingCode) {
              initial = plan;
              break;
            }
          }

          initial ??= plans.first;

          _selectedPlanId = initial.id;
          _selectedPlan = initial.data();
        }

        return _buildEditor(plans);
      },
    );
  }

  Widget _buildEditor(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> plans,
  ) {
    final existing = widget.existing;
    final status = existing?['status']?.toString() ?? 'not assigned';
    final paidAmount = existing?['amountInr'];
    final hasPaidPeriod = existing?['currentPeriodEnd'] != null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Subscription Details',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: _loading
                      ? null
                      : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(
              widget.entityName,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (widget.entityCode.isNotEmpty)
              Text(
                widget.entityCode,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            const SizedBox(height: 18),

            if (existing != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Current status: ${status.toUpperCase()}'),
                      const SizedBox(height: 5),
                      Text(
                        'Current paid amount: '
                        '${paidAmount == null ? 'Not paid yet' : '₹${_formatMoney(paidAmount)}'}',
                      ),
                      Text(
                        'Current expiry: ${_formatDate(existing['currentPeriodEnd'])}',
                      ),
                      if (hasPaidPeriod)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'Changes to the selected plan will not affect this paid period.',
                            style: TextStyle(
                              color: Colors.green,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            const Text(
              'Master Pricing Plan',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),

            DropdownButtonFormField<String>(
              value: plans.any((p) => p.id == _selectedPlanId)
                  ? _selectedPlanId
                  : null,
              isExpanded: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Select plan',
              ),
              items: plans.map((plan) {
                final data = plan.data();

                return DropdownMenuItem<String>(
                  value: plan.id,
                  child: Text(
                    '${data['planName'] ?? 'Plan'} '
                    '(${data['planCode'] ?? ''})',
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              onChanged: _loading
                  ? null
                  : (value) {
                      if (value == null) return;
                      final plan =
                          plans.firstWhere((p) => p.id == value);

                      setState(() {
                        _selectedPlanId = value;
                        _selectedPlan = plan.data();
                      });
                    },
            ),

            if (plans.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'No active master plans found. Create a plan in Subscription Pricing first.',
                  style: TextStyle(color: Colors.red),
                ),
              ),

            if (_selectedPlan != null) ...[
              const SizedBox(height: 10),
              Text(
                (_selectedPlan!['description'] ?? '').toString(),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_selectedPlan!['features'] is List)
                ...(_selectedPlan!['features'] as List).map(
                  (feature) => Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.check_circle,
                          size: 16,
                          color: Colors.green,
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: Text(feature.toString())),
                      ],
                    ),
                  ),
                ),
            ],

            const SizedBox(height: 18),
            const Text(
              'Billing Cycle',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),

            DropdownButtonFormField<String>(
              value: _cycles.containsKey(_billingCycle)
                  ? _billingCycle
                  : 'monthly',
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
              ),
              items: _cycles.entries.map((entry) {
                return DropdownMenuItem<String>(
                  value: entry.key,
                  child: Text(entry.value),
                );
              }).toList(),
              onChanged: _loading
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _billingCycle = value);
                      }
                    },
            ),

            const SizedBox(height: 12),
            Card(
              child: ListTile(
                title: const Text('Current catalogue price'),
                subtitle: Text(
                  '${_months()} month(s) • $_durationDays() days',
                ),
                trailing: Text(
                  '₹${_formatMoney(_price())}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
            ),

            if (existing != null && hasPaidPeriod)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'This is the latest catalogue price, not a change to the amount already paid. It will apply only when the new payment is completed.',
                  style: TextStyle(
                    color: Colors.blueGrey,
                    fontSize: 12,
                  ),
                ),
              ),

            const SizedBox(height: 18),
            const Text(
              'Administrative Status Action',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),

            DropdownButtonFormField<String>(
              value: _adminAction,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
              ),
              items: _adminActions.entries.map((entry) {
                return DropdownMenuItem<String>(
                  value: entry.key,
                  child: Text(entry.value),
                );
              }).toList(),
              onChanged: _loading
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _adminAction = value);
                      }
                    },
            ),

            const SizedBox(height: 12),
            TextField(
              controller: _reasonController,
              maxLines: 2,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Admin reason',
                hintText: 'Required for suspension or expiry',
              ),
            ),

            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-renew preference'),
              subtitle: const Text(
                'Preference only. Automatic recurring Razorpay billing is not enabled.',
              ),
              value: _autoRenew,
              onChanged: _loading
                  ? null
                  : (value) {
                      setState(() => _autoRenew = value);
                    },
            ),

            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Only a verified Razorpay payment can activate a subscription or apply a pending plan change. Saving this screen does not activate, renew or extend a paid period.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),

            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _loading || plans.isEmpty ? null : _save,
                icon: _loading
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.save),
                label: Text(
                  _loading ? 'Saving...' : 'Save Subscription',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(dynamic value) {
    if (value is Timestamp) {
      return DateFormat('dd MMM yyyy').format(value.toDate());
    }
    if (value is DateTime) {
      return DateFormat('dd MMM yyyy').format(value);
    }
    return 'Not set — awaiting payment';
  }

  String _formatMoney(dynamic value) {
    return NumberFormat('#,##0.00')
        .format((value as num?)?.toDouble() ?? 0);
  }
}
