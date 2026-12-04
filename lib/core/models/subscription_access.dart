
// lib/core/models/subscription_access.dart

import 'package:flutter/material.dart';

import 'subscription_models.dart';
import '../providers/subscription_providers.dart' show resolveState;

enum SubscriptionState {
  none,
  pendingPayment,
  active,
  grace,
  restricted,
  cancelled,
}

enum SubscriptionFeature {
  // ── Never gated ────────────────────────────────────────────────
  readClinical,
  writeClinical,
  emergencyAccess,
  existingPatientWorkflow,
  fullDataExport,

  // ── Gated by the target entity's subscription ──────────────────
  placeOrderAsPatient,
  addNewPatient,
  createLabOrder,
  createChemistOrder,
}

class SubscriptionAccess {
  final SubscriptionState state;
  final bool autoRenew;
  final bool cancelAtPeriodEnd;
  final int gracePeriodDays;

  const SubscriptionAccess._({
    required this.state,
    required this.autoRenew,
    required this.cancelAtPeriodEnd,
    required this.gracePeriodDays,
  });

  factory SubscriptionAccess.fromState(SubscriptionState state) =>
      SubscriptionAccess._(
        state: state,
        autoRenew: false,
        cancelAtPeriodEnd: false,
        gracePeriodDays: 7,
      );

  factory SubscriptionAccess.fromSub(Map<String, dynamic>? sub) {
    final state = resolveState(sub);

    final doc = sub == null
        ? null
        : SubscriptionDoc.fromMap(
            (sub['docId'] ?? '').toString(),
            sub,
          );

    return SubscriptionAccess._(
      state: state,
      autoRenew: doc?.autoRenew ?? false,
      cancelAtPeriodEnd: doc?.cancelAtPeriodEnd ?? false,
      gracePeriodDays: doc?.gracePeriodDays ?? 7,
    );
  }

  bool get isActive => state == SubscriptionState.active;

  bool get isInactive =>
      state == SubscriptionState.restricted ||
      state == SubscriptionState.pendingPayment ||
      state == SubscriptionState.none;

  // A cancellation scheduled during a paid period does not immediately
  // remove access. Grace period also retains access.
  bool get hasSubscriptionEntitlement =>
      state == SubscriptionState.active ||
      state == SubscriptionState.grace ||
      state == SubscriptionState.cancelled;

  // ─── Feature predicates ───────────────────────────────────────

  bool allows(SubscriptionFeature feature) {
    switch (feature) {
      // These existing workflows must remain available.
      case SubscriptionFeature.readClinical:
      case SubscriptionFeature.writeClinical:
      case SubscriptionFeature.emergencyAccess:
      case SubscriptionFeature.existingPatientWorkflow:
      case SubscriptionFeature.fullDataExport:
        return true;

      // These actions require the target entity to have subscription
      // entitlement. Pending payment does not grant access.
      case SubscriptionFeature.addNewPatient:
      case SubscriptionFeature.createLabOrder:
      case SubscriptionFeature.createChemistOrder:
      case SubscriptionFeature.placeOrderAsPatient:
        return hasSubscriptionEntitlement;
    }
  }

  // ─── Banner ────────────────────────────────────────────────────

  ({String text, Color color, IconData icon, bool showRenewCta})?
      get banner =>
          switch (state) {
            SubscriptionState.active => null,

            SubscriptionState.pendingPayment => (
                text: 'Your payment is being confirmed. Subscription '
                    'features will unlock after payment verification.',
                color: Colors.orange,
                icon: Icons.hourglass_top_rounded,
                showRenewCta: false,
              ),

            SubscriptionState.grace => autoRenew
                ? (
                    text: 'Your subscription is in its grace period. '
                        'Your renewal preference is enabled, but automatic '
                        'recurring payments are not currently supported. '
                        'Please renew manually.',
                    color: Colors.orange,
                    icon: Icons.schedule_rounded,
                    showRenewCta: true,
                  )
                : (
                    text: 'Your subscription period has ended. You have '
                        '$gracePeriodDays days of grace access. Renew now '
                        'to avoid losing subscription features.',
                    color: Colors.orange,
                    icon: Icons.schedule_rounded,
                    showRenewCta: true,
                  ),

            SubscriptionState.restricted => (
                text: 'Your subscription is inactive. You can still view '
                    'existing records, but new patients and new orders are '
                    'blocked until your subscription is renewed.',
                color: Colors.red,
                icon: Icons.lock_outline_rounded,
                showRenewCta: true,
              ),

            SubscriptionState.cancelled => (
                text: 'Your subscription is scheduled for cancellation. '
                    'Access continues until the end of the current paid '
                    'period. You can renew to continue afterwards.',
                color: Colors.blueGrey,
                icon: Icons.info_outline_rounded,
                showRenewCta: true,
              ),

            SubscriptionState.none => null,
          };

  bool get requiresLoginAcknowledgment =>
      state == SubscriptionState.restricted;
}
