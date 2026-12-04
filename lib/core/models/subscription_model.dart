// lib/core/models/subscription_models.dart
import 'package:cloud_firestore/cloud_firestore.dart';

class SubscriptionDoc {
  final String docId;
  final String entityType;
  final String entityId;
  final String? entityName;
  final String? entityCode;
  final String planType;
  final String status;
  final bool autoRenew;
  final bool cancelAtPeriodEnd;
  final int gracePeriodDays;
  final DateTime? currentPeriodStart;
  final DateTime? currentPeriodEnd;
  final num? planAmount;
  final String currency;
  final String billingCycle;

  const SubscriptionDoc({
    required this.docId,
    required this.entityType,
    required this.entityId,
    required this.planType,
    required this.status,
    required this.autoRenew,
    required this.cancelAtPeriodEnd,
    required this.gracePeriodDays,
    required this.currency,
    required this.billingCycle,
    this.entityName,
    this.entityCode,
    this.currentPeriodStart,
    this.currentPeriodEnd,
    this.planAmount,
  });

  factory SubscriptionDoc.fromMap(String id, Map<String, dynamic> m) {
    return SubscriptionDoc(
      docId: id,
      entityType: (m['entityType'] ?? '').toString(),
      entityId: (m['entityId'] ?? '').toString(),
      entityName: m['entityName']?.toString(),
      entityCode: m['entityCode']?.toString(),
      planType: (m['planType'] ?? '').toString(),
      status: (m['status'] ?? '').toString(),
      autoRenew: m['autoRenew'] == true,
      cancelAtPeriodEnd: m['cancelAtPeriodEnd'] == true,
      gracePeriodDays: (m['gracePeriodDays'] as num?)?.toInt() ?? 7,
      currentPeriodStart:
          (m['currentPeriodStart'] as Timestamp?)?.toDate(),
      currentPeriodEnd: (m['currentPeriodEnd'] as Timestamp?)?.toDate(),
      planAmount: m['planAmount'] as num? ?? m['amount'] as num?,
      currency: (m['currency'] ?? 'INR').toString(),
      billingCycle: (m['billingCycle'] ?? 'monthly').toString(),
    );
  }
}