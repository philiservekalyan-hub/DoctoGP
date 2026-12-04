
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/router.dart';
import '../../../core/widgets/glass_card.dart';

class SubscriptionPricingScreen extends ConsumerWidget {
  const SubscriptionPricingScreen({super.key});

  static const _collection = 'subscriptionPricing';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: colors.surface,
        appBar: AppBar(
          title: const Text('Subscription Pricing'),
          backgroundColor: colors.surface,
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Clinics'),
              Tab(text: 'Labs'),
              Tab(text: 'Chemists'),
            ],
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openEditor(context, null, null),
          icon: const Icon(Icons.add),
          label: const Text('Add plan'),
        ),
        body: const TabBarView(
          children: [
            _PricingList(entityType: 'clinic'),
            _PricingList(entityType: 'lab'),
            _PricingList(entityType: 'chemist'),
          ],
        ),
      ),
    );
  }

  static void _openEditor(
  BuildContext context,
  String? entityType,
  Map<String, dynamic>? existing,
){
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(20),
        ),
      ),
      builder: (_) => _PricingEditor(
        entityType: entityType,
        existing: existing,
      ),
    );
  }
}

class _PricingList extends StatelessWidget {
  final String entityType;

  const _PricingList({required this.entityType});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection(SubscriptionPricingScreen._collection)
          .where('entityType', isEqualTo: entityType)
          .orderBy('sortOrder')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }

        if (!snapshot.hasData) {
          return Center(
            child: CircularProgressIndicator(color: colors.primary),
          );
        }

        final docs = snapshot.data!.docs;

        if (docs.isEmpty) {
          return Center(
            child: Text('No ${entityType} plans created yet.'),
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final doc = docs[index];
            final data = doc.data();
            final active = data['isActive'] == true;
            final options =
                Map<String, dynamic>.from(data['pricingOptions'] ?? {});

            return GlassCard(
              borderColor: active
                  ? colors.primary.withValues(alpha: .3)
                  : colors.outlineVariant,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            (data['planName'] ?? 'Unnamed plan').toString(),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        _statusChip(context, active),
                        PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'edit') {
                              SubscriptionPricingScreen._openEditor(
  					context,
  					entityType,
  					{'docId': doc.id, ...data},
				);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit plan'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Text(
                      (data['planCode'] ?? '').toString(),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                    if ((data['description'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(data['description'].toString()),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      'Monthly base: ${_money(data['amount'])}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Divider(height: 20),
                    const Text(
                      'Billing options',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    _optionLine('Monthly', options['monthly']),
                    _optionLine('3 months', options['quarterly']),
                    _optionLine('6 months', options['halfYearly']),
                    _optionLine('Yearly', options['yearly']),
                    if ((data['features'] as List?)?.isNotEmpty == true) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: (data['features'] as List)
                            .map((feature) => Chip(
                                  label: Text(feature.toString()),
                                  visualDensity: VisualDensity.compact,
                                ))
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  static String _money(dynamic value) {
    final amount = (value as num?)?.toDouble() ?? 0;
    return NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 2,
    ).format(amount);
  }

  static Widget _optionLine(String label, dynamic raw) {
    final option = raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{};
    final months = (option['months'] as num?)?.toInt() ?? 1;
    final discount =
        (option['discountPercent'] as num?)?.toDouble() ?? 0;
    final amount = (option['amount'] as num?)?.toDouble() ?? 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text('${discount.toStringAsFixed(0)}% off'),
          const SizedBox(width: 12),
          Text(
            _money(amount),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  static Widget _statusChip(BuildContext context, bool active) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: active ? colors.primaryContainer : colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        active ? 'Active' : 'Inactive',
        style: TextStyle(
          fontSize: 11,
          color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _PricingEditor extends ConsumerStatefulWidget {
  final String? entityType;
  final Map<String, dynamic>? existing;

  const _PricingEditor({
    required this.entityType,
    required this.existing,
  });

  @override
  ConsumerState<_PricingEditor> createState() => _PricingEditorState();
}

class _PricingEditorState extends ConsumerState<_PricingEditor> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _description;
  late final TextEditingController _amount;
  late final TextEditingController _features;
  late final TextEditingController _sortOrder;

  late String _entityType;
  late bool _active;

  final Map<String, TextEditingController> _discounts = {};
  bool _saving = false;

  static const _periods = {
    'monthly': 1,
    'quarterly': 3,
    'halfYearly': 6,
    'yearly': 12,
  };

  @override
  void initState() {
    super.initState();

    final data = widget.existing ?? {};
    _entityType = widget.entityType ?? 'clinic';
    _active = data['isActive'] != false;

    _name = TextEditingController(text: data['planName']?.toString() ?? '');
    _code = TextEditingController(text: data['planCode']?.toString() ?? '');
    _description =
        TextEditingController(text: data['description']?.toString() ?? '');
    _amount = TextEditingController(
      text: data['amount']?.toString() ?? '',
    );
    _features = TextEditingController(
      text: (data['features'] as List?)?.join(', ') ?? '',
    );
    _sortOrder = TextEditingController(
      text: (data['sortOrder'] ?? 0).toString(),
    );

    final options = Map<String, dynamic>.from(data['pricingOptions'] ?? {});

    for (final key in _periods.keys) {
      final option = options[key] is Map
          ? Map<String, dynamic>.from(options[key])
          : <String, dynamic>{};
      _discounts[key] = TextEditingController(
        text: (option['discountPercent'] ?? 0).toString(),
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _description.dispose();
    _amount.dispose();
    _features.dispose();
    _sortOrder.dispose();
    for (final controller in _discounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  double get _baseAmount =>
      double.tryParse(_amount.text.trim()) ?? 0;

  double _discount(String key) =>
      double.tryParse(_discounts[key]!.text.trim()) ?? 0;

  double _total(String key) {
    final months = _periods[key]!;
    return _baseAmount * months * (1 - _discount(key) / 100);
  }

  String _format(double amount) => NumberFormat.currency(
        locale: 'en_IN',
        symbol: '₹',
        decimalDigits: 2,
      ).format(amount);

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final amount = _baseAmount;
    final pricingOptions = <String, dynamic>{};

    for (final entry in _periods.entries) {
      final discount = _discount(entry.key);
      pricingOptions[entry.key] = {
        'months': entry.value,
        'discountPercent': discount,
        'amount': double.parse(_total(entry.key).toStringAsFixed(2)),
      };
    }

    setState(() => _saving = true);

    try {
      final db = FirebaseFirestore.instance;
      final entityType = _entityType;
      final planCode = _code.text.trim().toLowerCase();

      final duplicate = await db
          .collection(SubscriptionPricingScreen._collection)
          .where('entityType', isEqualTo: entityType)
          .where('planCode', isEqualTo: planCode)
          .get();

      final currentId = widget.existing?['docId']?.toString();

      if (duplicate.docs.any((doc) => doc.id != currentId)) {
        throw Exception('This plan code already exists for this entity type.');
      }

      final admin = ref.read(currentUserProvider).valueOrNull;
      final docRef = currentId != null
          ? db.collection(SubscriptionPricingScreen._collection).doc(currentId)
          : db.collection(SubscriptionPricingScreen._collection).doc();

      final data = <String, dynamic>{
        'entityType': entityType,
        'planCode': planCode,
        'planName': _name.text.trim(),
        'description': _description.text.trim(),
        'amount': amount,
        'currency': 'INR',
        'billingCycle': 'monthly',
        'pricingOptions': pricingOptions,
        'durationDays': {
          'monthly': 30,
          'quarterly': 90,
          'halfYearly': 180,
          'yearly': 365,
        },
        'features': _features.text
            .split(',')
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList(),
        'isActive': _active,
        'sortOrder': int.tryParse(_sortOrder.text.trim()) ?? 0,
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': admin?.uid ?? '',
      };

      if (widget.existing == null) {
        data['createdAt'] = FieldValue.serverTimestamp();
      }

      await docRef.set(data, SetOptions(merge: true));

      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Subscription pricing saved.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save plan: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.existing == null ? 'Create pricing plan' : 'Edit pricing plan',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 18),
                if (widget.existing == null) ...[
                  DropdownButtonFormField<String>(
                    value: _entityType,
                    decoration: const InputDecoration(
                      labelText: 'Entity type',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'clinic', child: Text('Clinic')),
                      DropdownMenuItem(value: 'lab', child: Text('Lab')),
                      DropdownMenuItem(value: 'chemist', child: Text('Chemist')),
                    ],
                    onChanged: (value) =>
                        setState(() => _entityType = value ?? 'clinic'),
                  ),
                  const SizedBox(height: 12),
                ],
                _input(_name, 'Plan name', required: true),
                _input(
                  _code,
                  'Unique plan code',
                  required: true,
                  hint: 'e.g. clinic_standard',
                ),
                _input(_description, 'Description', maxLines: 2),
                _input(
                  _amount,
                  'Monthly base price (₹)',
                  required: true,
                  keyboard: TextInputType.number,
                  validator: (value) {
                    final amount = double.tryParse(value ?? '');
                    if (amount == null || amount <= 0) {
                      return 'Enter a valid amount greater than zero';
                    }
                    return null;
                  },
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 18),
                Text(
                  'Longer-term discounts',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Discounts are applied to the monthly price multiplied by the number of months.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                _discountRow('Monthly', 'monthly', 'No discount'),
                _discountRow('3 months', 'quarterly', 'Quarterly discount'),
                _discountRow('6 months', 'halfYearly', 'Half-yearly discount'),
                _discountRow('Yearly', 'yearly', 'Annual discount'),
                const SizedBox(height: 18),
                _input(
                  _features,
                  'Features (comma separated)',
                  maxLines: 3,
                  hint: 'Appointments, Reports, Dashboard',
                ),
                _input(
                  _sortOrder,
                  'Display order',
                  keyboard: TextInputType.number,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Plan active'),
                  subtitle: const Text(
                    'Inactive plans cannot be assigned to new subscribers.',
                  ),
                  value: _active,
                  onChanged: (value) => setState(() => _active = value),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save pricing plan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _discountRow(String label, String key, String hint) {
    final isMonthly = key == 'monthly';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextFormField(
                  controller: _discounts[key],
                  enabled: !isMonthly,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Discount %',
                    hintText: isMonthly ? '0' : hint,
                    border: const OutlineInputBorder(),
                    suffixText: '%',
                  ),
                  validator: (value) {
                    final discount = double.tryParse(value ?? '');
                    if (discount == null || discount < 0 || discount >= 100) {
                      return 'Enter 0–99.99';
                    }
                    return null;
                  },
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total payable',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                      Text(
                        _format(_total(key)),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _input(
    TextEditingController controller,
    String label, {
    bool required = false,
    String? hint,
    int maxLines = 1,
    TextInputType? keyboard,
    String? Function(String?)? validator,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        keyboardType: keyboard,
        onChanged: onChanged,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        validator: validator ??
            (required
                ? (value) => value == null || value.trim().isEmpty
                    ? 'This field is required'
                    : null
                : null),
      ),
    );
  }
}
