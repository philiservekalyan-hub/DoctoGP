
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/appointment_model.dart';
import '../../app/router.dart';

class ReceptionStatsService {
  final _db = FirebaseFirestore.instance;

  // ---------------------------------------------------------------
  // Today's appointments — current clinic only
  // ---------------------------------------------------------------
  Stream<List<AppointmentModel>> todayAll(String clinicId) {
    if (clinicId.isEmpty) {
      return Stream.value(<AppointmentModel>[]);
    }

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));

    return _db
        .collection('appointments')
        .where('clinicId', isEqualTo: clinicId)
        .where(
          'slot',
          isGreaterThanOrEqualTo: Timestamp.fromDate(start),
        )
        .where(
          'slot',
          isLessThan: Timestamp.fromDate(end),
        )
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => AppointmentModel.fromMap(
                    doc.id,
                    doc.data(),
                  ))
              .toList(),
        );
  }

  // ---------------------------------------------------------------
  // Invoice and consultation-fee statistics — current clinic only
  // ---------------------------------------------------------------
  //
  // Collected:
  //   1. Invoices issued today with amountPaid > 0.
  //   2. Consultation fees paid today.
  //
  // Unpaid:
  //   3. All-time invoices with status draft or issued.
  //   4. All-time appointments with paymentStatus unpaid.
  //
  // Unpaid amounts remain visible until paid or waived.

  Stream<InvoiceDayStats> todayInvoices(String clinicId) {
    if (clinicId.isEmpty) {
      return Stream.value(
        const InvoiceDayStats(
          unpaidCount: 0,
          unpaidAmount: 0,
          collectedAmount: 0,
        ),
      );
    }

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));

    // 1. Paid invoices today.
    final paidInvoicesStream = _db
        .collection('invoices')
        .where('clinicId', isEqualTo: clinicId)
        .where(
          'issuedAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(start),
        )
        .where(
          'issuedAt',
          isLessThan: Timestamp.fromDate(end),
        )
        .snapshots();

    // 2. Consultation fees paid today.
    final paidFeesStream = _db
        .collection('appointments')
        .where('clinicId', isEqualTo: clinicId)
        .where(
          'consultEndedAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(start),
        )
        .where(
          'consultEndedAt',
          isLessThan: Timestamp.fromDate(end),
        )
        .snapshots();

    // 3. Unpaid invoices — all time, current clinic only.
    final unpaidInvoicesStream = _db
        .collection('invoices')
        .where('clinicId', isEqualTo: clinicId)
        .where('status', whereIn: ['draft', 'issued'])
        .snapshots();

    // 4. Unpaid consultation fees — all time, current clinic only.
    final unpaidFeesStream = _db
        .collection('appointments')
        .where('clinicId', isEqualTo: clinicId)
        .where(
          'paymentStatus',
          isEqualTo: PaymentStatus.unpaid.name,
        )
        .snapshots();

    return _combineStats(
      paidInvoicesStream,
      paidFeesStream,
      unpaidInvoicesStream,
      unpaidFeesStream,
    );
  }

  // ---------------------------------------------------------------
  // Patient appointments
  // ---------------------------------------------------------------
  Stream<List<AppointmentModel>> patientAppointments(
    String patientDocId,
  ) {
    return _db
        .collection('appointments')
        .where('patientDocId', isEqualTo: patientDocId)
        .orderBy('slot', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => AppointmentModel.fromMap(
                    doc.id,
                    doc.data(),
                  ))
              .toList(),
        );
  }
}

