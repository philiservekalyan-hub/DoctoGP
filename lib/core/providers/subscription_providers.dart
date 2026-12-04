
// lib/core/providers/subscription_providers.dart

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/subscription_access.dart';
import '../models/subscription_models.dart';
import '../models/subscription_status.dart';

// ───────────────────────────────────────────────────────────────────
// Canonical subscription document provider
//
// Document ID convention:
// subscriptions/{entityType}__{entityId}
//
// Examples:
// subscriptions/clinic__JKqDwTkmAyFRV2LVelAZ
// subscriptions/chemist__ZyXnucgP4wRZDmiJ2BTq
//
// No planType lookup. One document per entity.
// ───────────────────────────────────────────────────────────────────

class _EntityKey {
  final String entityType;
  final String entityId;

  const _EntityKey(this.entityType, this.entityId);

  @override
  bool operator ==(Object other) =>
      other is _EntityKey &&
      other.entityType == entityType &&
      other.entityId == entityId;

  @override
  int get hashCode => Object.hash(entityType, entityId);
}

final _entitySubscriptionProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, _EntityKey>((ref, key) {
  final documentId = '${key.entityType}__${key.entityId}';

  return FirebaseFirestore.instance
      .collection('subscriptions')
      .doc(documentId)
      .snapshots()
      .map((snapshot) {
    if (!snapshot.exists) return null;

    final data = snapshot.data();

    if (data == null) return null;

    // Guard against an incorrectly named or mismatched document.
    if (data['entityType'] != key.entityType ||
        data['entityId'] != key.entityId) {
      return null;
    }

    return <String, dynamic>{
      'docId': snapshot.id,
      ...data,
    };
  });
});

// ───────────────────────────────────────────────────────────────────
// Resolve effective subscription access state
// ───────────────────────────────────────────────────────────────────

SubscriptionState resolveState(
  Map<String, dynamic>? sub, {
  DateTime? now,
}) {
  if (sub == null) {
    return SubscriptionState.none;
  }

  final clock = now ?? DateTime.now();

  final doc = SubscriptionDoc.fromMap(
    (sub['docId'] ?? '').toString(),
    sub,
  );

  // Payment has not yet been verified.
  if (doc.status == SubStatus.pendingPayment) {
    return SubscriptionState.pendingPayment;
  }

  // Admin suspension immediately restricts access.
  if (doc.status == SubStatus.suspended) {
    return SubscriptionState.restricted;
  }

  // Explicitly expired subscription.
  if (doc.status == SubStatus.expired) {
    return SubscriptionState.restricted;
  }

  final periodEnd = doc.currentPeriodEnd;

  // No verified subscription period means no paid access.
  if (periodEnd == null) {
    return SubscriptionState.restricted;
  }

  // Subscription is still within its paid period.
  if (clock.isBefore(periodEnd)) {
    if (doc.cancelAtPeriodEnd ||
        doc.status == SubStatus.cancelled) {
      return SubscriptionState.cancelled;
    }

    if (doc.status == SubStatus.active) {
      return SubscriptionState.active;
    }

    // Unknown or unsupported status: fail closed.
    return SubscriptionState.restricted;
  }

  // Grace period after the paid period expires.
  final graceEnd = periodEnd.add(
    Duration(days: doc.gracePeriodDays),
  );

  if (clock.isBefore(graceEnd) &&
      (doc.status == SubStatus.active ||
          doc.status == SubStatus.cancelled)) {
    return SubscriptionState.grace;
  }

  return SubscriptionState.restricted;
}

// ───────────────────────────────────────────────────────────────────
// Subscription access provider
//
// The three-field record is retained for compatibility with existing
// screens. planType is deliberately ignored.
// ───────────────────────────────────────────────────────────────────

final subscriptionAccessProvider = Provider.autoDispose.family<
    SubscriptionAccess,
    ({String entityType, String entityId, String planType})>(
  (ref, key) {
    final sub = ref.watch(
      _entitySubscriptionProvider(
        _EntityKey(key.entityType, key.entityId),
      ),
    ).valueOrNull;

    return SubscriptionAccess.fromSub(sub);
  },
);

// ───────────────────────────────────────────────────────────────────
// Typed canonical subscription provider
//
// Returns null when no canonical subscription exists or while loading.
// ───────────────────────────────────────────────────────────────────

final entitySubscriptionProvider = Provider.autoDispose.family<
    SubscriptionDoc?,
    ({String entityType, String entityId, String planType})>(
  (ref, key) {
    final raw = ref.watch(
      _entitySubscriptionProvider(
        _EntityKey(key.entityType, key.entityId),
      ),
    ).valueOrNull;

    if (raw == null) return null;

    return SubscriptionDoc.fromMap(
      (raw['docId'] ?? '').toString(),
      raw,
    );
  },
);
