
import 'package:cloud_firestore/cloud_firestore.dart';

class SubscriptionDoc {
  final String docId;
  final String entityType;
  final String entityId;
  final String? entityName;
  final String? entityCode;

  final String planType;
  final String? pricingPlanId;
  final String? planCode;
  final String? planName;

  final String status;
  final bool autoRenew;
  final bool cancelAtPeriodEnd;
  final int gracePeriodDays;

  final DateTime? currentPeriodStart;
  final DateTime? currentPeriodEnd;

  final num? planAmount;
  final num? amountInr;

  final String currency;
  final String billingCycle;
  final int billingMonths;
  final int durationDays;

  final DateTime? createdAt;
  final DateTime? updatedAt;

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
    this.pricingPlanId,
    this.planCode,
    this.planName,
    this.currentPeriodStart,
    this.currentPeriodEnd,
    this.planAmount,
    this.amountInr,
    this.billingMonths = 1,
    this.durationDays = 30,
    this.createdAt,
    this.updatedAt,
  });

  factory SubscriptionDoc.fromMap(
    String id,
    Map<String, dynamic> m,
  ) {
    DateTime? readDate(dynamic value) {
      if (value is Timestamp) return value.toDate();
      if (value is DateTime) return value;
      return null;
    }

    return SubscriptionDoc(
      docId: id,
      entityType: (m['entityType'] ?? '').toString(),
      entityId: (m['entityId'] ?? '').toString(),
      entityName: m['entityName']?.toString(),
      entityCode: m['entityCode']?.toString(),

      planType: (m['planType'] ?? '').toString(),
      pricingPlanId: m['pricingPlanId']?.toString(),
      planCode: m['planCode']?.toString(),
      planName: m['planName']?.toString(),

      status: (m['status'] ?? '').toString(),
      autoRenew: m['autoRenew'] == true,
      cancelAtPeriodEnd: m['cancelAtPeriodEnd'] == true,
      gracePeriodDays:
          (m['gracePeriodDays'] as num?)?.toInt() ?? 7,

      currentPeriodStart: readDate(m['currentPeriodStart']),
      currentPeriodEnd: readDate(m['currentPeriodEnd']),

      planAmount: m['planAmount'] as num? ??
          m['amountInr'] as num? ??
          m['amount'] as num?,

      amountInr: m['amountInr'] as num? ??
          m['planAmount'] as num? ??
          m['amount'] as num?,

      currency: (m['currency'] ?? 'INR').toString(),
      billingCycle: (m['billingCycle'] ?? 'monthly').toString(),

      billingMonths:
          (m['billingMonths'] as num?)?.toInt() ?? 1,

      durationDays:
          (m['durationDays'] is num)
              ? (m['durationDays'] as num).toInt()
              : 30,

      createdAt: readDate(m['createdAt']),
      updatedAt: readDate(m['updatedAt']),
    );
  }
}