// ---------------------------------------------------------------
// Combine four Firestore streams.
// Emit only after all four have delivered at least once.
// ---------------------------------------------------------------
Stream<InvoiceDayStats> _combineStats(
  Stream<QuerySnapshot<Map<String, dynamic>>> paidInvoices,
  Stream<QuerySnapshot<Map<String, dynamic>>> paidFees,
  Stream<QuerySnapshot<Map<String, dynamic>>> unpaidInvoices,
  Stream<QuerySnapshot<Map<String, dynamic>>> unpaidFees,
) {
  QuerySnapshot<Map<String, dynamic>>? paidInvSnap;
  QuerySnapshot<Map<String, dynamic>>? paidFeeSnap;
  QuerySnapshot<Map<String, dynamic>>? unpaidInvSnap;
  QuerySnapshot<Map<String, dynamic>>? unpaidFeeSnap;

  bool paidInvSeen = false;
  bool paidFeeSeen = false;
  bool unpaidInvSeen = false;
  bool unpaidFeeSeen = false;

  

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      paidInvSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      paidFeeSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      unpaidInvSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      unpaidFeeSub;

  void emit(StreamController<InvoiceDayStats> controller) {
    if (!paidInvSeen ||
        !paidFeeSeen ||
        !unpaidInvSeen ||
        !unpaidFeeSeen) {
      return;
    }

    if (paidInvSnap == null ||
        paidFeeSnap == null ||
        unpaidInvSnap == null ||
        unpaidFeeSnap == null) {
      return;
    }

    controller.add(
      _stats(
        paidInvoices: paidInvSnap!,
        paidFees: paidFeeSnap!,
        unpaidInvoices: unpaidInvSnap!,
        unpaidFees: unpaidFeeSnap!,
      ),
    );
  }

  late StreamController<InvoiceDayStats> out;

  out = StreamController<InvoiceDayStats>(
    onListen: () {
      paidInvSub = paidInvoices.listen(
        (snapshot) {
          paidInvSnap = snapshot;
          paidInvSeen = true;
          emit(out);
        },
        onError: out.addError,
      );

      paidFeeSub = paidFees.listen(
        (snapshot) {
          paidFeeSnap = snapshot;
          paidFeeSeen = true;
          emit(out);
        },
        onError: out.addError,
      );

      unpaidInvSub = unpaidInvoices.listen(
        (snapshot) {
          unpaidInvSnap = snapshot;
          unpaidInvSeen = true;
          emit(out);
        },
        onError: out.addError,
      );

      unpaidFeeSub = unpaidFees.listen(
        (snapshot) {
          unpaidFeeSnap = snapshot;
          unpaidFeeSeen = true;
          emit(out);
        },
        onError: out.addError,
      );
    },
    onCancel: () async {
      await paidInvSub?.cancel();
      await paidFeeSub?.cancel();
      await unpaidInvSub?.cancel();
      await unpaidFeeSub?.cancel();
    },
  );

  return out.stream;
}

// ---------------------------------------------------------------
// Calculate totals from the four clinic-scoped query results.
// ---------------------------------------------------------------
InvoiceDayStats _stats({
  required QuerySnapshot<Map<String, dynamic>> paidInvoices,
  required QuerySnapshot<Map<String, dynamic>> paidFees,
  required QuerySnapshot<Map<String, dynamic>> unpaidInvoices,
  required QuerySnapshot<Map<String, dynamic>> unpaidFees,
}) {
  int unpaidCount = 0;
  double unpaidAmount = 0;
  double collected = 0;

  // Collected: paid invoices today.
  for (final doc in paidInvoices.docs) {
    final data = doc.data();
    final paid = (data['amountPaid'] as num?)?.toDouble() ?? 0;

    if (paid > 0) {
      collected += paid;
    }
  }

  // Collected: consultation fees paid today.
  for (final doc in paidFees.docs) {
    final data = doc.data();
    final fees =
        (data['consultationFees'] as num?)?.toDouble() ?? 0;

    if (fees <= 0) continue;

    final status =
        '${data['paymentStatus'] ?? 'unpaid'}'.toLowerCase();

    if (status == 'paid') {
      collected += fees;
    }
  }

  // Unpaid: invoices with an outstanding balance.
  for (final doc in unpaidInvoices.docs) {
    final data = doc.data();
    final status = '${data['status'] ?? ''}';

    if (status != 'draft' && status != 'issued') continue;

    final total = ((data['total'] ?? data['totalAmount']) as num?)
            ?.toDouble() ??
        0;
    final paid = (data['amountPaid'] as num?)?.toDouble() ?? 0;
    final outstanding =
        (total - paid).clamp(0.0, double.infinity).toDouble();

    if (outstanding > 0) {
      unpaidCount++;
      unpaidAmount += outstanding;
    }
  }

  // Unpaid: consultation fees.
  for (final doc in unpaidFees.docs) {
    final data = doc.data();
    final fees =
        (data['consultationFees'] as num?)?.toDouble() ?? 0;

    if (fees <= 0) continue;

    final status =
        '${data['paymentStatus'] ?? 'unpaid'}'.toLowerCase();

    if (status == 'unpaid') {
      unpaidCount++;
      unpaidAmount += fees;
    }
  }

  return InvoiceDayStats(
    unpaidCount: unpaidCount,
    unpaidAmount: unpaidAmount,
    collectedAmount: collected,
  );
}

class InvoiceDayStats {
  final int unpaidCount;
  final double unpaidAmount;
  final double collectedAmount;

  const InvoiceDayStats({
    required this.unpaidCount,
    required this.unpaidAmount,
    required this.collectedAmount,
  });
}

final receptionStatsServiceProvider =
    Provider<ReceptionStatsService>(
  (ref) => ReceptionStatsService(),
);

final todayAllAppointmentsProvider =
    StreamProvider.autoDispose<List<AppointmentModel>>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  final clinicId = user?.clinicId ?? '';

  return ref
      .watch(receptionStatsServiceProvider)
      .todayAll(clinicId);
});

final todayInvoiceStatsProvider =
    StreamProvider.autoDispose<InvoiceDayStats>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  final clinicId = user?.clinicId ?? '';

  return ref
      .watch(receptionStatsServiceProvider)
      .todayInvoices(clinicId);
});

// NOTE:
// searchPatients, patientSearchProvider, and
// patientAppointmentsProvider are defined in dashboard_service.dart.
