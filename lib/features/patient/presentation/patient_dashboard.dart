// lib/features/patient/presentation/patient_dashboard.dart
import 'dart:typed_data';
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:ui' show ImageFilter;

import '../../../shared/widgets/clinic_app_bar.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_text_styles.dart';
import '../../../core/models/appointment_model.dart';
import '../../../core/models/appointment_request_model.dart';
import '../../../core/models/consultation_model.dart';
import '../../../core/models/lab_order_model.dart';
import '../../../core/providers/service_providers.dart';
import '../../../core/services/appointment_request_service.dart';
import '../../../core/services/appointment_service.dart';
import '../../../core/services/consultation_service.dart';
import '../../../core/widgets/glass_card.dart';
import '../../../core/widgets/section_header.dart';
import '../../../core/widgets/stat_card.dart';
import '../../../shared/widgets/role_badge.dart';
import '../../chemist/presentation/prescription_order_screen.dart';
import '../../../core/models/prescription_order_model.dart';
import '../../../core/models/chemist_model.dart';
import '../../chemist/presentation/patient_order_tracking_screen.dart';
import 'widgets/sponsored_offers_carousel.dart';
import '../../../core/models/pill_models.dart';
import '../../../app/theme/theme_provider.dart';

// -----------------------------------------------------------------
// Providers
// -----------------------------------------------------------------

final findCareLinkedClinicProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>?, String>(
        (ref, clinicId) async {
  if (clinicId.trim().isEmpty) return null;

  final doc = await FirebaseFirestore.instance
      .collection('clinics')
      .doc(clinicId)
      .get();

  if (!doc.exists) return null;

  return {
    'id': doc.id,
    ...?doc.data(),
  };
});

final findCareNearbyClinicsProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
        (ref, pincode) async {
  final normalized = pincode.trim();
  if (normalized.isEmpty) return [];

  final db = FirebaseFirestore.instance;

  final results = await Future.wait([
    db.collection('clinics')
        .where('pincode', isEqualTo: normalized)
        .get(),
    db.collection('clinics')
        .where('practiceAddress.pincode', isEqualTo: normalized)
        .get(),
  ]);

  final docs = <String, Map<String, dynamic>>{};

  for (final result in results) {
    for (final doc in result.docs) {
      final data = doc.data();
      final type = (data['type'] ?? '').toString().toLowerCase();

      // Only show active clinics, not labs.
      if (data['active'] == true && type == 'clinic') {
        docs[doc.id] = {
          'id': doc.id,
          ...data,
        };
      }
    }
  }

  final clinics = docs.values.toList();

  clinics.sort((a, b) {
    final nameA = (a['displayName'] ?? a['name'] ?? '').toString();
    final nameB = (b['displayName'] ?? b['name'] ?? '').toString();
    return nameA.toLowerCase().compareTo(nameB.toLowerCase());
  });

  return clinics;
});

final findCareDoctorsProvider =
    StreamProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
        (ref, clinicId) {
  if (clinicId.trim().isEmpty) {
    return Stream.value([]);
  }

  return FirebaseFirestore.instance
      .collection('clinicDoctorProfiles')
      .where('clinicId', isEqualTo: clinicId)
      .where('active', isEqualTo: true)
      .snapshots()
      .map((snapshot) {
    final doctors = snapshot.docs.map((doc) {
      return {
        'id': doc.id,
        ...doc.data(),
      };
    }).toList();

    doctors.sort((a, b) {
      final nameA = (a['doctorName'] ?? '').toString();
      final nameB = (b['doctorName'] ?? '').toString();
      return nameA.toLowerCase().compareTo(nameB.toLowerCase());
    });

    return doctors;
  });
});

final appointmentServiceProvider =
    Provider<AppointmentService>((ref) => AppointmentService());

final appointmentRequestServiceProvider =
    Provider<AppointmentRequestService>((ref) => AppointmentRequestService());

final patientRequestsProvider =
    StreamProvider.autoDispose<List<AppointmentRequestModel>>((ref) {
  final patient = ref.watch(currentPatientProvider).valueOrNull;
  if (patient == null || patient['isLabCustomer'] == true) {
    return const Stream.empty();
  }
  return ref
      .read(appointmentRequestServiceProvider)
      .watchPatientRequests(patient['patientDocId'] as String);
});

final doctorQueueProvider =
    StreamProvider.autoDispose.family<List<AppointmentModel>, String>(
        (ref, doctorDocId) {
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final end = start.add(const Duration(days: 1));

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('doctorDocId', isEqualTo: doctorDocId)
      .where('slot', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
      .where('slot', isLessThan: Timestamp.fromDate(end))
      .snapshots()
      .map((s) {
    final list = s.docs
        .map((d) => AppointmentModel.fromMap(d.id, d.data()))
        .where((a) =>
            a.status == AppointmentStatus.checkedIn ||
            a.status == AppointmentStatus.inConsult)
        .toList();
    list.sort((a, b) {
      if (a.status == AppointmentStatus.inConsult) return -1;
      if (b.status == AppointmentStatus.inConsult) return 1;
      final at = a.checkedInAt ?? a.slot;
      final bt = b.checkedInAt ?? b.slot;
      return at.compareTo(bt);
    });
    return list;
  });
});

final slotQueueProvider =
    StreamProvider.autoDispose.family<List<AppointmentModel>, String>(
        (ref, compositeKey) {
  final parts = compositeKey.split('|');
  if (parts.length != 2) return const Stream.empty();
  final doctorDocId = parts[0];
  final slotKey = parts[1];
  return ref
      .read(appointmentServiceProvider)
      .watchSlotQueue(doctorDocId: doctorDocId, slotKey: slotKey);
});

final pillSchedulesProvider =
    StreamProvider.autoDispose<List<PillSchedule>>((ref) {
  final authUid = FirebaseAuth.instance.currentUser?.uid;
  if (authUid == null) return const Stream.empty();

  return FirebaseFirestore.instance
      .collection('pillSchedules')
      .where('patientAuthUid', isEqualTo: authUid)
      .where('active', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs
          .map((d) => PillSchedule.fromMap(d.id, d.data()))
          .toList());
});

final todayPillDosesProvider =
    StreamProvider.autoDispose<List<PillDose>>((ref) {
  final authUid = FirebaseAuth.instance.currentUser?.uid;
  if (authUid == null) return const Stream.empty();

  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final end = start.add(const Duration(days: 1));

  return FirebaseFirestore.instance
      .collection('pillDoses')
      .where('patientAuthUid', isEqualTo: authUid)
      .where('scheduledAt',
          isGreaterThanOrEqualTo: Timestamp.fromDate(start))
      .where('scheduledAt', isLessThan: Timestamp.fromDate(end))
      .orderBy('scheduledAt')
      .snapshots()
      .map((s) =>
          s.docs.map((d) => PillDose.fromMap(d.id, d.data())).toList());
});

final upcomingPillDosesProvider =
    StreamProvider.autoDispose<List<PillDose>>((ref) {
  final authUid = FirebaseAuth.instance.currentUser?.uid;
  if (authUid == null) return const Stream.empty();

  return FirebaseFirestore.instance
      .collection('pillDoses')
      .where('patientAuthUid', isEqualTo: authUid)
      .where('scheduledAt', isGreaterThan: Timestamp.now())
      .orderBy('scheduledAt')
      .limit(30)
      .snapshots()
      .map((s) =>
          s.docs.map((d) => PillDose.fromMap(d.id, d.data())).toList());
});

final patientEmergencyContactProvider =
    StreamProvider.autoDispose<Map<String, dynamic>?>((ref) {
  final authUid = FirebaseAuth.instance.currentUser?.uid;
  if (authUid == null) return const Stream.empty();

  return FirebaseFirestore.instance
      .collection('emergencyContacts')
      .where('patientAuthUid', isEqualTo: authUid)
      .where('active', isEqualTo: true)
      .limit(1)
      .snapshots()
      .map((snap) {
    if (snap.docs.isEmpty) return null;
    final d = snap.docs.first;
    return <String, dynamic>{'contactDocId': d.id, ...d.data()};
  });
});

final patientLabOrdersProvider =
    StreamProvider.autoDispose<List<LabOrderModel>>((ref) {
  final userAsync = ref.watch(currentUserProvider);

  return userAsync.when(
    loading: () => const Stream.empty(),
    error: (_, __) => const Stream.empty(),
    data: (user) {
      if (user == null) return const Stream.empty();
      final db = FirebaseFirestore.instance;

      return db
          .collection('users')
          .doc(user.uid)
          .snapshots()
          .asyncExpand((userSnap) {
        final data = userSnap.data() ?? {};
        final linkedPatientDocId =
            (data['linkedPatientDocId'] ?? '').toString();
        final linkedDisplayPatientId =
            (data['linkedDisplayPatientId'] ?? '').toString();
        final labClinicId = (data['clinicId'] ?? '').toString();

        if (linkedPatientDocId.isNotEmpty) {
          return db
              .collection('labOrders')
              .where('patientDocId', isEqualTo: linkedPatientDocId)
              .snapshots()
              .map(_toSortedOrders);
        }

        if (linkedDisplayPatientId.isNotEmpty && labClinicId.isNotEmpty) {
          return db
              .collection('labOrders')
              .where('labClinicId', isEqualTo: labClinicId)
              .where('patientId', isEqualTo: linkedDisplayPatientId)
              .where('released', isEqualTo: true)
              .snapshots()
              .map(_toSortedOrders);
        }

        return const Stream.empty();
      });
    },
  );
});

List<LabOrderModel> _toSortedOrders(
    QuerySnapshot<Map<String, dynamic>> snap) {
  final list = snap.docs
      .map((d) => LabOrderModel.fromMap(d.id, d.data()))
      .toList();
  list.sort((a, b) => (b.orderedAt ?? DateTime(2000))
      .compareTo(a.orderedAt ?? DateTime(2000)));
  return list;
}

// -----------------------------------------------------------------
// Resolves the current patient record.
//
// Priority:
//   1. Clinic patient (users.linkedPatientDocId) — preferred
//   2. Lab customer (users.linkedLabCustomerDocId) — fallback
//   3. patients by userId / docId / email — last resort
// -----------------------------------------------------------------
final currentPatientProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  final user = await ref.watch(currentUserProvider.future);
  if (user == null) return null;
  debugPrint('currentPatientProvider uid=${user.uid} email=${user.email}');
  final db = FirebaseFirestore.instance;
  final userDoc = await db.collection('users').doc(user.uid).get();
  final userData = userDoc.data() ?? {};

  // 1. Clinic patient record — preferred whenever present.
  final linkedPatientDocId = (userData['linkedPatientDocId'] ?? '')
      .toString()
      .replaceAll('"', '')
      .replaceAll(RegExp(r'\s'), '')
      .trim();
  if (linkedPatientDocId.isNotEmpty) {
    final p =
        await db.collection('patients').doc(linkedPatientDocId).get();
    debugPrint('currentPatientProvider: linkedPatientDocId=[$linkedPatientDocId] '
        'len=${linkedPatientDocId.length} exists=${p.exists}');
    if (p.exists) {
      return _patientMap(
        p,
        user.uid,
        clinicId: userData['clinicId']?.toString(),
      );
    }
    debugPrint('WARN: linkedPatientDocId set but patients doc missing — '
        'falling through to lab-customer path');
  }

  // 2. Lab customer record — lab-only customer path.
  final linkedLabCustomerDocId =
      (userData['linkedLabCustomerDocId'] ?? '').toString();
  if (linkedLabCustomerDocId.isNotEmpty) {
    final c = await db
        .collection('labCustomers')
        .doc(linkedLabCustomerDocId)
        .get();
    if (c.exists) {
      return _labCustomerMap(
        c,
        user.uid,
        clinicId: userData['clinicId']?.toString(),
      );
    }

    final fallback = await db
        .collection('labCustomers')
        .where('linkedUserUid', isEqualTo: user.uid)
        .limit(1)
        .get();
    if (fallback.docs.isNotEmpty) {
      return _labCustomerMap(
        fallback.docs.first,
        user.uid,
        clinicId: userData['clinicId']?.toString(),
      );
    }
  }

  // 3. Fallback queries on `patients`.
  final byUid = await db
      .collection('patients')
      .where('userId', isEqualTo: user.uid)
      .limit(1)
      .get();
  if (byUid.docs.isNotEmpty) {
    return _patientMap(
      byUid.docs.first,
      user.uid,
      clinicId: userData['clinicId']?.toString(),
    );
  }

  final byDocId = await db.collection('patients').doc(user.uid).get();
  if (byDocId.exists) {
    return _patientMap(
      byDocId,
      user.uid,
      clinicId: userData['clinicId']?.toString(),
    );
  }

  final email = user.email?.trim().toLowerCase();
  if (email != null && email.isNotEmpty) {
    final byEmail = await db
        .collection('patients')
        .where('email', isEqualTo: email)
        .limit(1)
        .get();
    if (byEmail.docs.isNotEmpty) {
      return _patientMap(
        byEmail.docs.first,
        user.uid,
        clinicId: userData['clinicId']?.toString(),
      );
    }
  }

  return null;
});

Map<String, dynamic> _patientMap(
  DocumentSnapshot<Map<String, dynamic>> doc,
  String authUid, {
  String? clinicId,
}) {
  final data = doc.data() ?? {};
  return <String, dynamic>{
    ...data,
    'patientDocId': doc.id,
    'authUid': authUid,
    'patientId': data['patientId'] ?? doc.id,
    'clinicId': data['clinicId'] ?? clinicId ?? '',
    'isLabCustomer': false,
  };
}

Map<String, dynamic> _labCustomerMap(
  DocumentSnapshot<Map<String, dynamic>> doc,
  String authUid, {
  String? clinicId,
}) {
  final d = doc.data() ?? {};
  return <String, dynamic>{
    ...d,
    'patientDocId': doc.id,
    'authUid': authUid,
    'patientId': d['displayPatientId'] ?? doc.id,
    'fullName': d['fullName'] ?? '',
    'phone': d['phone'] ?? '',
    'email': d['email'] ?? '',
    'clinicId': d['clinicId'] ?? d['labClinicId'] ?? clinicId ?? '',
    'isLabCustomer': true,
  };
}

String _linkedProviderId(Map<String, dynamic> patient) {
  return (patient['clinicId'] ?? patient['labClinicId'] ?? '')
      .toString()
      .trim();
}

/// Live operational status for the clinic/lab linked to this patient.
/// Older organisation records without an `active` field remain active.
final patientLinkedProviderStatusProvider =
    StreamProvider.autoDispose.family<bool, String>((ref, clinicId) {
  if (clinicId.trim().isEmpty) return Stream.value(false);

  return FirebaseFirestore.instance
      .collection('clinics')
      .doc(clinicId)
      .snapshots()
      .map((snapshot) {
    if (!snapshot.exists) return false;
    return snapshot.data()?['active'] != false;
  });
});

final patientAppointmentsProvider =
    StreamProvider.autoDispose<List<AppointmentModel>>((ref) {
  final patient = ref.watch(currentPatientProvider).valueOrNull;
  if (patient == null || patient['isLabCustomer'] == true) {
    return const Stream.empty();
  }
  return ref
      .read(appointmentServiceProvider)
      .watchPatientAppointments(patient['patientDocId'] as String);
});

final patientDocumentsProvider = StreamProvider.autoDispose<
    List<QueryDocumentSnapshot<Map<String, dynamic>>>>((ref) {
  final patient = ref.watch(currentPatientProvider).valueOrNull;
  if (patient == null || patient['isLabCustomer'] == true) {
    return const Stream.empty();
  }
  return FirebaseFirestore.instance
      .collection('patientDocuments')
      .where('patientDocId', isEqualTo: patient['patientDocId'])
      .snapshots()
      .map((s) => s.docs.toList()
        ..sort((a, b) => _asDate(b.data()['createdAt'])
            .compareTo(_asDate(a.data()['createdAt']))));
});

final patientPharmacyBillsProvider =
    StreamProvider.autoDispose<List<PrescriptionOrderModel>>((ref) {
  final patient = ref.watch(currentPatientProvider).valueOrNull;
  if (patient == null || patient['isLabCustomer'] == true) {
    return const Stream.empty();
  }
  final patientDocId = patient['patientDocId'] as String;

  return FirebaseFirestore.instance
      .collection('prescriptionOrders')
      .where('patientDocId', isEqualTo: patientDocId)
      .where('status', whereIn: [
        'billed',
        'paidPendingVerification',
        'paid',
        'preparing',
        'outForDelivery',
        'delivered',
      ])
      .orderBy('placedAt', descending: true)
      .snapshots()
      .map((snap) => snap.docs
          .map((d) => PrescriptionOrderModel.fromMap(d.id, d.data()))
          .toList());
});

final patientBillingProvider =
    StreamProvider.autoDispose<List<AppointmentModel>>((ref) {
  final patient = ref.watch(currentPatientProvider).valueOrNull;
  if (patient == null || patient['isLabCustomer'] == true) {
    return const Stream.empty();
  }
  final patientDocId = patient['patientDocId'] as String;

  return FirebaseFirestore.instance
      .collection('appointments')
      .where('patientDocId', isEqualTo: patientDocId)
      .snapshots()
      .map((snap) {
    final list = snap.docs
        .map((d) => AppointmentModel.fromMap(d.id, d.data()))
        .where((a) =>
            a.consultationFees != null && a.consultationFees! > 0)
        .toList()
      ..sort((a, b) {
        final at = a.consultEndedAt ?? a.slot;
        final bt = b.consultEndedAt ?? b.slot;
        return bt.compareTo(at);
      });

    return list;
  });
});

// -----------------------------------------------------------------
// NEW — Consent + security providers
// -----------------------------------------------------------------
final patientConsentProvider =
    StreamProvider.autoDispose<Map<String, dynamic>?>((ref) {
  final userAsync = ref.watch(currentUserProvider);
  return userAsync.when(
    loading: () => const Stream.empty(),
    error: (_, __) => const Stream.empty(),
    data: (user) {
      if (user == null) return const Stream.empty();
      return FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots()
          .map((snap) {
        final d = snap.data();
        if (d == null) return null;
        return <String, dynamic>{
          'consent_status': d['consent_status'] == true,
          'consent_version': d['consent_version'] as String?,
          'consent_accepted_purposes':
              (d['consent_accepted_purposes'] as List?)?.cast<String>() ??
                  const <String>[],
          'consent_updated_at': d['consent_updated_at'],
          'is_minor': d['is_minor'] == true,
          'guardian_name': d['guardian_name'],
          'guardian_relationship': d['guardian_relationship'],
        };
      });
    },
  );
});

final patientSecurityPrefsProvider =
    StreamProvider.autoDispose<Map<String, dynamic>>((ref) {
  final userAsync = ref.watch(currentUserProvider);
  return userAsync.when(
    loading: () => const Stream.empty(),
    error: (_, __) => const Stream.empty(),
    data: (user) {
      if (user == null) return const Stream.empty();
      return FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .snapshots()
          .map((snap) =>
              (snap.data()?['security'] as Map<String, dynamic>?) ?? {});
    },
  );
});

// -----------------------------------------------------------------
// Consultation stream — keyed by appointment doc ID
// -----------------------------------------------------------------
final appointmentConsultationProvider = StreamProvider.autoDispose
    .family<ConsultationModel?, String>((ref, appointmentDocId) {
  return ConsultationService()
      .watchByAppointment(appointmentDocId)
      .transform(StreamTransformer<ConsultationModel?, ConsultationModel?>.fromHandlers(
    handleData: (data, sink) => sink.add(data),
    handleError: (error, stack, sink) {
      if (error is FirebaseException &&
          (error.code == 'permission-denied' ||
              error.code == 'permission_denied')) {
        sink.add(null);
        sink.close();
      } else {
        sink.addError(error, stack);
      }
    },
  ));
});

DateTime _asDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value) ?? DateTime(2000);
  return DateTime(2000);
}

String _dateLabel(DateTime date) => DateFormat('EEE, dd MMM yyyy').format(date);

String _money(dynamic amount) {
  final n = amount is num ? amount : num.tryParse('$amount') ?? 0;
  return NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2)
      .format(n);
}

String _labStatusLabel(LabOrderStatus s) {
  switch (s) {
    case LabOrderStatus.ordered:
      return 'Ordered';
    case LabOrderStatus.accepted:
      return 'Accepted';
    case LabOrderStatus.sampleCollected:
      return 'Sample collected';
    case LabOrderStatus.processing:
      return 'Processing';
    case LabOrderStatus.ready:
      return 'Ready';
    case LabOrderStatus.delivered:
      return 'Delivered';
    case LabOrderStatus.cancelled:
      return 'Cancelled';
    case LabOrderStatus.noShow:
      return 'No-show';
    case LabOrderStatus.unknown:
      return 'Unknown';
  }
}

Color _labStatusColor(LabOrderStatus s) {
  switch (s) {
    case LabOrderStatus.ordered:
      return AppColors.textMuted;
    case LabOrderStatus.accepted:
    case LabOrderStatus.sampleCollected:
      return AppColors.info;
    case LabOrderStatus.processing:
      return AppColors.warning;
    case LabOrderStatus.ready:
    case LabOrderStatus.delivered:
      return AppColors.success;
    case LabOrderStatus.cancelled:
    case LabOrderStatus.noShow:
      return AppColors.error;
    case LabOrderStatus.unknown:
      return AppColors.textMuted;
  }
}

// -----------------------------------------------------------------
// Dashboard
// -----------------------------------------------------------------
class PatientDashboard extends ConsumerStatefulWidget {
  const PatientDashboard({super.key});

  @override
  ConsumerState<PatientDashboard> createState() => _PatientDashboardState();
}

class _PatientDashboardState extends ConsumerState<PatientDashboard> {
  String _selectedTabLabel = 'Overview';
  LabOrderStatus? _labFilter;
  bool _refreshing = false;

  static const _fullTabs = <({String label, IconData icon})>[
    (label: 'Overview', icon: Icons.dashboard_rounded),
    (label: 'Appointments', icon: Icons.event_available_rounded),
    (label: 'Find Care', icon: Icons.search_rounded),
    (label: 'Queue', icon: Icons.people_alt_rounded),
    (label: 'Lab reports', icon: Icons.science_rounded),
    (label: 'Medical records', icon: Icons.medical_information_rounded),
    (label: 'Documents', icon: Icons.folder_copy_rounded),
    (label: 'Billing', icon: Icons.receipt_long_rounded),
    (label: 'Profile', icon: Icons.person_rounded),
    (label: 'Privacy & security', icon: Icons.shield_rounded),
  ];

  static const _labOnlyTabs = <({String label, IconData icon})>[
    (label: 'Overview', icon: Icons.dashboard_rounded),
    (label: 'Lab reports', icon: Icons.science_rounded),
    (label: 'Profile', icon: Icons.person_rounded),
    (label: 'Privacy & security', icon: Icons.shield_rounded),
  ];

  bool _isLabOnly(Map<String, dynamic> patient) =>
      patient['isLabCustomer'] == true;

  List<({String label, IconData icon})> _tabsFor(
          Map<String, dynamic> patient) =>
      _isLabOnly(patient) ? _labOnlyTabs : _fullTabs;

 @override
Widget build(BuildContext context) {
  final userAsync = ref.watch(currentUserProvider);
  final patientAsync = ref.watch(currentPatientProvider);
  final apptAsync = ref.watch(patientAppointmentsProvider);

  return Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    appBar: ClinicAppBar(
      title: 'Patient Portal',
      extraActions: [
        IconButton(
          tooltip: _refreshing ? 'Refreshing…' : 'Refresh dashboard',
          onPressed: _refreshing ? null : _refreshAll,
          icon: _refreshing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.patientAccent,
                  ),
                )
              : const Icon(Icons.refresh_rounded, size: 20),
        ),
      ],
    ),
    body: SafeArea(
      top: false, // AppBar already consumes the status-bar inset
      child: userAsync.when(
        loading: () => const Center(
            child: CircularProgressIndicator(color: AppColors.primary)),
        error: (e, _) => _errorState('Unable to load your account. $e'),
        data: (user) {
          if (user == null) return _errorState('Please sign in to continue.');
          return patientAsync.when(
            loading: () => const Center(
                child: CircularProgressIndicator(color: AppColors.primary)),
            error: (e, _) =>
                _errorState('Unable to load patient details. $e'),
            data: (patient) {
              if (patient == null) {
                return _errorState(
                  'We could not find a patient profile or lab record linked '
                  'to this account. Ask your clinic or lab to add you.',
                );
              }
              final name =
                  (patient['fullName'] ?? user.name ?? 'Patient').toString();
              final tabs = _tabsFor(patient);
              final currentLabel =
                  tabs.any((t) => t.label == _selectedTabLabel)
                      ? _selectedTabLabel
                      : 'Overview';

              return RefreshIndicator(
                color: AppColors.primary,
                onRefresh: () async {
                  await Future.wait([
                    ref.refresh(currentPatientProvider.future),
                    ref.refresh(patientAppointmentsProvider.future),
                    ref.refresh(patientDocumentsProvider.future),
                    ref.refresh(patientBillingProvider.future),
                    ref.refresh(patientRequestsProvider.future),
                    ref.refresh(patientLabOrdersProvider.future),
                    ref.refresh(patientConsentProvider.future),
                    ref.refresh(patientSecurityPrefsProvider.future),
                  ]);
                },
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding:
                            const EdgeInsets.fromLTRB(18, 14, 18, 28),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Card grid is the only nav surface, on Overview only.
                            if (currentLabel == 'Overview') ...[
                              _primaryNav(tabs, currentLabel),
                              const SizedBox(height: 24),
                            ],

                            // Back arrow on every sub-screen so the
                            // user can return to Overview.
                            if (currentLabel != 'Overview')
                              _screenHeader(currentLabel),

                            switch (currentLabel) {
                              'Appointments' => _appointments(apptAsync,
                                  patient: patient),
                              'Find Care' => _findCare(),
                              'Queue' => _queue(apptAsync),
                              'Lab reports' => _labReports(),
                              'Medical records' =>
                                _medicalRecords(patient),
                              'Documents' => _documents(patient),
                              'Billing' => _billing(patient),
                              'Profile' => _profile(patient),
                              'Privacy & security' =>
                                _privacyAndSecurity(patient),
                              _ => _overview(patient, name, apptAsync),
                            },
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    ),
  );
}

Widget _primaryNav(
  List<({String label, IconData icon})> tabs,
  String current,
) {
  final colors = Theme.of(context).colorScheme;
  final textTheme = Theme.of(context).textTheme;

  final items = tabs.where((t) => t.label != 'Overview').toList();

  return GridView.builder(
  shrinkWrap: true,
  physics: const NeverScrollableScrollPhysics(),
  padding: EdgeInsets.zero,
  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 3,
    crossAxisSpacing: 12,
    mainAxisSpacing: 12,
    childAspectRatio: 0.82,   
  ),
  itemCount: items.length,
  itemBuilder: (context, i) {
    final t = items[i];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _selectedTabLabel = t.label),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outline),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(8),   
                decoration: BoxDecoration(
                  color: AppColors.patientAccent
                      .withOpacity(isDark ? .22 : .13),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  t.icon,
                  size: 20,                         
                  color: AppColors.patientAccent,
                ),
              ),
              const SizedBox(height: 6),             
              Text(
                t.label,
                textAlign: TextAlign.center,
                maxLines: 2,                        
                overflow: TextOverflow.ellipsis,
                softWrap: true,
                style: textTheme.labelSmall?.copyWith(
  		fontSize: 10.5,          
  		letterSpacing: -0.1,     
  		fontWeight: FontWeight.w600,
  		color: colors.onSurface,
  		height: 1.15,
		),
              ),
            ],
          ),
        ),
      ),
    );
  },
);
}
// Back arrow on sub-screens.
Widget _screenHeader(String title) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          IconButton(
            onPressed: () =>
                setState(() => _selectedTabLabel = 'Overview'),
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Back to overview',
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: 4),
          Expanded(child: Text(title, style: AppTextStyles.h1)),
        ],
      ),
    );

  Widget _errorState(String message) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.health_and_safety_rounded,
                size: 48, color: AppColors.patientAccent),
            const SizedBox(height: 14),
            Text(message,
                textAlign: TextAlign.center, style: AppTextStyles.body),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () {
                ref.invalidate(currentPatientProvider);
                ref.invalidate(currentUserProvider);
              },
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ]),
        ),
      );

Future<void> _refreshAll() async {
  if (_refreshing) return;
  setState(() => _refreshing = true);
  try {
    await Future.wait([
      ref.refresh(currentPatientProvider.future),
      ref.refresh(patientAppointmentsProvider.future),
      ref.refresh(patientDocumentsProvider.future),
      ref.refresh(patientBillingProvider.future),
      ref.refresh(patientRequestsProvider.future),
      ref.refresh(patientLabOrdersProvider.future),
      ref.refresh(patientConsentProvider.future),
      ref.refresh(patientSecurityPrefsProvider.future),
    ]);
  } catch (e) {
    if (mounted) _toast('Refresh failed: $e', AppColors.error);
  } finally {
    if (mounted) setState(() => _refreshing = false);
  }
}


 

  

  String _providerId(Map<String, dynamic> patient) =>
      _linkedProviderId(patient);

  Widget _providerAvailabilityBanner(Map<String, dynamic> patient) {
    final clinicId = _providerId(patient);
    final AsyncValue<bool>? status = clinicId.isEmpty
        ? null
        : ref.watch(patientLinkedProviderStatusProvider(clinicId));

    if (status?.valueOrNull == true) return const SizedBox.shrink();

    final String message;
    if (clinicId.isEmpty) {
      message =
          'Your linked clinic or lab could not be identified. Please contact your provider.';
    } else if (status == null || status.isLoading) {
      message =
          'Checking your clinic or lab availability. New requests are temporarily disabled.';
    } else if (status.hasError) {
      message =
          'We could not verify your clinic or lab availability. New requests are temporarily disabled. Please try again later.';
    } else {
      message =
          'Your clinic or lab is currently unavailable on STAT. You can still view your existing appointments, reports and medical history.';
    }

    return _infoBanner(
      message,
      AppColors.warning,
      Icons.info_outline_rounded,
    );
  }

  Future<bool> _checkProviderBeforeRequest(
    Map<String, dynamic> patient,
  ) async {
    final clinicId = _providerId(patient);
    if (clinicId.isEmpty) {
      if (mounted) {
        _toast(
          'Your linked clinic or lab could not be identified.',
          AppColors.error,
        );
      }
      return false;
    }

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('clinics')
          .doc(clinicId)
          .get();
      final active = snapshot.exists && snapshot.data()?['active'] != false;
      if (!active && mounted) {
        _toast(
          'Your clinic or lab is currently unavailable on STAT.',
          AppColors.error,
        );
      }
      return active;
    } catch (e) {
      if (mounted) {
        _toast(
          'Could not verify clinic or lab availability. Please try again.',
          AppColors.error,
        );
      }
      return false;
    }
  }

  // -----------------------------------------------------------------
  // Find Care
  // -----------------------------------------------------------------
  

Widget _findCare() {
  final patientAsync = ref.watch(currentPatientProvider);
  final colors = Theme.of(context).colorScheme;

  return patientAsync.when(
    loading: () => const Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: CircularProgressIndicator(),
      ),
    ),
    error: (e, _) => _findCareMessage(
      'Unable to load your patient profile.',
    ),
    data: (patient) {
      if (patient == null) {
        return _findCareMessage(
          'Patient profile could not be found.',
        );
      }

      final clinicId = _linkedProviderId(patient);
      final pincode = (patient['pincode'] ?? '').toString().trim();

      final linkedClinicAsync = clinicId.isEmpty
          ? null
          : ref.watch(findCareLinkedClinicProvider(clinicId));

      final nearbyClinicsAsync = pincode.isEmpty
          ? null
          : ref.watch(findCareNearbyClinicsProvider(pincode));

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // -------------------------------------------------------
          // HERO HEADER
          // -------------------------------------------------------
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  colors.primary,
                  colors.primary.withOpacity(.76),
                  colors.secondary.withOpacity(.88),
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withOpacity(.17),
                  blurRadius: 20,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: colors.onPrimary.withOpacity(.16),
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: colors.onPrimary.withOpacity(.25),
                        ),
                      ),
                      child: Text(
                        'STAT HEALTHCARE NETWORK',
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.health_and_safety_rounded,
                      color: colors.onPrimary.withOpacity(.9),
                      size: 30,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  'Find the right care.\nCloser to home.',
                  style: TextStyle(
                    color: colors.onPrimary,
                    fontSize: 25,
                    fontWeight: FontWeight.w800,
                    height: 1.18,
                    letterSpacing: -.5,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Discover trusted STAT-connected clinics, '
                  'meet their doctors and request appointments.',
                  style: TextStyle(
                    color: colors.onPrimary.withOpacity(.9),
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Icon(
                      Icons.location_on_rounded,
                      color: colors.onPrimary,
                      size: 17,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      pincode.isEmpty
                          ? 'Location not available'
                          : 'Discovering care around $pincode',
                      style: TextStyle(
                        color: colors.onPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 26),

          // -------------------------------------------------------
          // LINKED CLINIC
          // -------------------------------------------------------
          _findCareSectionHeading(
            'Your Linked Clinic',
            'Your existing healthcare connection',
            Icons.verified_user_rounded,
          ),

          const SizedBox(height: 12),

          if (linkedClinicAsync == null)
            _findCareMessage(
              'No clinic is currently linked to your patient profile.',
            )
          else
            linkedClinicAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (e, _) => _findCareMessage(
                'Unable to load your linked clinic.',
              ),
              data: (clinic) {
                if (clinic == null) {
                  return _findCareMessage(
                    'Your linked clinic could not be found.',
                  );
                }

                return _findCareClinicCard(
                  patient: patient,
                  clinic: clinic,
                  isLinked: true,
                );
              },
            ),

          const SizedBox(height: 28),

          // -------------------------------------------------------
          // NEARBY CLINICS
          // -------------------------------------------------------
          _findCareSectionHeading(
            'Clinics Near You',
            'Explore healthcare providers in your area',
            Icons.location_on_rounded,
          ),

          const SizedBox(height: 8),

          if (nearbyClinicsAsync == null)
            _findCareMessage(
              'Please update your pincode in your patient profile '
              'to discover nearby clinics.',
            )
          else
            nearbyClinicsAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (e, _) => _findCareMessage(
                'Unable to load nearby clinics.',
              ),
              data: (clinics) {
                final nearby = clinics
                    .where((c) => c['id'] != clinicId)
                    .toList();

                if (nearby.isEmpty) {
                  return _findCareMessage(
                    'No additional STAT clinics were found '
                    'in your pincode yet. Please check again later.',
                  );
                }

                return Column(
                  children: nearby.map((clinic) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _findCareClinicCard(
                        patient: patient,
                        clinic: clinic,
                        isLinked: false,
                      ),
                    );
                  }).toList(),
                );
              },
            ),

          const SizedBox(height: 16),

          // -------------------------------------------------------
          // INDEPENDENT DOCTOR BOOKING
          // -------------------------------------------------------
          _independentDoctorComingSoonCard(),

          const SizedBox(height: 12),
        ],
      );
    },
  );
}

// ---------------------------------------------------------------
// SECTION HEADING
// ---------------------------------------------------------------
Widget _findCareSectionHeading(
  String title,
  String subtitle,
  IconData icon,
) {
  final colors = Theme.of(context).colorScheme;

  return Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Container(
        height: 43,
        width: 43,
        decoration: BoxDecoration(
          color: colors.primary.withOpacity(.11),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(
          icon,
          color: colors.primary,
          size: 22,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTextStyles.h3),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: AppTextStyles.caption,
            ),
          ],
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------
// EMPTY / INFORMATION MESSAGE
// ---------------------------------------------------------------
Widget _findCareMessage(String message) {
  final colors = Theme.of(context).colorScheme;

  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: colors.surface.withOpacity(.65),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(
        color: colors.outline.withOpacity(.16),
      ),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          color: colors.primary,
          size: 21,
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Text(
            message,
            style: AppTextStyles.bodyMuted.copyWith(height: 1.5),
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------
// CLINIC CARD
// ---------------------------------------------------------------

Widget _findCareClinicCard({
  required Map<String, dynamic> patient,
  required Map<String, dynamic> clinic,
  required bool isLinked,
}) {
  final colors = Theme.of(context).colorScheme;

  final clinicId = (clinic['id'] ?? '').toString();
  final clinicName =
      (clinic['displayName'] ?? clinic['name'] ?? 'STAT Clinic')
          .toString();
  final address = (clinic['address'] ?? '').toString();
  final phone = (clinic['phone'] ?? '').toString();

  final doctorsAsync = ref.watch(findCareDoctorsProvider(clinicId));

  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 11),
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: colors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isLinked
            ? colors.primary.withOpacity(.38)
            : colors.outline.withOpacity(.18),
      ),
      boxShadow: [
        BoxShadow(
          color: colors.shadow.withOpacity(.045),
          blurRadius: 9,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Compact clinic header
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              height: 43,
              width: 43,
              decoration: BoxDecoration(
                color: colors.primary.withOpacity(.10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.local_hospital_rounded,
                color: colors.primary,
                size: 23,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clinicName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        isLinked
                            ? Icons.verified_rounded
                            : Icons.health_and_safety_outlined,
                        size: 13,
                        color: isLinked
                            ? colors.primary
                            : colors.secondary,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          isLinked
                              ? 'YOUR LINKED CLINIC'
                              : 'STAT NETWORK CLINIC',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9,
                            letterSpacing: .45,
                            fontWeight: FontWeight.w800,
                            color: isLinked
                                ? colors.primary
                                : colors.secondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),

        // Compact contact details
        if (address.isNotEmpty || phone.isNotEmpty) ...[
          const SizedBox(height: 10),
          if (address.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 15,
                  color: colors.onSurface.withOpacity(.55),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: colors.onSurface.withOpacity(.70),
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          if (phone.isNotEmpty) ...[
            const SizedBox(height: 5),
            Row(
              children: [
                Icon(
                  Icons.phone_outlined,
                  size: 14,
                  color: colors.onSurface.withOpacity(.55),
                ),
                const SizedBox(width: 7),
                Text(
                  phone,
                  style: AppTextStyles.caption.copyWith(
                    color: colors.onSurface.withOpacity(.70),
                  ),
                ),
              ],
            ),
          ],
        ],

        // Doctors
        const SizedBox(height: 11),
        Row(
          children: [
            Icon(
              Icons.medical_services_outlined,
              size: 16,
              color: colors.primary,
            ),
            const SizedBox(width: 6),
            Text(
              'Available Doctors',
              style: AppTextStyles.caption.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        doctorsAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (e, _) => Text(
            'Unable to load doctor profiles.',
            style: AppTextStyles.caption.copyWith(
              color: colors.onSurface.withOpacity(.60),
            ),
          ),
          data: (doctors) {
            if (doctors.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(
                  'Doctor profiles coming soon.',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.onSurface.withOpacity(.60),
                  ),
                ),
              );
            }

            return Column(
              children: doctors.map((doctor) {
                final doctorName =
                    (doctor['doctorName'] ?? 'Doctor').toString();
                final specialization =
                    (doctor['specialization'] ?? '').toString();
                final photoUrl =
                    (doctor['photoUrl'] ?? '').toString().trim();

                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 19,
                        backgroundColor:
                            colors.primary.withOpacity(.11),
                        child: photoUrl.isEmpty
                            ? Icon(
                                Icons.person_rounded,
                                color: colors.primary,
                                size: 21,
                              )
                            : ClipOval(
                                child: Image.network(
                                  photoUrl,
                                  width: 38,
                                  height: 38,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Icon(
                                    Icons.person_rounded,
                                    color: colors.primary,
                                    size: 21,
                                  ),
                                ),
                              ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              doctorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                fontWeight: FontWeight.w800,
                                color: colors.onSurface,
                              ),
                            ),
                            if (specialization.isNotEmpty)
                              Text(
                                specialization,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.caption.copyWith(
                                  color: colors.primary,
                                  fontSize: 11,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: colors.primary.withOpacity(.65),
                      ),
                    ],
                  ),
                );
              }).toList(),
            );
          },
        ),

        const SizedBox(height: 7),

        // Compact appointment action
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: clinic['active'] == true
                ? () => _showFindCareRequestSheet(
                      patient: patient,
                      clinic: clinic,
                    )
                : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              disabledBackgroundColor:
                  colors.onSurface.withOpacity(.10),
              disabledForegroundColor:
                  colors.onSurface.withOpacity(.35),
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 10),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: const Icon(
              Icons.calendar_month_rounded,
              size: 16,
            ),
            label: const Text(
              'Request Appointment',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Future<void> _showFindCareRequestSheet({
  required Map<String, dynamic> patient,
  required Map<String, dynamic> clinic,
}) async {
  final reasonCtrl = TextEditingController();

  final clinicId = (clinic['id'] ?? '').toString();
  final clinicName =
      (clinic['displayName'] ?? clinic['name'] ?? 'STAT Clinic')
          .toString();

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(24),
      ),
    ),
    builder: (sheetContext) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          22,
          20,
          MediaQuery.of(sheetContext).viewInsets.bottom + 22,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Request an appointment', style: AppTextStyles.h3),
            const SizedBox(height: 6),
            Text(clinicName, style: AppTextStyles.bodyMuted),
            const SizedBox(height: 16),
            TextField(
              controller: reasonCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Reason for appointment',
                hintText: 'Briefly describe why you need an appointment',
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
                    onPressed: () =>
                        Navigator.pop(sheetContext, true),
                    child: const Text('Send Request'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );

  if (result != true) {
    reasonCtrl.dispose();
    return;
  }

  try {
    // Recheck that the selected clinic is still active.
    final clinicDoc = await FirebaseFirestore.instance
        .collection('clinics')
        .doc(clinicId)
        .get();

    if (!clinicDoc.exists || clinicDoc.data()?['active'] != true) {
      if (mounted) {
        _toast(
          'This clinic is currently unavailable.',
          AppColors.error,
        );
      }
      return;
    }

    await ref.read(appointmentRequestServiceProvider).createRequest(
          patientDocId: patient['patientDocId'] as String,
          patientId: '${patient['patientId'] ?? ''}',
          patientName: '${patient['fullName'] ?? 'Patient'}',
          patientPhone: '${patient['phone'] ?? ''}',
          clinicId: clinicId,
          reason: reasonCtrl.text.trim().isEmpty
              ? 'Appointment request'
              : reasonCtrl.text.trim(),
          kind: 'new_appointment',
        );

    if (mounted) {
      _toast(
        'Appointment request sent to $clinicName.',
        AppColors.success,
      );
    }
  } catch (e) {
    if (mounted) {
      _toast(
        'Could not send appointment request: $e',
        AppColors.error,
      );
    }
  } finally {
    reasonCtrl.dispose();
  }
}

  Widget _findCareDirectoryCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required String message,
  }) {
    final colors = Theme.of(context).colorScheme;

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: colors.primary.withOpacity(.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: colors.primary, size: 21),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTextStyles.h3),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTextStyles.caption),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surface.withOpacity(.72),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 17, color: colors.onSurface.withOpacity(.65)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(message, style: AppTextStyles.bodyMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _independentDoctorComingSoonCard() {
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.primary.withOpacity(.96),
            colors.secondary.withOpacity(.88),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: colors.primary.withOpacity(.18),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.onPrimary.withOpacity(.16),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(
                      color: colors.onPrimary.withOpacity(.35)),
                ),
                child: Text(
                  'COMING SOON',
                  style: TextStyle(
                    color: colors.onPrimary,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
              ),
              const Spacer(),
              Icon(Icons.medical_services_rounded,
                  color: colors.onPrimary, size: 30),
            ],
          ),
          const SizedBox(height: 15),
          Text(
            'Your Doctor. Your Choice.',
            style: TextStyle(
              color: colors.onPrimary,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Independent Doctor Booking on STAT',
            style: TextStyle(
              color: colors.onPrimary.withOpacity(.96),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Find and book appointments directly with doctors who visit multiple clinics and hospitals.',
            style: TextStyle(
              color: colors.onPrimary.withOpacity(.88),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 9,
            children: [
              _comingSoonFeature(Icons.location_on_outlined,
                  'Multiple locations', colors.onPrimary),
              _comingSoonFeature(Icons.calendar_month_outlined,
                  'Visiting schedules', colors.onPrimary),
              _comingSoonFeature(Icons.currency_rupee_rounded,
                  'Clear consultation fees', colors.onPrimary),
              _comingSoonFeature(Icons.event_available_rounded,
                  'Easy booking', colors.onPrimary),
            ],
          ),
          const SizedBox(height: 17),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _showIndependentDoctorLearnMore,
              style: OutlinedButton.styleFrom(
                foregroundColor: colors.onPrimary,
                side: BorderSide(color: colors.onPrimary.withOpacity(.65)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text('Learn More'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _comingSoonFeature(
      IconData icon, String label, Color foregroundColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: foregroundColor.withOpacity(.12),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: foregroundColor.withOpacity(.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: foregroundColor, size: 15),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: foregroundColor,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  void _showIndependentDoctorLearnMore() {
    final colors = Theme.of(context).colorScheme;

    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 26),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.outline.withOpacity(.65),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Icon(Icons.medical_services_rounded,
                      color: colors.primary, size: 28),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Independent Doctor Booking',
                        style: AppTextStyles.h2),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'A new way to connect with doctors directly is coming to STAT.',
                style: AppTextStyles.bodyMuted,
              ),
              const SizedBox(height: 18),
              _learnMoreBullet(
                Icons.person_add_alt_1_rounded,
                'Discover independent doctors and specialists.',
              ),
              _learnMoreBullet(
                Icons.location_city_rounded,
                'See the hospitals and clinics where each doctor visits.',
              ),
              _learnMoreBullet(
                Icons.schedule_rounded,
                'Check visiting days, timings and available appointment slots.',
              ),
              _learnMoreBullet(
                Icons.currency_rupee_rounded,
                'View consultation fees before requesting a booking.',
              ),
              _learnMoreBullet(
                Icons.verified_user_outlined,
                'Pay a small STAT booking fee when the service launches.',
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: colors.primary.withOpacity(.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Independent Doctor Booking is under development. Registration and appointment booking are not available yet.',
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 12,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _learnMoreBullet(IconData icon, String text) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: colors.primary),
          const SizedBox(width: 11),
          Expanded(child: Text(text, style: AppTextStyles.body)),
        ],
      ),
    );
  }

  // -----------------------------------------------------------------
  // Overview
  // -----------------------------------------------------------------
  Widget _overview(Map<String, dynamic> patient, String name,
      AsyncValue<List<AppointmentModel>> apptAsync) {
    if (_isLabOnly(patient)) {
      return _labOnlyOverview(patient, name);
    }

    final upcoming = apptAsync.valueOrNull == null
        ? null
        : _nextUpcoming(apptAsync.valueOrNull!);
    final totalAppointments = apptAsync.valueOrNull?.length;
    final allergies = _asStringList(patient['allergies']);
    final conditions = _asStringList(patient['chronicConditions']);
    final labOrders = ref.watch(patientLabOrdersProvider).valueOrNull ??
        const <LabOrderModel>[];
    final activeLabCount = labOrders
        .where((o) =>
            o.status != LabOrderStatus.delivered &&
            o.status != LabOrderStatus.cancelled &&
            o.status != LabOrderStatus.noShow)
        .length;
    final readyCount =
        labOrders.where((o) => o.status == LabOrderStatus.ready).length;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Good ${_greeting()},', style: AppTextStyles.bodyMuted),
      const SizedBox(height: 4),
      Text(name, style: AppTextStyles.h1),
      const SizedBox(height: 5),
      Text('Here is your personal health overview.',
          style: AppTextStyles.bodyMuted),
           const SizedBox(height: 20),
      _providerAvailabilityBanner(patient),
      const SizedBox(height: 12),
      _bookBanner(patient),
      const SizedBox(height: 22),
      _heroCard(),
      SponsoredOffersCarousel(
        flow: 'dashboard',
        patientUid: patient['authUid'] as String?,
	patient: patient,
      ),
       const SizedBox(height: 22),
         
      Row(children: [
        Expanded(
            child: StatCard(
                label: 'Appointments',
                value: totalAppointments?.toString() ?? '—',
                icon: Icons.event_available_rounded,
                accent: AppColors.patientAccent)),
        const SizedBox(width: 10),
        Expanded(
            child: StatCard(
                label: 'Lab reports',
                value: activeLabCount.toString(),
                icon: Icons.science_rounded,
                accent: AppColors.info)),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
            child: StatCard(
                label: 'Billed',
                value: (() {
                  final lines =
                      ref.watch(patientBillingProvider).valueOrNull ??
                          const <AppointmentModel>[];
                  if (lines.isEmpty) return '—';
                  final total = lines.fold<double>(
                      0, (s, a) => s + (a.consultationFees ?? 0));
                  return _money(total);
                })(),
                icon: Icons.receipt_long_rounded,
                accent: AppColors.success)),
        const SizedBox(width: 10),
        Expanded(
            child: StatCard(
                label: 'Blood group',
                value: (patient['bloodGroup'] ?? '—').toString(),
                icon: Icons.bloodtype_rounded,
                accent: AppColors.error)),
      ]),

      if (readyCount > 0) ...[
        const SizedBox(height: 14),
        GlassCard(
          borderColor: AppColors.success.withOpacity(.5),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _selectedTabLabel = 'Lab reports'),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.success.withOpacity(.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.description_rounded,
                      color: AppColors.success, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$readyCount lab report${readyCount == 1 ? '' : 's'} ready',
                        style: AppTextStyles.body,
                      ),
                      const SizedBox(height: 2),
                      Text('Tap to view and download',
                          style: AppTextStyles.caption),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: AppColors.textMuted),
              ]),
            ),
          ),
        ),
      ],

      const SizedBox(height: 24),
      const SectionHeader(title: 'Upcoming visit'),
      const SizedBox(height: 10),
      if (apptAsync.isLoading)
        const Center(
            child: Padding(
                padding: EdgeInsets.all(18),
                child: CircularProgressIndicator()))
      else if (apptAsync.hasError)
        _inlineError('Could not load appointments.')
      else if (upcoming == null)
        _emptyCard(Icons.event_available_rounded, 'No upcoming appointments',
            'Your upcoming visits will appear here.')
      else
        _slotStatusCard(upcoming, patient),
      const SizedBox(height: 22),
      const SectionHeader(title: 'Health alerts'),
      const SizedBox(height: 10),
      _healthFact(
          'Allergies',
          allergies.isEmpty ? 'None recorded' : allergies.join(', '),
          Icons.warning_amber_rounded,
          allergies.isEmpty ? AppColors.success : AppColors.warning),
      const SizedBox(height: 9),
      _healthFact(
          'Chronic conditions',
          conditions.isEmpty ? 'None recorded' : conditions.join(', '),
          Icons.monitor_heart_rounded,
          AppColors.info),
      const SizedBox(height: 22),
      const SectionHeader(title: 'Recent activity'),
      const SizedBox(height: 10),
      _recentActivity(apptAsync),
    ]);
  }

  Widget _labOnlyOverview(Map<String, dynamic> patient, String name) {
    final labOrders = ref.watch(patientLabOrdersProvider).valueOrNull ??
        const <LabOrderModel>[];
    final readyCount =
        labOrders.where((o) => o.status == LabOrderStatus.ready).length;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Welcome,', style: AppTextStyles.bodyMuted),
      const SizedBox(height: 4),
      Text(name, style: AppTextStyles.h1),
      const SizedBox(height: 6),
      Text('Your lab reports appear here.',
          style: AppTextStyles.bodyMuted),
      const SizedBox(height: 20),
      _providerAvailabilityBanner(patient),
      const SizedBox(height: 12),
      _heroCard(),
      
      SponsoredOffersCarousel(
        flow: 'dashboard',
        patientUid: patient['authUid'] as String?,
         patient: patient,
      ),
      const SizedBox(height: 22),
      Row(children: [
        Expanded(
            child: StatCard(
                label: 'Lab reports',
                value: labOrders.length.toString(),
                icon: Icons.science_rounded,
                accent: AppColors.info)),
        const SizedBox(width: 10),
        Expanded(
            child: StatCard(
                label: 'Ready',
                value: readyCount.toString(),
                icon: Icons.description_rounded,
                accent: AppColors.success)),
      ]),
      const SizedBox(height: 24),
      _infoBanner(
        'Have you visited a clinic? Once your clinic adds your medical '
        'history, appointments, and prescriptions will appear here too.',
        AppColors.info,
        Icons.info_outline_rounded,
      ),
    ]);
  }



  // -----------------------------------------------------------------
  // Book appointment
  // -----------------------------------------------------------------
  

  Widget _pendingRequestTile(AppointmentRequestModel r) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          const Icon(Icons.hourglass_top_rounded,
              size: 18, color: AppColors.warning),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.reason.isEmpty ? 'Appointment request' : r.reason,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body),
                const SizedBox(height: 2),
                Text('Requested ${_dateLabel(r.requestedAt ?? DateTime.now())}',
                    style: AppTextStyles.caption),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _cancelRequest(r),
            child: const Text('Cancel'),
          ),
        ]),
      );

  Future<void> _showBookAppointmentSheet(Map<String, dynamic> patient) async {
    if (!await _checkProviderBeforeRequest(patient)) return;

    final reasonCtrl = TextEditingController();
    String timeOfDay = 'any';

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 22, 20, MediaQuery.of(context).viewInsets.bottom + 22),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Request appointment', style: AppTextStyles.h3),
                const SizedBox(height: 6),
                Text(
                  'The receptionist will assign a doctor, date, and time. '
                  'You will see the details here once confirmed.',
                  style: AppTextStyles.bodyMuted,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reasonCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Reason for visit',
                      hintText: 'e.g. Persistent headache for 3 days'),
                ),
                const SizedBox(height: 14),
                Text('Preferred time of day', style: AppTextStyles.caption),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ['any', 'morning', 'afternoon', 'evening']
                      .map((v) => ChoiceChip(
                            label: Text(v[0].toUpperCase() + v.substring(1)),
                            selected: timeOfDay == v,
                            onSelected: (_) =>
                                setSheetState(() => timeOfDay = v),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(
                      child: OutlinedButton(
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const Text('Cancel'))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: ElevatedButton(
                          onPressed: () => Navigator.pop(sheetContext, true),
                          child: const Text('Send request'))),
                ]),
              ],
            ),
          ),
        ),
      ),
    );

    if (result != true) {
      reasonCtrl.dispose();
      return;
    }
    if (reasonCtrl.text.trim().isEmpty) {
      reasonCtrl.dispose();
      _toast('Please describe the reason for your visit.', AppColors.error);
      return;
    }

    if (!await _checkProviderBeforeRequest(patient)) {
      reasonCtrl.dispose();
      return;
    }

    try {
      await ref.read(appointmentRequestServiceProvider).createRequest(
            patientDocId: patient['patientDocId'] as String,
            patientId: '${patient['patientId'] ?? ''}',
            patientName: '${patient['fullName'] ?? 'Patient'}',
            patientPhone: '${patient['phone'] ?? ''}',
            clinicId: '${patient['clinicId'] ?? ''}',
            reason: reasonCtrl.text.trim(),
            preferredTimeOfDay: timeOfDay == 'any' ? null : timeOfDay,
          );
      if (mounted) _toast('Request sent to the clinic.', AppColors.success);
    } catch (e) {
      if (mounted) _toast('Could not send request: $e', AppColors.error);
    } finally {
      reasonCtrl.dispose();
    }
  }

  Future<void> _cancelRequest(AppointmentRequestModel r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Cancel request', style: AppTextStyles.h3),
        content:
            const Text('Do you want to withdraw this appointment request?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Keep')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.error,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(dctx, true),
            child: const Text('Withdraw'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref
          .read(appointmentRequestServiceProvider)
          .cancelRequest(r.docId);
      if (mounted) _toast('Request withdrawn.', AppColors.success);
    } catch (e) {
      if (mounted) _toast('Could not cancel: $e', AppColors.error);
    }
  }

  Future<void> _showReAppointmentSheet(
      Map<String, dynamic> patient, AppointmentModel previous) async {
    if (!await _checkProviderBeforeRequest(patient)) return;

    final reasonCtrl = TextEditingController(
        text: previous.chiefComplaint ?? 'Follow-up for previous visit');

    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 22, 20, MediaQuery.of(sheetContext).viewInsets.bottom + 22),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Request re-appointment', style: AppTextStyles.h3),
          const SizedBox(height: 10),
          TextField(
              controller: reasonCtrl,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Reason')),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
                child: OutlinedButton(
                    onPressed: () => Navigator.pop(sheetContext, false),
                    child: const Text('Cancel'))),
            const SizedBox(width: 10),
            Expanded(
                child: ElevatedButton(
                    onPressed: () => Navigator.pop(sheetContext, true),
                    child: const Text('Send request'))),
          ]),
        ]),
      ),
    );

    if (result != true) {
      reasonCtrl.dispose();
      return;
    }
    if (!await _checkProviderBeforeRequest(patient)) {
      reasonCtrl.dispose();
      return;
    }

    try {
      await ref.read(appointmentRequestServiceProvider).createRequest(
            patientDocId: patient['patientDocId'] as String,
            patientId: '${patient['patientId'] ?? ''}',
            patientName: '${patient['fullName'] ?? 'Patient'}',
            patientPhone: '${patient['phone'] ?? ''}',
            clinicId: '${patient['clinicId'] ?? ''}',
            reason: reasonCtrl.text.trim(),
            kind: 're_appointment',
          );
      if (mounted) _toast('Re-appointment request sent.', AppColors.success);
    } catch (e) {
      if (mounted) _toast('Could not send: $e', AppColors.error);
    } finally {
      reasonCtrl.dispose();
    }
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'morning';
    if (hour < 17) return 'afternoon';
    return 'evening';
  }


Widget _bookBanner(Map<String, dynamic> patient) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final clinicId = _providerId(patient);
  final providerStatus = clinicId.isEmpty
      ? null
      : ref.watch(patientLinkedProviderStatusProvider(clinicId));
  final providerActive = providerStatus?.valueOrNull == true;

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: isDark
              ? AppColors.primaryGradient
              : AppColors.bannerGradient,
          borderRadius: BorderRadius.circular(20),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // PART 1: DOCTOR IMAGE
            SizedBox(
              height: 155,
              width: double.infinity,
              child: Image.asset(
                'assets/images/doctor_banner.png',
                fit: BoxFit.cover,
                alignment: Alignment.center,
                errorBuilder: (_, __, ___) =>
                    const SizedBox.shrink(),
              ),
            ),

            // PART 2: TEXT AND APPOINTMENT BUTTON
            Container(
              width: double.infinity,
              color: isDark
                  ? const Color(0xFF18364F)
                  : const Color(0xFFF4F8FC),
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Book An Appointment',
                    style: TextStyle(
                      color: isDark
                          ? Colors.white
                          : const Color(0xFF17324D),
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Book an online or walk-in appointment with your clinic.',
                    style: TextStyle(
                      color: isDark
                          ? Colors.white70
                          : const Color(0xFF526779),
                      height: 1.35,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: providerActive
                          ? () => _showBookAppointmentSheet(patient)
                          : null,
                      icon: const Icon(
                        Icons.calendar_month_rounded,
                        size: 18,
                      ),
                      label: Text(
                        providerActive
                            ? 'Click here for appointment'
                            : 'Appointments unavailable',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.primary,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 13,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        minimumSize: const Size(
                          double.infinity,
                          46,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),

      // Pending requests below the banner
      _pendingRequestsSection(),
    ],
  );
}

Widget _pendingRequestsSection() {
  final reqAsync = ref.watch(patientRequestsProvider);

  return reqAsync.maybeWhen(
    data: (reqs) {
      final open = reqs
          .where((r) => r.status == AppointmentRequestStatus.pending)
          .toList();
      if (open.isEmpty) return const SizedBox.shrink();

      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pending requests',
              style: AppTextStyles.caption.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            ...open.map(_pendingRequestTile),
          ],
        ),
      );
    },
    orElse: () => const SizedBox.shrink(),
  );
}

  Widget _heroCard() => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF00BFA6), Color(0xFF00796B)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
                color: AppColors.primary.withOpacity(.18),
                blurRadius: 24,
                offset: const Offset(0, 9))
          ],
        ),
        child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.favorite_rounded, color: Colors.white, size: 23),
              SizedBox(height: 14),
              Text('Your health, all in one place',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w700)),
              SizedBox(height: 7),
              Text(
                  'Manage appointments, keep your medical documents close, and stay up to date with your care.',
                  style: TextStyle(color: Colors.white70, height: 1.4)),
            ]),
      );

  AppointmentModel? _nextUpcoming(List<AppointmentModel> list) {
    final now = DateTime.now();
    final floor = now.subtract(const Duration(hours: 12));

    final active = list.where((a) {
      if (a.status == AppointmentStatus.completed ||
          a.status == AppointmentStatus.cancelled ||
          a.status == AppointmentStatus.noShow ||
          a.status == AppointmentStatus.declined ||
          a.status == AppointmentStatus.onHold) {
        return false;
      }
      return a.slot.isAfter(floor);
    }).toList()
      ..sort((a, b) => a.slot.compareTo(b.slot));

    return active.isEmpty ? null : active.first;
  }

  Widget _appointments(
    AsyncValue<List<AppointmentModel>> async, {
    Map<String, dynamic>? patient,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
         const SizedBox(height: 18),
         Text('Your scheduled and previous visits.',
            style: AppTextStyles.bodyMuted),
          async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _inlineError('Unable to load appointments: $e'),
            data: (items) {
              if (items.isEmpty) {
                return _emptyCard(
                    Icons.event_busy_rounded,
                    'No appointments yet',
                    'Appointments booked with your clinic will appear here.');
              }
              final sorted = [...items]
                ..sort((a, b) => b.slot.compareTo(a.slot));
              return Column(
                  children: sorted
                      .map((a) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _appointmentCard(
                              a,
                              patient: patient,
                              onTap: () => _openAppointmentDetail(a),
                            ),
                          ))
                      .toList());
            },
          ),
        ],
      );

  void _openAppointmentDetail(AppointmentModel a) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _AppointmentDetailScreen(appointment: a),
      ),
    );
  }

  Widget _queue(AsyncValue<List<AppointmentModel>> async) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Queue details appear when the clinic checks you in.',
              style: AppTextStyles.bodyMuted),
          const SizedBox(height: 18),
          async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _inlineError('Unable to load queue: $e'),
            data: (items) {
              final active = items
                  .where((a) =>
                      a.status == AppointmentStatus.booked ||
                      a.status == AppointmentStatus.awaitingConfirmation ||
                      a.status == AppointmentStatus.confirmed ||
                      a.status == AppointmentStatus.checkedIn ||
                      a.status == AppointmentStatus.inConsult)
                  .toList()
                ..sort((a, b) => a.slot.compareTo(b.slot));
              if (active.isEmpty) {
                return _emptyCard(
                    Icons.people_alt_rounded,
                    'You are not in the queue',
                    'After the clinic checks you in, your active visit status will show here.');
              }
              return Column(
                  children: active
                      .map((a) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _queueCard(a),
                          ))
                      .toList());
            },
          ),
        ],
      );

  Widget _queueCard(AppointmentModel appt) {
    final queueAsync = ref.watch(doctorQueueProvider(appt.doctorDocId));

    return GlassCard(
      borderColor: appt.status == AppointmentStatus.inConsult
          ? AppColors.accent
          : AppColors.info.withOpacity(.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.confirmation_number_rounded,
                color: AppColors.patientAccent),
            const SizedBox(width: 9),
            Expanded(
                child: Text(
                    appt.tokenNumber > 0 ? appt.tokenLabel : 'Pending token',
                    style: AppTextStyles.h3)),
            _statusChip(appt),
          ]),
          const SizedBox(height: 10),
          Text(appt.doctorName, style: AppTextStyles.body),
          Text(DateFormat('dd MMM, hh:mm a').format(appt.slot),
              style: AppTextStyles.bodyMuted),
          const SizedBox(height: 12),
          queueAsync.when(
            loading: () => _infoBanner('Fetching queue position…',
                AppColors.info, Icons.hourglass_top_rounded),
            error: (_, __) => const SizedBox.shrink(),
            data: (queue) {
              final idx = queue.indexWhere((q) => q.docId == appt.docId);
              if (idx < 0) {
                return _infoBanner(
                    appt.status == AppointmentStatus.inConsult
                        ? 'It is your turn. Please proceed to the doctor.'
                        : 'You are checked in. Please watch for your token.',
                    AppColors.info,
                    Icons.notifications_active_rounded);
              }
              final position = idx + 1;
              final ahead = idx;

              if (appt.status == AppointmentStatus.inConsult) {
                return _infoBanner(
                    'It is your turn. Please proceed to the doctor.',
                    AppColors.accent,
                    Icons.campaign_rounded);
              }

              return _infoBanner(
                ahead == 0
                    ? "You're next. Please be ready."
                    : "You're #$position in the queue — $ahead ahead of you.",
                AppColors.info,
                Icons.people_alt_rounded,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _slotStatusCard(AppointmentModel appt, Map<String, dynamic> patient) {
    if (appt.slotKey == null || appt.doctorDocId.isEmpty) {
      return _appointmentCard(appt, compact: true, patient: patient);
    }

    final compositeKey = '${appt.doctorDocId}|${appt.slotKey}';
    final queueAsync = ref.watch(slotQueueProvider(compositeKey));

    return queueAsync.when(
      loading: () => _appointmentCard(appt, compact: true, patient: patient),
      error: (_, __) => _appointmentCard(appt, compact: true, patient: patient),
      data: (queue) {
        final total = queue.length;
        final myIndex = queue.indexWhere((q) => q.docId == appt.docId);
        final myPosition = myIndex >= 0 ? myIndex + 1 : null;

        AppointmentModel? present;
        for (final q in queue) {
          if (q.status == AppointmentStatus.inConsult) {
            present = q;
            break;
          }
        }
        present ??= queue
            .where((q) => q.status == AppointmentStatus.checkedIn)
            .fold<AppointmentModel?>(null, (best, q) {
          if (best == null) return q;
          final bt = best.checkedInAt ?? best.slot;
          final qt = q.checkedInAt ?? q.slot;
          return qt.isBefore(bt) ? q : best;
        });
        final presentLabel = present?.tokenLabel ?? '—';

        final checkedInCount = queue
            .where((q) =>
                q.status == AppointmentStatus.checkedIn ||
                q.status == AppointmentStatus.inConsult)
            .length;

        const avgMinutes = 15;
        final (slotStart, _) = AppointmentModel.slotWindow(
          appt.slot,
          appt.slotPeriod ?? 'morning',
        );
        final estimated = myPosition != null
            ? slotStart.add(Duration(minutes: (myPosition - 1) * avgMinutes))
            : null;

        final canCancel = appt.status == AppointmentStatus.booked ||
            appt.status == AppointmentStatus.awaitingConfirmation ||
            appt.status == AppointmentStatus.confirmed ||
            appt.status == AppointmentStatus.onHold;

        return GlassCard(
          borderColor: appt.status == AppointmentStatus.inConsult
              ? AppColors.accent
              : (appt.status == AppointmentStatus.checkedIn
                  ? AppColors.info
                  : AppColors.success.withOpacity(.4)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.patientAccent.withOpacity(.13),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(appt.tokenLabel,
                      style: AppTextStyles.caption
                          .copyWith(color: AppColors.patientAccent)),
                ),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(appt.doctorName, style: AppTextStyles.h3)),
                _statusChip(appt),
              ]),
              const SizedBox(height: 6),
              Text(
                '${_periodLabel(appt.slotPeriod)} • '
                '${DateFormat('EEE, dd MMM yyyy').format(appt.slot)}',
                style: AppTextStyles.bodyMuted,
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                    child: _metricTile(
                        'In this slot', '$total', Icons.people_alt_rounded)),
                const SizedBox(width: 8),
                Expanded(
                    child: _metricTile('Your number', appt.tokenLabel,
                        Icons.confirmation_number_rounded)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: _metricTile('With doctor now', presentLabel,
                        Icons.meeting_room_rounded)),
                const SizedBox(width: 8),
                Expanded(
                    child: _metricTile('Checked in', '$checkedInCount',
                        Icons.how_to_reg_rounded)),
              ]),
              if (estimated != null) ...[
                const SizedBox(height: 8),
                _metricTile(
                  'Estimated check-in',
                  DateFormat('hh:mm a').format(estimated),
                  Icons.schedule_rounded,
                ),
              ],
              const SizedBox(height: 12),
              _infoBanner(
                _statusMessage(appt, myIndex, myPosition),
                appt.status == AppointmentStatus.inConsult
                    ? AppColors.accent
                    : (appt.status == AppointmentStatus.checkedIn
                        ? AppColors.info
                        : AppColors.success),
                appt.status == AppointmentStatus.inConsult
                    ? Icons.campaign_rounded
                    : (appt.status == AppointmentStatus.checkedIn
                        ? Icons.how_to_reg_rounded
                        : Icons.check_circle_outline_rounded),
              ),
              if (canCancel) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _cancelAppointment(appt),
                    icon: const Icon(Icons.cancel_outlined, size: 18),
                    label: const Text('Cancel appointment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  String _statusMessage(
      AppointmentModel appt, int indexInQueue, int? position) {
    switch (appt.status) {
      case AppointmentStatus.inConsult:
        return "It's your turn now. Please proceed to the doctor.";
      case AppointmentStatus.checkedIn:
        if (indexInQueue == 0) return "You're next. Please be ready.";
        if (position != null) {
          return "You're #$position in the queue — ${indexInQueue} ahead of you.";
        }
        return 'You are checked in. Watch the queue for your turn.';
      case AppointmentStatus.awaitingConfirmation:
        return 'The clinic has asked you to confirm this visit.';
      case AppointmentStatus.confirmed:
        return 'Visit confirmed. Please arrive about 10 minutes early.';
      case AppointmentStatus.onHold:
        return 'This appointment is temporarily on hold. The clinic will be in touch.';
      case AppointmentStatus.booked:
        return 'Your appointment is booked. Arrive 10 minutes early.';
      default:
        return '';
    }
  }

  Widget _metricTile(String label, String value, IconData icon) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 15, color: AppColors.textMuted),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(label,
                      style: AppTextStyles.caption
                          .copyWith(color: AppColors.textMuted))),
            ]),
            const SizedBox(height: 6),
            Text(value, style: AppTextStyles.h3),
          ],
        ),
      );

  String _periodLabel(String? period) {
    switch (period) {
      case 'morning':
        return 'Morning (9:00 – 12:00)';
      case 'afternoon':
        return 'Afternoon (13:00 – 16:00)';
      case 'evening':
        return 'Evening (17:00 – 20:00)';
      default:
        return 'Scheduled';
    }
  }

  Widget _appointmentCard(
    AppointmentModel appt, {
    bool compact = false,
    Map<String, dynamic>? patient,
    VoidCallback? onTap,
  }) {
    final providerActive = patient != null &&
        ref
                .watch(patientLinkedProviderStatusProvider(
                    _providerId(patient)))
                .valueOrNull ==
            true;
    final needsConfirmation =
        appt.status == AppointmentStatus.awaitingConfirmation ||
            (appt.confirmationRequested &&
                appt.status == AppointmentStatus.booked);
    final canCancel = appt.status == AppointmentStatus.booked ||
        appt.status == AppointmentStatus.awaitingConfirmation ||
        appt.status == AppointmentStatus.confirmed ||
        appt.status == AppointmentStatus.onHold;

   final _isDark = Theme.of(context).brightness == Brightness.dark;
return Container(
  margin: const EdgeInsets.only(bottom: 12),
  decoration: BoxDecoration(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(
      color: needsConfirmation
          ? AppColors.warning
          : Theme.of(context).colorScheme.outline,
    ),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withOpacity(_isDark ? 0.28 : 0.04),
        blurRadius: 12,
        offset: const Offset(0, 4),
      ),
    ],
  ),
  child: InkWell(
    borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                        color: AppColors.patientAccent.withOpacity(.13),
                        borderRadius: BorderRadius.circular(8)),
                    child: Text(
                        appt.tokenNumber > 0 ? appt.tokenLabel : 'Pending token',
                        style: AppTextStyles.caption
                            .copyWith(color: AppColors.patientAccent))),
                const Spacer(),
                _statusChip(appt),
              ]),
              const SizedBox(height: 13),
              Text(appt.doctorName, style: AppTextStyles.h3),
              const SizedBox(height: 5),
              Text(DateFormat('EEE, dd MMM yyyy • hh:mm a').format(appt.slot),
                  style: AppTextStyles.bodyMuted),
              if (appt.chiefComplaint != null &&
                  appt.chiefComplaint!.trim().isNotEmpty) ...[
                const SizedBox(height: 7),
                Text('Reason: ${appt.chiefComplaint}',
                    style: AppTextStyles.caption),
              ],
              if (onTap != null) ...[
                const SizedBox(height: 10),
                Row(children: [
                  const Icon(Icons.description_outlined,
                      size: 15, color: AppColors.textMuted),
                  const SizedBox(width: 6),
                  Text('Tap to view details',
                      style: AppTextStyles.caption
                          .copyWith(color: AppColors.textMuted)),
                  const Spacer(),
                  const Icon(Icons.chevron_right_rounded,
                      size: 18, color: AppColors.textMuted),
                ]),
              ],
              if (needsConfirmation) ...[
                const SizedBox(height: 14),
                _infoBanner('The clinic needs you to confirm this visit.',
                    AppColors.warning, Icons.notifications_active_rounded),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: ElevatedButton.icon(
                    onPressed: () => _confirmAppointment(appt),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Confirm'),
                    style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.success,
                        foregroundColor: Colors.white),
                  )),
                  const SizedBox(width: 9),
                  Expanded(
                      child: OutlinedButton.icon(
                    onPressed: () => _declineAppointment(appt),
                    icon: const Icon(Icons.close_rounded, size: 18),
                    label: const Text("Can't come"),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error)),
                  )),
                ]),
              ] else if (!compact &&
                  appt.status == AppointmentStatus.confirmed) ...[
                const SizedBox(height: 12),
                _infoBanner(
                    'Visit confirmed. Please arrive about 10 minutes early.',
                    AppColors.success,
                    Icons.check_circle_outline_rounded),
              ] else if (appt.status == AppointmentStatus.checkedIn) ...[
                const SizedBox(height: 12),
                _infoBanner(
                    'You are checked in. Watch the queue for your turn.',
                    AppColors.info,
                    Icons.how_to_reg_rounded),
              ] else if (appt.status == AppointmentStatus.inConsult) ...[
                const SizedBox(height: 12),
                _infoBanner('It is your turn now. Please see the doctor.',
                    AppColors.accent, Icons.campaign_rounded),
              ] else if (appt.status == AppointmentStatus.completed &&
                  patient != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: providerActive
                        ? () => _showReAppointmentSheet(patient!, appt)
                        : null,
                    icon: const Icon(Icons.replay_rounded, size: 18),
                    label: const Text('Request re-appointment'),
                  ),
                ),
              ],
              if (canCancel) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _cancelAppointment(appt),
                    icon: const Icon(Icons.cancel_outlined, size: 18),
                    label: const Text('Cancel appointment'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                      side: const BorderSide(color: AppColors.error),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // -----------------------------------------------------------------
  // Lab reports
  // -----------------------------------------------------------------
  Widget _labReports() {
    final async = ref.watch(patientLabOrdersProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Track the tests your doctor ordered and download reports.',
            style: AppTextStyles.bodyMuted),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            _statusFilterChip(null, 'All'),
            const SizedBox(width: 6),
            _statusFilterChip(LabOrderStatus.ordered, 'Ordered'),
            const SizedBox(width: 6),
            _statusFilterChip(LabOrderStatus.processing, 'Processing'),
            const SizedBox(width: 6),
            _statusFilterChip(LabOrderStatus.ready, 'Ready'),
            const SizedBox(width: 6),
            _statusFilterChip(LabOrderStatus.delivered, 'Delivered'),
          ]),
        ),
        const SizedBox(height: 16),
        async.when(
          loading: () => const Center(
              child: Padding(
                  padding: EdgeInsets.all(30),
                  child: CircularProgressIndicator())),
          error: (e, _) => _inlineError('Unable to load lab orders: $e'),
          data: (orders) {
            final filtered = _labFilter == null
                ? orders
                : orders.where((o) => o.status == _labFilter).toList();

            if (filtered.isEmpty) {
              return _emptyCard(
                Icons.science_outlined,
                orders.isEmpty ? 'No lab reports yet' : 'Nothing here',
                orders.isEmpty
                    ? 'When your doctor orders a lab test, or your lab shares a report with your email or phone, it will appear here.'
                    : 'No lab orders match the selected filter.',
              );
            }

            filtered.sort((a, b) {
              int rank(LabOrderModel o) => switch (o.status) {
                    LabOrderStatus.ready => 0,
                    LabOrderStatus.processing => 1,
                    LabOrderStatus.sampleCollected => 2,
                    LabOrderStatus.accepted => 3,
                    LabOrderStatus.ordered => 4,
                    LabOrderStatus.delivered => 5,
                    LabOrderStatus.cancelled => 6,
                    LabOrderStatus.noShow => 7,
                    LabOrderStatus.unknown => 8,
                  };
              final r = rank(a).compareTo(rank(b));
              if (r != 0) return r;
              final at = a.orderedAt ?? DateTime(2000);
              final bt = b.orderedAt ?? DateTime(2000);
              return bt.compareTo(at);
            });

            return Column(
              children: filtered
                  .map((o) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _labReportRow(o),
                      ))
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _statusFilterChip(LabOrderStatus? status, String label) {
    final selected = _labFilter == status;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: AppColors.info,
      backgroundColor: Theme.of(context).colorScheme.surface,
      labelStyle: TextStyle(
        color: selected ? Colors.white : Theme.of(context).colorScheme.onSurface,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        fontSize: 12,
      ),
      side: BorderSide(
          color: selected ? AppColors.info : Theme.of(context).colorScheme.outline),
      onSelected: (_) => setState(() => _labFilter = status),
    );
  }

  Widget _labReportRow(LabOrderModel o) {
    final color = _labStatusColor(o.status);
    final testsSummary = o.tests.isEmpty
        ? 'Lab test'
        : o.tests.map((t) => t.code ?? t.name).join(', ');

    return GlassCard(
      borderColor: color.withOpacity(0.35),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openLabReportDetail(o),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: color.withOpacity(.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    o.status == LabOrderStatus.ready
                        ? Icons.description_rounded
                        : Icons.science_outlined,
                    color: color,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(testsSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body
                              .copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      Text(o.labName, style: AppTextStyles.caption),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: color.withOpacity(.13),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(_labStatusLabel(o.status),
                      style: AppTextStyles.caption.copyWith(color: color)),
                ),
              ]),
              if (o.orderedAt != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Ordered ${DateFormat('EEE, dd MMM yyyy • hh:mm a').format(o.orderedAt!)}',
                  style: AppTextStyles.caption,
                ),
              ],
              if (o.status == LabOrderStatus.ready) ...[
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => _openReport(o),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Download report'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.success,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _openReport(LabOrderModel o) {
    final url = o.reportUrl;
    if (url == null || url.isEmpty) {
      _toast('Report not uploaded yet.', AppColors.error);
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null) {
      _toast('Invalid report URL.', AppColors.error);
      return;
    }
    launchUrl(uri, mode: LaunchMode.externalApplication).catchError((e) {
      if (mounted) _toast('Could not open report: $e', AppColors.error);
      return false;
    });
  }

  void _openLabReportDetail(LabOrderModel o) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _LabReportDetailSheet(order: o),
    );
  }

  Future<void> _cancelAppointment(AppointmentModel appt) async {
    final reasonCtrl = TextEditingController();

    final confirm = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 22, 20, MediaQuery.of(context).viewInsets.bottom + 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Cancel appointment', style: AppTextStyles.h3),
            const SizedBox(height: 6),
            Text(
              'This will release your slot. Please let the clinic know if you can.',
              style: AppTextStyles.bodyMuted,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: reasonCtrl,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: 'Reason (optional)'),
            ),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(sheetContext, false),
                  child: const Text('Keep it'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.error,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.pop(sheetContext, true),
                  child: const Text('Cancel appointment'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );

    if (confirm != true) {
      reasonCtrl.dispose();
      return;
    }

    try {
      await ref.read(appointmentServiceProvider).cancelAppointment(
            appt.docId,
            reason: reasonCtrl.text.trim().isEmpty
                ? null
                : reasonCtrl.text.trim(),
          );
      if (mounted) _toast('Appointment cancelled.', AppColors.success);
      ref.invalidate(patientAppointmentsProvider);
    } catch (e) {
      if (mounted) _toast('Could not cancel: $e', AppColors.error);
    } finally {
      reasonCtrl.dispose();
    }
  }

  Future<void> _confirmAppointment(AppointmentModel appt) async {
    try {
      await ref.read(appointmentServiceProvider).confirmAppointment(appt.docId);
      if (mounted) _toast('Appointment confirmed.', AppColors.success);
      ref.invalidate(patientAppointmentsProvider);
    } catch (e) {
      if (mounted) {
        _toast('Could not confirm appointment: $e', AppColors.error);
      }
    }
  }

  Future<void> _declineAppointment(AppointmentModel appt) async {
    final controller = TextEditingController();
    final shouldSubmit = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 22, 20, MediaQuery.of(sheetContext).viewInsets.bottom + 22),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Decline appointment', style: AppTextStyles.h3),
              const SizedBox(height: 7),
              Text('Let the clinic know why you cannot attend.',
                  style: AppTextStyles.bodyMuted),
              const SizedBox(height: 14),
              TextField(
                  controller: controller,
                  maxLines: 3,
                  decoration:
                      const InputDecoration(hintText: 'Reason (optional)')),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                    child: OutlinedButton(
                        onPressed: () =>
                            Navigator.pop(sheetContext, false),
                        child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(
                    child: ElevatedButton(
                        onPressed: () =>
                            Navigator.pop(sheetContext, true),
                        child: const Text('Submit'))),
              ]),
            ]),
      ),
    );
    if (shouldSubmit != true) return;
    try {
      await ref.read(appointmentServiceProvider).declineAppointment(
          appt.docId,
          reason: controller.text.trim().isEmpty
              ? null
              : controller.text.trim());
      if (mounted) _toast('Appointment response sent.', AppColors.success);
      ref.invalidate(patientAppointmentsProvider);
    } catch (e) {
      if (mounted) _toast('Could not update appointment: $e', AppColors.error);
    } finally {
      controller.dispose();
    }
  }

  // -----------------------------------------------------------------
  // Medical records
  // -----------------------------------------------------------------
  Widget _medicalRecords(Map<String, dynamic> patient) {
    final medications = _asStringList(patient['currentMedications']);
    final allergies = _asStringList(patient['allergies']);
    final conditions = _asStringList(patient['chronicConditions']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      
      const SizedBox(height: 6),
      Text('Health information currently saved in your patient profile.',
          style: AppTextStyles.bodyMuted),
      const SizedBox(height: 18),
      _recordCard('Basic health information', Icons.monitor_heart_rounded, [
        ('Blood group', patient['bloodGroup']),
        ('Date of birth', _formatDob(patient['dob'])),
        ('Gender', patient['gender']),
        ('Activity level', patient['activityLevel']),
      ]),
      const SizedBox(height: 12),
      _listRecordCard('Allergies', Icons.warning_amber_rounded, allergies,
          AppColors.warning),
      const SizedBox(height: 12),
      _listRecordCard('Chronic conditions', Icons.health_and_safety_rounded,
          conditions, AppColors.info),
      const SizedBox(height: 12),
      _listRecordCard('Current medications', Icons.medication_rounded,
          medications, AppColors.patientAccent),
      const SizedBox(height: 12),
      _recordCard('Lifestyle', Icons.directions_walk_rounded, [
        ('Smoking', patient['smoking']),
        ('Alcohol', patient['alcohol']),
        ('Emergency contact', patient['emergencyContactName']),
        ('Emergency phone', patient['emergencyContactPhone']),
      ]),
      const SizedBox(height: 14),
      _infoBanner(
          'This page displays information available in your profile. For corrections to clinical notes or diagnoses, contact your clinic.',
          AppColors.info,
          Icons.info_outline_rounded),
    ]);
  }

  String _formatDob(dynamic value) {
    if (value == null || '$value'.trim().isEmpty) return 'Not recorded';
    final date = DateTime.tryParse('$value');
    return date == null ? '$value' : DateFormat('dd MMM yyyy').format(date);
  }

  List<String> _asStringList(dynamic value) {
    if (value == null) return const [];
    if (value is List) {
      return value
          .map((e) => '$e'.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return value
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return const [];
  }

  Widget _recordCard(
          String title, IconData icon, List<(String, dynamic)> fields) =>
      GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: AppColors.patientAccent),
            const SizedBox(width: 9),
            Text(title, style: AppTextStyles.h3)
          ]),
          const SizedBox(height: 12),
          ...fields.map((f) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                          width: 145,
                          child:
                              Text(f.$1, style: AppTextStyles.bodyMuted)),
                      Expanded(
                          child: Text(
                              f.$2 == null || '${f.$2}'.trim().isEmpty
                                  ? 'Not recorded'
                                  : '${f.$2}',
                              style: AppTextStyles.body)),
                    ]),
              )),
        ]),
      );

  Widget _listRecordCard(
          String title, IconData icon, List<String> values, Color color) =>
      GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: 9),
            Text(title, style: AppTextStyles.h3)
          ]),
          const SizedBox(height: 12),
          if (values.isEmpty)
            Text('No information recorded.', style: AppTextStyles.bodyMuted)
          else
            Wrap(
                spacing: 8,
                runSpacing: 8,
                children: values
                    .map((v) => Chip(
                        label: Text(v),
                        backgroundColor: color.withOpacity(.1),
                        side: BorderSide(color: color.withOpacity(.25))))
                    .toList()),
        ]),
      );

  // -----------------------------------------------------------------
  // Documents
  // -----------------------------------------------------------------
  Widget _documents(Map<String, dynamic> patient) {
    final async = ref.watch(patientDocumentsProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              
              const SizedBox(height: 6),
              Text('Upload and access your reports and files.',
                  style: AppTextStyles.bodyMuted)
            ])),
        ElevatedButton.icon(
            onPressed: () => _uploadDocument(patient),
            icon: const Icon(Icons.upload_file_rounded),
            label: const Text('Upload'))
      ]),
      const SizedBox(height: 18),
      _infoBanner(
          'Files are stored in Firebase Storage; document details are stored in the patientDocuments collection.',
          AppColors.info,
          Icons.lock_outline_rounded),
      const SizedBox(height: 14),
      async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => _inlineError('Unable to load documents: $e'),
        data: (docs) {
          if (docs.isEmpty) {
            return _emptyCard(Icons.folder_open_rounded, 'No documents yet',
                'Use Upload to add a lab report, prescription, referral, or other file.');
          }
          return Column(
              children: docs.map((doc) {
            final d = doc.data();
            final title =
                (d['title'] ?? d['fileName'] ?? 'Document').toString();
            final category = (d['category'] ?? 'Other').toString();
            return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                    child: Row(children: [
                  Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                          color: AppColors.info.withOpacity(.12),
                          borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.description_rounded,
                          color: AppColors.info)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(title,
                            style: AppTextStyles.body
                                .copyWith(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text(
                            '$category • ${_dateLabel(_asDate(d['createdAt']))}',
                            style: AppTextStyles.caption)
                      ])),
                  IconButton(
                      tooltip: 'Open document',
                      onPressed: () => _openDocument(d),
                      icon: const Icon(Icons.open_in_new_rounded)),
                  IconButton(
                      tooltip: 'Download document',
                      onPressed: () => _downloadDocument(d),
                      icon: const Icon(Icons.download_rounded)),
                ])));
          }).toList());
        },
      ),
    ]);
  }

  Future<void> _uploadDocument(Map<String, dynamic> patient) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'doc', 'docx'],
      );
      if (file == null) return;
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.length > 15 * 1024 * 1024) {
        if (mounted) {
          _toast('Please choose a file smaller than 15 MB.', AppColors.error);
        }
        return;
      }
      final titleController =
          TextEditingController(text: file.name.split('.').first);
      final category = await showDialog<String>(
          context: context,
          builder: (dialogContext) {
            String selected = 'Lab report';
            return StatefulBuilder(
                builder: (context, setDialogState) => AlertDialog(
                      title: const Text('Upload document'),
                      content:
                          Column(mainAxisSize: MainAxisSize.min, children: [
                        TextField(
                            controller: titleController,
                            decoration: const InputDecoration(
                                labelText: 'Document title')),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                            value: selected,
                            decoration: const InputDecoration(
                                labelText: 'Category'),
                            items: const [
                              'Lab report',
                              'Prescription',
                              'Referral',
                              'Invoice',
                              'Discharge summary',
                              'Other'
                            ]
                                .map((v) =>
                                    DropdownMenuItem(value: v, child: Text(v)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setDialogState(() => selected = v);
                              }
                            }),
                      ]),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text('Cancel')),
                        ElevatedButton(
                            onPressed: () =>
                                Navigator.pop(dialogContext, selected),
                            child: const Text('Upload'))
                      ],
                    ));
          });
      if (category == null) {
        titleController.dispose();
        return;
      }
      final title = titleController.text.trim().isEmpty
          ? file.name
          : titleController.text.trim();
      titleController.dispose();
      final patientDocId = patient['patientDocId'] as String;
      final docRef =
          FirebaseFirestore.instance.collection('patientDocuments').doc();
      final safeName = file.name.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final storagePath =
          'patients/$patientDocId/documents/${docRef.id}/$safeName';
      final metadata = <String, String>{
        'patientDocId': patientDocId,
        'patientId': '${patient['patientId'] ?? ''}',
        'category': category,
        'title': title,
        'uploadedByUid': FirebaseAuth.instance.currentUser?.uid ?? '',
        'originalFileName': file.name
      };
      final contentType = _contentType(file.extension);
      await FirebaseStorage.instance.ref(storagePath).putData(
          bytes,
          SettableMetadata(
              contentType: contentType, customMetadata: metadata));
      await docRef.set({
        'patientDocId': patientDocId,
        'patientId': patient['patientId'],
        'clinicId': patient['clinicId'],
        'title': title,
        'category': category,
        'storagePath': storagePath,
        'fileName': file.name,
        'contentType': contentType,
        'sizeBytes': bytes.length,
        'uploadedByUid': FirebaseAuth.instance.currentUser?.uid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      ref.invalidate(patientDocumentsProvider);
      if (mounted) _toast('Document uploaded successfully.', AppColors.success);
    } catch (e) {
      if (mounted) _toast('Upload failed: $e', AppColors.error);
    }
  }

  String _contentType(String? extension) {
    switch ((extension ?? '').toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'png':
        return 'image/png';
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      default:
        return 'application/octet-stream';
    }
  }

  Future<String?> _documentUrl(Map<String, dynamic> data) async {
    final path = data['storagePath']?.toString();
    if (path == null || path.isEmpty) return data['downloadUrl']?.toString();
    return FirebaseStorage.instance.ref(path).getDownloadURL();
  }

  Future<void> _openDocument(Map<String, dynamic> data) async {
    try {
      final url = await _documentUrl(data);
      if (url == null ||
          !await launchUrl(Uri.parse(url),
              mode: LaunchMode.externalApplication)) {
        if (mounted) _toast('Could not open this document.', AppColors.error);
      }
    } catch (e) {
      if (mounted) _toast('Could not open document: $e', AppColors.error);
    }
  }

  Future<void> _downloadDocument(Map<String, dynamic> data) async {
    await _openDocument(data);
  }

  // -----------------------------------------------------------------
  // Billing
  // -----------------------------------------------------------------
    Widget _billing(Map<String, dynamic> patient) {
    final consultationAsync = ref.watch(patientBillingProvider);
    final pharmacyAsync = ref.watch(patientPharmacyBillsProvider);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      
      const SizedBox(height: 6),
      Text('Consultation and pharmacy bills.',
          style: AppTextStyles.bodyMuted),
      const SizedBox(height: 18),

      // ── Direct Refill / OTC Order Button ──
      GlassCard(
        borderColor: AppColors.primary.withOpacity(.4),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openRefillOrder(patient),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.autorenew_rounded,
                    color: AppColors.primary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Order your regular medicines',
                        style: AppTextStyles.body
                            .copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      'Quick refill of your current medications, '
                      'or add OTC items and supplements.',
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textMuted),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 24),

      // ── Pharmacy bills (prescriptionOrders) ──
      pharmacyAsync.when(
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: CircularProgressIndicator(),
          ),
        ),
        error: (e, _) => _inlineError('Unable to load pharmacy bills: $e'),
        data: (bills) {
          if (bills.isEmpty) {
            return const SizedBox.shrink();
          }
          final billed = bills
              .where((b) => b.status == PrescriptionOrderStatus.billed)
              .fold<double>(0, (s, b) => s + (b.totalAmount ?? 0));
          final pendingVerify = bills
              .where((b) =>
                  b.status == PrescriptionOrderStatus.paidPendingVerification)
              .length;
          final paid = bills
              .where((b) => b.status == PrescriptionOrderStatus.paid)
              .fold<double>(0, (s, b) => s + (b.totalAmount ?? 0));

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(title: 'Pharmacy bills'),
              const SizedBox(height: 8),
              if (billed > 0 || pendingVerify > 0 || paid > 0)
                GlassCard(
                  borderColor: (billed > 0
                          ? AppColors.warning
                          : AppColors.success)
                      .withOpacity(.4),
                  child: Row(children: [
                    Icon(
                      billed > 0
                          ? Icons.pending_actions_rounded
                          : Icons.check_circle_rounded,
                      color: billed > 0
                          ? AppColors.warning
                          : AppColors.success,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (billed > 0) ...[
                            Text('Amount due',
                                style: AppTextStyles.caption),
                            Text(_money(billed),
                                style: AppTextStyles.h2.copyWith(
                                    color: AppColors.warning)),
                          ] else
                            Text('All pharmacy bills settled',
                                style: AppTextStyles.body
                                    .copyWith(color: AppColors.success)),
                          if (pendingVerify > 0) ...[
                            const SizedBox(height: 4),
                            Text(
                              '$pendingVerify awaiting chemist verification',
                              style: AppTextStyles.caption,
                            ),
                          ],
                          if (paid > 0) ...[
                            const SizedBox(height: 4),
                            Text('${_money(paid)} paid',
                                style: AppTextStyles.caption),
                          ],
                        ],
                      ),
                    ),
                  ]),
                ),
              const SizedBox(height: 10),
              ...bills.map(_pharmacyBillRow),
              const SizedBox(height: 24),
            ],
          );
        },
      ),

      // ── Consultation fees ──
      const SectionHeader(title: 'Consultation fees'),
      const SizedBox(height: 8),
      consultationAsync.when(
        loading: () => const Center(
          child: Padding(
            padding: EdgeInsets.all(30),
            child: CircularProgressIndicator(),
          ),
        ),
        error: (e, _) => _inlineError('Unable to load billing: $e'),
        data: (lines) {
          if (lines.isEmpty) {
            return _emptyCard(
              Icons.receipt_long_rounded,
              'No consultation fees',
              'Consultation fees your doctor sets will appear here.',
            );
          }

          final billed = lines.fold<double>(
              0, (s, a) => s + (a.consultationFees ?? 0));
          final paid = lines
              .where((a) => a.paymentStatus == PaymentStatus.paid)
              .fold<double>(0, (s, a) => s + (a.consultationFees ?? 0));
          final due = lines
              .where((a) => a.paymentStatus == PaymentStatus.unpaid)
              .fold<double>(0, (s, a) => s + (a.consultationFees ?? 0));
          final waived = lines
              .where((a) => a.paymentStatus == PaymentStatus.waived)
              .fold<double>(0, (s, a) => s + (a.consultationFees ?? 0));

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _billingTotalsCard(
                billed: billed,
                paid: paid,
                due: due,
                waived: waived,
                count: lines.length,
              ),
              const SizedBox(height: 10),
              ...lines.map(_billingRow),
            ],
          );
        },
      ),
    ]);
  }

  void _openRefillOrder(Map<String, dynamic> patient) {
    final rawMeds = patient['currentMedications'];
    if (rawMeds is! List || rawMeds.isEmpty) {
      _toast(
        'You have no regular medicines saved. '
        'You can still add OTC items inside the order screen.',
        AppColors.info,
      );
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const PrescriptionOrderScreen(
          appointment: null,
          consultation: null,
        ),
      ),
    );
  }

  Widget _pharmacyBillRow(PrescriptionOrderModel b) {
     final color = switch (b.status) {
      PrescriptionOrderStatus.billed => AppColors.warning,
      PrescriptionOrderStatus.paidPendingVerification => AppColors.info,
      PrescriptionOrderStatus.paid => AppColors.success,
      PrescriptionOrderStatus.preparing => AppColors.info,
      PrescriptionOrderStatus.outForDelivery => AppColors.info,
      PrescriptionOrderStatus.delivered => AppColors.success,
      _ => AppColors.textMuted,
    };
    final label = switch (b.status) {
      PrescriptionOrderStatus.billed => 'Pay now',
      PrescriptionOrderStatus.paidPendingVerification => 'Verifying',
      PrescriptionOrderStatus.paid => 'Paid',
      PrescriptionOrderStatus.preparing => 'Preparing',
      PrescriptionOrderStatus.outForDelivery => 'Out for delivery',
      PrescriptionOrderStatus.delivered => 'Delivered',
      _ => '',
    };
    final canPay = b.status == PrescriptionOrderStatus.billed;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        borderColor: color.withOpacity(.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(Icons.local_pharmacy_rounded,
                    color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.chemistName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body
                            .copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text('#${b.orderNumber} · '
                        '${DateFormat('dd MMM, hh:mm a').format(b.placedAt)}',
                        style: AppTextStyles.caption),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_money(b.totalAmount),
                      style: AppTextStyles.body
                          .copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withOpacity(.13),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(label,
                        style:
                            AppTextStyles.caption.copyWith(color: color)),
                  ),
                ],
              ),
            ]),

            if (b.status != PrescriptionOrderStatus.billed) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PatientOrderTrackingScreen(
                        orderId: b.docId,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.receipt_long_rounded, size: 16),
                  label: const Text('Track order'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.info,
                    side: const BorderSide(color: AppColors.info),
                    minimumSize: const Size.fromHeight(40),
                  ),
                ),
              ),
            ],
            if (canPay) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _openPayPharmacyBill(context, b),
                  icon: const Icon(Icons.payments_rounded, size: 16),
                  label: Text(
                      'Pay ₹${b.totalAmount?.toStringAsFixed(0) ?? '—'}'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(44),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

    Future<void> _openPayPharmacyBill(
      BuildContext context, PrescriptionOrderModel order) async {
    if (!mounted) return;

    final db = FirebaseFirestore.instance;

    ChemistModel? chemist;
    try {
      final snap =
          await db.collection('chemists').doc(order.chemistDocId).get();
      if (snap.exists) {
        chemist = ChemistModel.fromMap(snap.id, snap.data()!);
      }
    } catch (_) {}
    if (!mounted) return;

    if (chemist == null) {
      _toast('Chemist details not found.', AppColors.error);
      return;
    }

    final upiUri = chemist.upiPaymentUri(
      amount: order.totalAmount ?? 0,
      orderNumber: order.orderNumber,
    );

    if (!context.mounted) return;

    final utr = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _UpiPaymentDialog(
        chemist: chemist!,
        order: order,
        upiUri: upiUri,
      ),
    );

    if (!mounted) return;
    if (utr == null || utr.length < 6) return;

    try {
      await ref
          .read(chemistServiceProvider)
          .submitUpiReference(orderId: order.docId, utr: utr);
      if (!mounted) return;
      _toast('Payment submitted. Chemist will verify shortly.',
          AppColors.success);
    } catch (e) {
      if (!mounted) return;
      _toast('Could not submit payment: $e', AppColors.error);
    }
  }


  Widget _billingTotalsCard({
    required double billed,
    required double paid,
    required double due,
    required double waived,
    required int count,
  }) {
    final settled = due == 0;
    return GlassCard(
      borderColor:
          (settled ? AppColors.success : AppColors.warning).withOpacity(.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.success.withOpacity(.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.receipt_long_rounded,
                  color: AppColors.success, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total billed', style: AppTextStyles.caption),
                  const SizedBox(height: 2),
                  Text(_money(billed), style: AppTextStyles.h1),
                ],
              ),
            ),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: (settled ? AppColors.success : AppColors.warning)
                    .withOpacity(.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                settled ? 'Settled' : 'Due ${_money(due)}',
                style: AppTextStyles.caption.copyWith(
                    color: settled ? AppColors.success : AppColors.warning,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: _billingMini(
                    'Paid', _money(paid), AppColors.success)),
            const SizedBox(width: 8),
            Expanded(
                child: _billingMini(
                    'Due', _money(due), AppColors.warning)),
            if (waived > 0) ...[
              const SizedBox(width: 8),
              Expanded(
                  child: _billingMini(
                      'Waived', _money(waived), AppColors.info)),
            ],
          ]),
          const SizedBox(height: 10),
          Text(
            '$count consultation${count == 1 ? '' : 's'} billed',
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }

  Widget _billingMini(String label, String amount, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(.10),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: AppTextStyles.caption.copyWith(color: color)),
            const SizedBox(height: 3),
            Text(amount,
                style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w700, color: color)),
          ],
        ),
      );

  Widget _billingRow(AppointmentModel a) {
    final status = a.paymentStatus;
    final color = switch (status) {
      PaymentStatus.paid => AppColors.success,
      PaymentStatus.waived => AppColors.info,
      PaymentStatus.unpaid => AppColors.warning,
    };
    final label = switch (status) {
      PaymentStatus.paid => 'Paid',
      PaymentStatus.waived => 'Waived',
      PaymentStatus.unpaid => 'Due',
    };
    final date = a.consultEndedAt ?? a.slot;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        borderColor: color.withOpacity(.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  status == PaymentStatus.unpaid
                      ? Icons.schedule_rounded
                      : status == PaymentStatus.waived
                          ? Icons.remove_circle_outline_rounded
                          : Icons.check_circle_rounded,
                  color: color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Dr. ${a.doctorName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body
                            .copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      DateFormat('EEE, dd MMM yyyy • hh:mm a').format(date),
                      style: AppTextStyles.caption,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(_money(a.consultationFees),
                      style: AppTextStyles.body
                          .copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: color.withOpacity(.13),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(label,
                        style:
                            AppTextStyles.caption.copyWith(color: color)),
                  ),
                ],
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _tinyBillingFact(
                  Icons.confirmation_number_rounded,
                  a.tokenNumber > 0 ? a.tokenLabel : 'No token'),
              const SizedBox(width: 14),
              _tinyBillingFact(
                  Icons.medical_services_rounded, a.statusLabel),
              if (status == PaymentStatus.unpaid) ...[
                const Spacer(),
                Text('Pay at clinic',
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.warning)),
              ],
            ]),
          ],
        ),
      ),
    );
  }

  Widget _tinyBillingFact(IconData icon, String label) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.textMuted),
          const SizedBox(width: 5),
          Text(label, style: AppTextStyles.caption),
        ],
      );

  // -----------------------------------------------------------------
  // Profile (with new Account & privacy entry)
  // -----------------------------------------------------------------
  Widget _profile(Map<String, dynamic> patient) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        
        const SizedBox(height: 6),
        Text('Keep your contact details up to date.',
            style: AppTextStyles.bodyMuted),
        const SizedBox(height: 18),
        GlassCard(
            child: Column(children: [
          CircleAvatar(
              radius: 34,
              backgroundColor: AppColors.patientAccent.withOpacity(.13),
              child: const Icon(Icons.person_rounded,
                  color: AppColors.patientAccent, size: 36)),
          const SizedBox(height: 10),
          Text('${patient['fullName'] ?? 'Patient'}',
              style: AppTextStyles.h3),
          Text('Patient ID: ${patient['patientId'] ?? '—'}',
              style: AppTextStyles.bodyMuted),
          const SizedBox(height: 16),
          _profileRow(Icons.email_outlined, 'Email', patient['email']),
          _profileRow(Icons.phone_outlined, 'Phone', patient['phone']),
          _profileRow(Icons.location_on_outlined, 'Address',
              patient['address']),
          _profileRow(Icons.location_city_outlined, 'City', patient['city']),
          _profileRow(Icons.calendar_month_outlined, 'Date of birth',
              _formatDob(patient['dob'])),
          _profileRow(
              Icons.person_outline_rounded, 'Gender', patient['gender']),
          const SizedBox(height: 14),
          if (patient['isLabCustomer'] != true)
            SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                    onPressed: () => _editProfile(patient),
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text('Edit contact details'))),
        ])),
        const SizedBox(height: 14),
        _infoBanner(
            'Your patient ID and authentication identity are managed by the clinic and cannot be changed here.',
            AppColors.info,
            Icons.shield_outlined),
        const SizedBox(height: 14),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.manage_accounts_rounded,
                    color: AppColors.patientAccent),
                const SizedBox(width: 9),
                Text('Account & privacy', style: AppTextStyles.h3),
              ]),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.shield_rounded,
                    color: AppColors.info),
                title: const Text('Privacy & security settings'),
                subtitle: const Text(
                    'Manage consent, 2-step verification and session security.'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const _PrivacySecurityScreen(),
                  ),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.download_rounded,
                    color: AppColors.success),
                title: const Text('Download my data'),
                subtitle: const Text(
                    'Request a copy of your personal data (DPDP §11).'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _requestDataExport(patient),
              ),
            ],
          ),
        ),
      ]);

  Widget _profileRow(IconData icon, String label, dynamic value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 19, color: AppColors.textMuted),
          const SizedBox(width: 11),
          SizedBox(
              width: 105,
              child: Text(label, style: AppTextStyles.bodyMuted)),
          Expanded(
              child: Text(
                  value == null || '$value'.trim().isEmpty
                      ? 'Not recorded'
                      : '$value',
                  style: AppTextStyles.body))
        ]),
      );

  Future<void> _editProfile(Map<String, dynamic> patient) async {
  final name = TextEditingController(text: '${patient['fullName'] ?? ''}');
  final phone = TextEditingController(text: '${patient['phone'] ?? ''}');
  final address = TextEditingController(text: '${patient['address'] ?? ''}');
  final city = TextEditingController(text: '${patient['city'] ?? ''}');

  bool? result;
  String? newName, newPhone, newAddress, newCity;

  try {
    result = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: const Text('Edit contact details'),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Full name')),
                TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Phone')),
                TextField(
                    controller: address,
                    decoration: const InputDecoration(labelText: 'Address')),
                TextField(
                    controller: city,
                    decoration: const InputDecoration(labelText: 'City')),
              ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('Cancel')),
                ElevatedButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('Save'))
              ],
            ));

    // Snapshot values before disposing the controllers.
    if (result == true) {
      newName = name.text.trim();
      newPhone = phone.text.trim();
      newAddress = address.text.trim();
      newCity = city.text.trim();
    }
  } finally {
    // Let the dialog's exit animation finish (~150–200 ms) so its
    // TextFields fully unmount before the controllers are disposed.
    await Future.delayed(const Duration(milliseconds: 400));
    name.dispose();
    phone.dispose();
    address.dispose();
    city.dispose();
  }

  if (result != true || newName == null) return;

  try {
    await FirebaseFirestore.instance
        .collection('patients')
        .doc(patient['patientDocId'])
        .update({
      'fullName': newName,
      'phone': newPhone,
      'address': newAddress,
      'city': newCity,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    ref.invalidate(currentPatientProvider);
    if (mounted) _toast('Profile updated.', AppColors.success);
  } catch (e) {
    if (mounted) _toast('Could not update profile: $e', AppColors.error);
  }
}

  // -----------------------------------------------------------------
  // Privacy & security (tab)
  // -----------------------------------------------------------------
  Widget _privacyAndSecurity(Map<String, dynamic> patient) {
  final consentAsync = ref.watch(patientConsentProvider);
  final securityAsync = ref.watch(patientSecurityPrefsProvider);

  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
   
    const SizedBox(height: 6),
    Text('Control how your data is used and how your account is protected.',
        style: AppTextStyles.bodyMuted),
    const SizedBox(height: 18),

    // ---- Consent summary ----
    consentAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => _inlineError('Could not load consent status: $e'),
      data: (consent) {
        final purposes =
            consent?['consent_accepted_purposes'] as List<String>? ??
                const <String>[];
        final version = consent?['consent_version'] as String? ?? '—';
        final isMinor = consent?['is_minor'] == true;
        final guardianName = consent?['guardian_name'] as String?;
        final guardianRel =
            (consent?['guardian_relationship'] as String?) ?? 'guardian';

        return GlassCard(
          borderColor: AppColors.patientAccent.withOpacity(.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.verified_user_rounded,
                    color: AppColors.patientAccent),
                const SizedBox(width: 9),
                Expanded(
                    child: Text('Consent', style: AppTextStyles.h3)),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.success.withOpacity(.13),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('Active v$version',
                      style: AppTextStyles.caption
                          .copyWith(color: AppColors.success)),
                ),
              ]),
              const SizedBox(height: 10),
              Text(
                'You have given consent for the following purposes:',
                style: AppTextStyles.bodyMuted,
              ),
              const SizedBox(height: 8),
              ..._purposeRows(purposes, isMinor: isMinor),
              if (isMinor && guardianName != null) ...[
                const SizedBox(height: 10),
                _infoBanner(
                  'Consent given by $guardianName ($guardianRel).',
                  AppColors.info,
                  Icons.family_restroom,
                ),
              ],
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        _openConsentManagement(patient, consent),
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Manage consent'),
                  ),
                ),
              ]),
            ],
          ),
        );
      },
    ),

    const SizedBox(height: 14),

    // ---- Security ----
    securityAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (prefs) => GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.lock_rounded, color: AppColors.info),
              const SizedBox(width: 9),
              Expanded(
                  child: Text('Account security',
                      style: AppTextStyles.h3)),
            ]),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.password_rounded,
                  color: AppColors.textMuted),
              title: const Text('2-step verification'),
              subtitle: const Text(
                  'Require an OTP in addition to your password at sign-in.'),
              value: prefs['twoFactorEnabled'] == true,
              onChanged: (v) => _toggleTwoFactor(v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.fingerprint_rounded,
                  color: AppColors.textMuted),
              title: const Text('Biometric app lock'),
              subtitle: const Text(
                  'Ask for fingerprint or face unlock when opening the app.'),
              value: prefs['biometricLockEnabled'] == true,
              onChanged: (v) => _toggleBiometricLock(v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.timer_outlined,
                  color: AppColors.textMuted),
              title: const Text('Auto sign-out'),
              subtitle: Text(
                _autoSignOutLabel(
                    prefs['autoSignOutMinutes'] as int? ?? 15),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _pickAutoSignOut(
                  prefs['autoSignOutMinutes'] as int? ?? 15),
            ),
          ],
        ),
      ),
    ),

    const SizedBox(height: 14),

    // ---- Data rights ----
    GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.gavel_rounded, color: AppColors.warning),
            const SizedBox(width: 9),
            Expanded(
                child: Text('Your data rights',
                    style: AppTextStyles.h3)),
          ]),
          const SizedBox(height: 8),
          _dataRightTile(
            icon: Icons.download_rounded,
            color: AppColors.success,
            title: 'Download my data',
            subtitle: 'Export your data in a machine-readable format.',
            onTap: () => _requestDataExport(patient),
          ),
          _dataRightTile(
            icon: Icons.fact_check_rounded,
            color: AppColors.info,
            title: 'Correct my information',
            subtitle: 'Request a correction to your profile details.',
            onTap: () =>
                setState(() => _selectedTabLabel = 'Profile'),
          ),
          _dataRightTile(
            icon: Icons.delete_forever_rounded,
            color: AppColors.error,
            title: 'Request account erasure',
            subtitle:
                'Ask the clinic to delete your data (medical records kept '
                'as required by law).',
            onTap: () => _confirmErasureRequest(patient),
          ),
        ],
      ),
    ),

    const SizedBox(height: 14),
    _infoBanner(
      'Your clinic is the Data Fiduciary for your health data. This app '
      'processes it on the clinic\'s instructions. For complaints, contact '
      'the clinic\'s Grievance Officer, or escalate to the Data Protection '
      'Board of India.',
      AppColors.info,
      Icons.policy_rounded,
    ),
  ]);
}

  List<Widget> _purposeRows(List<String> purposes, {required bool isMinor}) {
    String label(String id) => switch (id) {
          'purpose_1' => 'Clinical care',
          'purpose_2' => 'Appointments & communication',
          'purpose_3' => 'Billing',
          'purpose_4' => 'Health reminders & updates',
          'purpose_5' => 'De-identified analytics for pharma',
          _ => id,
        };

    IconData icon(String id) => switch (id) {
          'purpose_1' => Icons.medical_services_rounded,
          'purpose_2' => Icons.event_note_rounded,
          'purpose_3' => Icons.receipt_long_rounded,
          'purpose_4' => Icons.notifications_active_rounded,
          'purpose_5' => Icons.analytics_rounded,
          _ => Icons.check_rounded,
        };

    if (purposes.isEmpty) {
      return [
        Text('No purposes recorded.', style: AppTextStyles.caption),
      ];
    }

    return purposes.map((p) {
      final isCommercial = p == 'purpose_5';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Icon(icon(p),
              size: 16,
              color: isCommercial
                  ? AppColors.info
                  : AppColors.patientAccent),
          const SizedBox(width: 9),
          Expanded(child: Text(label(p), style: AppTextStyles.body)),
          if (isCommercial)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.info.withOpacity(.13),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text('COMMERCIAL',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.info,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  )),
            ),
        ]),
      );
    }).toList();
  }

  String _autoSignOutLabel(int minutes) {
    if (minutes < 60) return 'After $minutes minutes of inactivity';
    final h = minutes ~/ 60;
    return 'After $h hour${h == 1 ? '' : 's'} of inactivity';
  }

  Widget _dataRightTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: color),
        title: Text(title),
        subtitle: Text(subtitle, style: AppTextStyles.caption),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );

  Future<void> _openConsentManagement(
    Map<String, dynamic> patient,
    Map<String, dynamic>? consent,
  ) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _ConsentManagementSheet(
        patient: patient,
        currentConsent: consent,
      ),
    );
    ref.invalidate(patientConsentProvider);
  }

  Future<void> _requestDataExport(Map<String, dynamic> patient) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Download my data', style: AppTextStyles.h3),
        content: const Text(
          'We will prepare a copy of your personal data and email you a '
          'secure download link within 30 days, as required under the DPDP '
          'Act. Do you want to proceed?',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(dctx, true),
              child: const Text('Request export')),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw 'Not signed in';

      await FirebaseFirestore.instance
          .collection('dataRequests')
          .add({
        'type': 'export',
        'userId': uid,
        'userEmail': FirebaseAuth.instance.currentUser?.email,
        'patientDocId': patient['patientDocId'],
        'clinicId': patient['clinicId'],
        'status': 'pending',
        'requestedAt': FieldValue.serverTimestamp(),
      });

      if (!mounted) return;
      _toast(
          'Export requested. You will receive an email within 30 days.',
          AppColors.success);
    } catch (e) {
      if (!mounted) return;
      _toast('Could not submit request: $e', AppColors.error);
    }
  }

  Future<void> _confirmErasureRequest(Map<String, dynamic> patient) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 22, 20, MediaQuery.of(sheetCtx).viewInsets.bottom + 22),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.delete_forever_rounded,
                    color: AppColors.error),
                const SizedBox(width: 10),
                Text('Request account erasure',
                    style: AppTextStyles.h3),
              ]),
              const SizedBox(height: 10),
              Text(
                'You can ask the clinic to erase your personal data. '
                'However, your medical records must be retained for the '
                'period required by Indian medical record rules. '
                'Clinical data will be kept, but your account and marketing '
                'consents will be removed.',
                style: AppTextStyles.bodyMuted,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'Reason (optional)'),
              ),
              const SizedBox(height: 18),
              Row(children: [
                Expanded(
                    child: OutlinedButton(
                        onPressed: () =>
                            Navigator.pop(sheetCtx, false),
                        child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(
                    child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                      foregroundColor: Colors.white),
                  onPressed: () => Navigator.pop(sheetCtx, true),
                  child: const Text('Submit request'),
                )),
              ]),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true) {
      reasonCtrl.dispose();
      return;
    }

    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw 'Not signed in';
      await FirebaseFirestore.instance.collection('dataRequests').add({
        'type': 'erasure',
        'userId': uid,
        'userEmail': FirebaseAuth.instance.currentUser?.email,
        'patientDocId': patient['patientDocId'],
        'clinicId': patient['clinicId'],
        'reason': reasonCtrl.text.trim(),
        'status': 'pending',
        'requestedAt': FieldValue.serverTimestamp(),
      });
      if (!mounted) return;
      _toast('Erasure request submitted to your clinic.', AppColors.success);
    } catch (e) {
      if (!mounted) return;
      _toast('Could not submit request: $e', AppColors.error);
    } finally {
      reasonCtrl.dispose();
    }
  }

  Future<void> _writeSecurityPref(String key, dynamic value) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set({
        'security': {key: value},
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (mounted) _toast('Could not save setting: $e', AppColors.error);
    }
  }

  Future<void> _toggleTwoFactor(bool enabled) async {
    if (enabled) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dctx) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          title: Text('Enable 2-step verification',
              style: AppTextStyles.h3),
          content: const Text(
              'We will send a one-time code to your registered phone each '
              'time you sign in. Continue?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dctx, false),
                child: const Text('Cancel')),
            ElevatedButton(
                onPressed: () => Navigator.pop(dctx, true),
                child: const Text('Enable')),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _writeSecurityPref('twoFactorEnabled', enabled);
    if (mounted) {
      _toast(
          enabled ? '2-step verification enabled.' : '2-step verification disabled.',
          enabled ? AppColors.success : AppColors.info);
    }
  }

  Future<void> _toggleBiometricLock(bool enabled) async {
    await _writeSecurityPref('biometricLockEnabled', enabled);
    if (mounted) {
      _toast(
          enabled ? 'Biometric lock enabled.' : 'Biometric lock disabled.',
          enabled ? AppColors.success : AppColors.info);
    }
  }

  Future<void> _pickAutoSignOut(int current) async {
    final options = <int>[5, 15, 30, 60, 120];
    final picked = await showDialog<int>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Auto sign-out', style: AppTextStyles.h3),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: options
              .map((m) => RadioListTile<int>(
                    value: m,
                    groupValue: current,
                    title: Text(_autoSignOutLabel(m)),
                    onChanged: (v) => Navigator.pop(dctx, v),
                  ))
              .toList(),
        ),
      ),
    );
    if (picked == null) return;
    await _writeSecurityPref('autoSignOutMinutes', picked);
    if (mounted) _toast('Auto sign-out updated.', AppColors.success);
  }

  Widget _recentActivity(AsyncValue<List<AppointmentModel>> async) {
    final items = async.valueOrNull;
    if (items == null) {
      if (async.isLoading) {
        return const Center(child: CircularProgressIndicator());
      }
      return _emptyCard(Icons.history_rounded, 'No recent activity',
          'Your recent visits will appear here.');
    }
    final recent = [...items]..sort((a, b) => b.slot.compareTo(a.slot));
    if (recent.isEmpty) {
      return _emptyCard(Icons.history_rounded, 'No recent activity',
          'Your recent visits will appear here.');
    }
    return GlassCard(
      child: Column(
        children: recent.take(4).map((a) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.event_note_rounded,
                    color: AppColors.patientAccent),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${a.statusLabel} appointment with ${a.doctorName}',
                          style: AppTextStyles.body),
                      const SizedBox(height: 3),
                      Text(_dateLabel(a.slot), style: AppTextStyles.caption),
                    ],
                  ),
                ),
                _statusChip(a),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _healthFact(String title, String value, IconData icon, Color color) =>
      GlassCard(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                  color: color.withOpacity(.12),
                  borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, color: color)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title, style: AppTextStyles.caption),
                const SizedBox(height: 3),
                Text(value, style: AppTextStyles.body)
              ]))
        ]),
      );

  Widget _statusChip(AppointmentModel appt) {
    final color = switch (appt.status) {
      AppointmentStatus.confirmed ||
      AppointmentStatus.completed =>
        AppColors.success,
      AppointmentStatus.awaitingConfirmation => AppColors.warning,
      AppointmentStatus.checkedIn => AppColors.info,
      AppointmentStatus.inConsult => AppColors.accent,
      AppointmentStatus.onHold => AppColors.textMuted,
      AppointmentStatus.cancelled ||
      AppointmentStatus.declined ||
      AppointmentStatus.noShow =>
        AppColors.error,
      AppointmentStatus.booked =>
        appt.confirmationRequested ? AppColors.warning : AppColors.textMuted,
    };
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
            color: color.withOpacity(.13),
            borderRadius: BorderRadius.circular(8)),
        child: Text(appt.statusLabel,
            style: AppTextStyles.caption.copyWith(color: color)));
  }

  Widget _infoBanner(String text, Color color, IconData icon) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: color.withOpacity(.09),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withOpacity(.25))),
        child: Row(children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
              child: Text(text,
                  style: TextStyle(
                      color: color, fontSize: 12, height: 1.35)))
        ]),
      );

  Widget _emptyCard(IconData icon, String title, String message) => GlassCard(
        child: SizedBox(
            width: double.infinity,
            child: Column(children: [
              Icon(icon, size: 34, color: AppColors.textMuted),
              const SizedBox(height: 10),
              Text(title, style: AppTextStyles.h3),
              const SizedBox(height: 5),
              Text(message,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMuted)
            ])),
      );

  Widget _inlineError(String message) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: AppColors.error.withOpacity(.08),
            borderRadius: BorderRadius.circular(12)),
        child: Text(message, style: const TextStyle(color: AppColors.error)),
      );

  void _toast(String message, Color color) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message), backgroundColor: color));
  }
}

// ============================================================================
// Standalone Privacy & security screen (pushed from Profile)
// ============================================================================
class _PrivacySecurityScreen extends ConsumerWidget {
  const _PrivacySecurityScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded,
              color: Theme.of(context).colorScheme.onSurface),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Privacy & security', style: AppTextStyles.h3),
      ),
      body: SafeArea(
        child: _PrivacySecurityBody(),
      ),
    );
  }
}

class _PrivacySecurityBody extends ConsumerWidget {
  const _PrivacySecurityBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consentAsync = ref.watch(patientConsentProvider);
    final securityAsync = ref.watch(patientSecurityPrefsProvider);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        consentAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Text('Could not load consent: $e'),
          data: (consent) => _ConsentCard(consent: consent),
        ),
        const SizedBox(height: 14),
        securityAsync.when(
          loading: () => const SizedBox.shrink(),
          error: (_, __) => const SizedBox.shrink(),
          data: (prefs) => _SecurityCard(prefs: prefs),
        ),
      ],
    );
  }
}

class _ConsentCard extends ConsumerWidget {
  final Map<String, dynamic>? consent;
  const _ConsentCard({required this.consent});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final purposes =
        consent?['consent_accepted_purposes'] as List<String>? ??
            const <String>[];
    final version = consent?['consent_version'] as String? ?? '—';
    final isMinor = consent?['is_minor'] == true;

    // Hoisted here — NOT inside the widget tree.
    final guardianName = consent?['guardian_name'] as String?;
    final guardianRel =
        (consent?['guardian_relationship'] as String?) ?? 'guardian';

    return GlassCard(
      borderColor: AppColors.patientAccent.withOpacity(.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.verified_user_rounded,
                color: AppColors.patientAccent),
            const SizedBox(width: 9),
            Expanded(child: Text('Consent', style: AppTextStyles.h3)),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.success.withOpacity(.13),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text('Active v$version',
                  style: AppTextStyles.caption
                      .copyWith(color: AppColors.success)),
            ),
          ]),
          const SizedBox(height: 10),
          Text(
            'You have given consent for the following purposes:',
            style: AppTextStyles.bodyMuted,
          ),
          const SizedBox(height: 8),
          if (purposes.isEmpty)
            Text('No purposes recorded.', style: AppTextStyles.caption)
          else
            ...purposes.map((p) {
              final isCommercial = p == 'purpose_5';
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(
                    switch (p) {
                      'purpose_1' => Icons.medical_services_rounded,
                      'purpose_2' => Icons.event_note_rounded,
                      'purpose_3' => Icons.receipt_long_rounded,
                      'purpose_4' => Icons.notifications_active_rounded,
                      'purpose_5' => Icons.analytics_rounded,
                      _ => Icons.check_rounded,
                    },
                    size: 16,
                    color: isCommercial
                        ? AppColors.info
                        : AppColors.patientAccent,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Text(
                    switch (p) {
                      'purpose_1' => 'Clinical care',
                      'purpose_2' => 'Appointments & communication',
                      'purpose_3' => 'Billing',
                      'purpose_4' => 'Health reminders & updates',
                      'purpose_5' => 'De-identified analytics for pharma',
                      _ => p,
                    },
                    style: AppTextStyles.body,
                  )),
                  if (isCommercial)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.info.withOpacity(.13),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text('COMMERCIAL',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.info,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          )),
                    ),
                ]),
              );
            }),
          if (isMinor && guardianName != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.info.withOpacity(.09),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                const Icon(Icons.family_restroom,
                    color: AppColors.info, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Consent given by $guardianName ($guardianRel).',
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.info),
                  ),
                ),
              ]),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(24))),
                  builder: (_) => _ConsentManagementSheet(
                    patient: const {'fullName': ''},
                    currentConsent: consent,
                  ),
                ),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('Manage consent'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

class _SecurityCard extends ConsumerWidget {
  final Map<String, dynamic> prefs;
  const _SecurityCard({required this.prefs});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.lock_rounded, color: AppColors.info),
            const SizedBox(width: 9),
            Expanded(
                child: Text('Account security', style: AppTextStyles.h3)),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.password_rounded,
                color: AppColors.textMuted),
            title: const Text('2-step verification'),
            subtitle: const Text(
                'Require an OTP in addition to your password at sign-in.'),
            value: prefs['twoFactorEnabled'] == true,
            onChanged: (v) => _writeSecurityPref(context, 'twoFactorEnabled', v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.fingerprint_rounded,
                color: AppColors.textMuted),
            title: const Text('Biometric app lock'),
            subtitle: const Text(
                'Ask for fingerprint or face unlock when opening the app.'),
            value: prefs['biometricLockEnabled'] == true,
            onChanged: (v) =>
                _writeSecurityPref(context, 'biometricLockEnabled', v),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading:
                const Icon(Icons.timer_outlined, color: AppColors.textMuted),
            title: const Text('Auto sign-out'),
            subtitle: Text(
              _autoSignOutLabel(prefs['autoSignOutMinutes'] as int? ?? 15),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () =>
                _pickAutoSignOut(context, prefs['autoSignOutMinutes'] as int? ?? 15),
          ),
        ],
      ),
    );
  }

  Future<void> _writeSecurityPref(
      BuildContext context, String key, dynamic value) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'security': {key: value},
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not save: $e'),
                backgroundColor: AppColors.error));
      }
    }
  }

  String _autoSignOutLabel(int minutes) {
    if (minutes < 60) return 'After $minutes minutes of inactivity';
    final h = minutes ~/ 60;
    return 'After $h hour${h == 1 ? '' : 's'} of inactivity';
  }

  Future<void> _pickAutoSignOut(BuildContext context, int current) async {
    final options = <int>[5, 15, 30, 60, 120];
    final picked = await showDialog<int>(
      context: context,
      builder: (dctx) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: Text('Auto sign-out', style: AppTextStyles.h3),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: options
              .map((m) => RadioListTile<int>(
                    value: m,
                    groupValue: current,
                    title: Text(_autoSignOutLabel(m)),
                    onChanged: (v) => Navigator.pop(dctx, v),
                  ))
              .toList(),
        ),
      ),
    );
    if (picked == null) return;
    await _writeSecurityPref(context, 'autoSignOutMinutes', picked);
  }
}

// ============================================================================
// Consent management sheet — withdraw / re-grant purposes
// ============================================================================
class _ConsentManagementSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> patient;
  final Map<String, dynamic>? currentConsent;

  const _ConsentManagementSheet({
    required this.patient,
    required this.currentConsent,
  });

  @override
  ConsumerState<_ConsentManagementSheet> createState() =>
      _ConsentManagementSheetState();
}

class _ConsentManagementSheetState
    extends ConsumerState<_ConsentManagementSheet> {
  bool _saving = false;
  late Set<String> _selected;

  static const _purposes =
      <String, ({String title, String subtitle, bool required})>{
    'purpose_1': (
      title: 'Clinical care',
      subtitle: 'Your doctor uses this to treat you. Required.',
      required: true,
    ),
    'purpose_2': (
      title: 'Appointments & communication',
      subtitle: 'Reminders and confirmations by SMS, email or WhatsApp.',
      required: false,
    ),
    'purpose_3': (
      title: 'Billing',
      subtitle: 'Processing payments and keeping billing records.',
      required: false,
    ),
    'purpose_4': (
      title: 'Health reminders & updates',
      subtitle: 'General health tips and preventive care reminders.',
      required: false,
    ),
    'purpose_5': (
      title: 'De-identified analytics for pharma',
      subtitle:
          'Aggregated research reports. This is a commercial use. '
          'Your name and contact details are never shared.',
      required: false,
    ),
  };

  @override
  void initState() {
    super.initState();
    final accepted = (widget.currentConsent?['consent_accepted_purposes']
                as List?)
            ?.cast<String>()
            .toSet() ??
        <String>{};
    _selected = accepted;
  }

  @override
  Widget build(BuildContext context) {
    final isMinor = widget.currentConsent?['is_minor'] == true;

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 22, 20, MediaQuery.of(context).viewInsets.bottom + 22),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.tune_rounded, color: AppColors.patientAccent),
              const SizedBox(width: 10),
              Expanded(
                  child:
                      Text('Manage consent', style: AppTextStyles.h3)),
            ]),
            const SizedBox(height: 6),
            Text(
              'You can change your choices at any time. Toggling off an '
              'optional purpose will not affect your treatment.',
              style: AppTextStyles.bodyMuted,
            ),
            const SizedBox(height: 16),

            ..._purposes.entries.map((e) {
              if (isMinor &&
                  (e.key == 'purpose_4' || e.key == 'purpose_5')) {
                return const SizedBox.shrink();
              }
              final meta = e.value;
              final checked = _selected.contains(e.key);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 4, vertical: 6),
                  decoration: BoxDecoration(
                    color: checked
                        ? AppColors.patientAccent.withOpacity(.06)
                        : Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: checked
                          ? AppColors.patientAccent
                          : Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  child: SwitchListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6),
                    value: checked,
                    onChanged: meta.required
                        ? null
                        : (v) => setState(() {
                              if (v) {
                                _selected.add(e.key);
                              } else {
                                _selected.remove(e.key);
                              }
                            }),
                    title: Row(children: [
                      Expanded(
                          child: Text(meta.title,
                              style: AppTextStyles.body.copyWith(
                                  fontWeight: FontWeight.w600))),
                      if (e.key == 'purpose_5')
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.info.withOpacity(.13),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text('COMMERCIAL',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.info,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                      if (meta.required)
                        Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.error.withOpacity(.10),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text('REQUIRED',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.error,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              )),
                        ),
                    ]),
                    subtitle: Text(meta.subtitle,
                        style: AppTextStyles.caption),
                  ),
                ),
              );
            }),

            const SizedBox(height: 12),
            _infoBannerSmall(
              'Withdrawing from clinical care (Purpose 1) will end your '
              'ability to use this app for treatment. To withdraw it, '
              'contact your clinic.',
            ),
            const SizedBox(height: 16),

            Row(children: [
              Expanded(
                  child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context),
                      child: const Text('Close'))),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: _saving ? null : _saveChanges,
                  child: _saving
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Save changes'),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _infoBannerSmall(String text) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.info.withOpacity(.09),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.info.withOpacity(.25)),
        ),
        child: Row(children: [
          const Icon(Icons.info_outline_rounded,
              color: AppColors.info, size: 16),
          const SizedBox(width: 8),
          Expanded(
              child: Text(text,
                  style: AppTextStyles.caption
                      .copyWith(color: AppColors.info, height: 1.4))),
        ]),
      );

  Future<void> _saveChanges() async {
    setState(() => _saving = true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) throw 'Not signed in';

      final db = FirebaseFirestore.instance;
      final userRef = db.collection('users').doc(uid);
      final auditRef = userRef.collection('consent_records').doc();

      final previouslyAccepted = (widget.currentConsent?[
                      'consent_accepted_purposes'] as List?)
                  ?.cast<String>()
                  .toSet() ??
              <String>{};

      final added = _selected.difference(previouslyAccepted);
      final removed = previouslyAccepted.difference(_selected);

      final now = DateTime.now();
      final batch = db.batch();

      batch.set(
        userRef,
        {
          'consent_accepted_purposes': _selected.toList(),
          'consent_updated_at': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      batch.set(auditRef, {
        'consent_version':
            widget.currentConsent?['consent_version'] ?? '1.0',
        'timestamp': FieldValue.serverTimestamp(),
        'accepted_purposes': _selected.toList(),
        'action': removed.isNotEmpty
            ? (added.isEmpty ? 'withdrawn' : 'updated')
            : 'granted',
        'added_purposes': added.toList(),
        'removed_purposes': removed.toList(),
        'patient_name': widget.patient['fullName'] ?? '',
        'language': 'en',
        'minor': widget.currentConsent?['is_minor'] == true,
        'platform': defaultTargetPlatform.name,
        'client_timestamp': now.toUtc().toIso8601String(),
      });

      await batch.commit();

      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Consent preferences updated.'),
            backgroundColor: AppColors.success),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Could not save consent: $e'),
            backgroundColor: AppColors.error),
      );
    }
  }
}

// -----------------------------------------------------------------
// Appointment detail screen
// -----------------------------------------------------------------
class _AppointmentDetailScreen extends ConsumerWidget {
  final AppointmentModel appointment;
  const _AppointmentDetailScreen({required this.appointment});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consultAsync =
        ref.watch(appointmentConsultationProvider(appointment.docId));

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded,
              color: Theme.of(context).colorScheme.onSurface),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Visit details', style: AppTextStyles.h3),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            _header(appointment),
            const SizedBox(height: 14),
            _billingCard(appointment),
            const SizedBox(height: 14),
            consultAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => _inlineError(
                  'Unable to load consultation details: $e'),
                            data: (consult) {
                if (consult == null) {
                  return _missingConsultCard(context, appointment);
                }
                return _consultBody(context, consult);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(AppointmentModel a) {
    final color = _statusColor(a.status);
    return GlassCard(
      borderColor: color.withOpacity(.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.patientAccent.withOpacity(.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                a.tokenNumber > 0 ? a.tokenLabel : 'Pending token',
                style: AppTextStyles.caption
                    .copyWith(color: AppColors.patientAccent),
              ),
            ),
            const Spacer(),
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: color.withOpacity(.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(a.statusLabel,
                  style: AppTextStyles.caption.copyWith(color: color)),
            ),
          ]),
          const SizedBox(height: 12),
          Text('Dr. ${a.doctorName}', style: AppTextStyles.h2),
          const SizedBox(height: 4),
          Text(
            DateFormat('EEEE, dd MMMM yyyy • hh:mm a').format(a.slot),
            style: AppTextStyles.bodyMuted,
          ),
          if (a.consultStartedAt != null || a.consultEndedAt != null) ...[
            const SizedBox(height: 8),
            Row(children: [
              if (a.consultStartedAt != null) ...[
                const Icon(Icons.play_circle_outline_rounded,
                    size: 14, color: AppColors.textMuted),
                const SizedBox(width: 5),
                Text(
                  'Started ${DateFormat('hh:mm a').format(a.consultStartedAt!)}',
                  style: AppTextStyles.caption,
                ),
              ],
              if (a.consultStartedAt != null &&
                  a.consultEndedAt != null)
                const SizedBox(width: 14),
              if (a.consultEndedAt != null) ...[
                const Icon(Icons.stop_circle_outlined,
                    size: 14, color: AppColors.textMuted),
                const SizedBox(width: 5),
                Text(
                  'Ended ${DateFormat('hh:mm a').format(a.consultEndedAt!)}',
                  style: AppTextStyles.caption,
                ),
              ],
            ]),
          ],
        ],
      ),
    );
  }

  Color _statusColor(AppointmentStatus s) {
    switch (s) {
      case AppointmentStatus.confirmed:
      case AppointmentStatus.completed:
        return AppColors.success;
      case AppointmentStatus.awaitingConfirmation:
        return AppColors.warning;
      case AppointmentStatus.checkedIn:
        return AppColors.info;
      case AppointmentStatus.inConsult:
        return AppColors.accent;
      case AppointmentStatus.onHold:
        return AppColors.textMuted;
      case AppointmentStatus.cancelled:
      case AppointmentStatus.declined:
      case AppointmentStatus.noShow:
        return AppColors.error;
      case AppointmentStatus.booked:
        return AppColors.primary;
    }
  }

  Widget _billingCard(AppointmentModel a) {
    final fee = a.consultationFees;
    if (fee == null || fee <= 0) {
      return _section(
        title: 'Billing',
        icon: Icons.receipt_long_rounded,
        color: AppColors.success,
        child: Text('No fee was charged for this visit.',
            style: AppTextStyles.bodyMuted),
      );
    }
    final color = switch (a.paymentStatus) {
      PaymentStatus.paid => AppColors.success,
      PaymentStatus.waived => AppColors.info,
      PaymentStatus.unpaid => AppColors.warning,
    };
    final label = switch (a.paymentStatus) {
      PaymentStatus.paid => 'Paid',
      PaymentStatus.waived => 'Waived',
      PaymentStatus.unpaid => 'Due',
    };
    return _section(
      title: 'Billing',
      icon: Icons.receipt_long_rounded,
      color: AppColors.success,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Consultation fee',
                      style: AppTextStyles.caption),
                  const SizedBox(height: 3),
                  Text(_money(fee), style: AppTextStyles.h3),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: color.withOpacity(.13),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(label,
                  style: AppTextStyles.caption.copyWith(
                      color: color, fontWeight: FontWeight.w600)),
            ),
          ]),
          if (a.feesPaidAt != null) ...[
            const SizedBox(height: 8),
            Text(
              'Collected ${DateFormat('dd MMM yyyy • hh:mm a').format(a.feesPaidAt!)}',
              style: AppTextStyles.caption,
            ),
          ],
        ],
      ),
    );
  }

  void _orderPrescription(BuildContext context, ConsultationModel c) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PrescriptionOrderScreen(
          appointment: appointment,
          consultation: c,
        ),
      ),
    );
  }

    Widget _consultBody(BuildContext context, ConsultationModel c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section(
          title: 'Visit summary',
          icon: Icons.event_note_rounded,
          color: AppColors.primary,
          child: _summaryFacts(c),
        ),
        if (c.vitals.isNotEmpty) ...[
          const SizedBox(height: 14),
          _section(
            title: 'Vitals',
            icon: Icons.monitor_heart_rounded,
            color: AppColors.info,
            child: _vitalsGrid(context, c.vitals),
          ),
        ],
        if (c.medications.isNotEmpty || (c.rx?.isNotEmpty ?? false)) ...[
          const SizedBox(height: 14),
          _section(
            title: 'Prescription',
            icon: Icons.medication_rounded,
            color: AppColors.patientAccent,
            child: _prescription(context, c),
          ),
        ],
        if (c.labOrderIds.isNotEmpty) ...[
          const SizedBox(height: 14),
          _section(
            title: 'Lab tests',
            icon: Icons.science_rounded,
            color: AppColors.info,
            child: _labTests(context, c),
          ),
        ],
        if ((c.notes?.trim().isNotEmpty ?? false)) ...[
          const SizedBox(height: 14),
          _section(
            title: 'Doctor notes',
            icon: Icons.notes_rounded,
            color: AppColors.doctorAccent,
            child: Text(c.notes!, style: AppTextStyles.body),
          ),
        ],
        if ((c.followUpPlan?.trim().isNotEmpty ?? false)) ...[
          const SizedBox(height: 14),
          _section(
            title: 'Follow-up plan',
            icon: Icons.event_repeat_rounded,
            color: AppColors.warning,
            child: Text(c.followUpPlan!, style: AppTextStyles.body),
          ),
        ],
      ],
    );
  }

  Widget _summaryFacts(ConsultationModel c) {
    final blocks = <(String, String?)>[
      ('Chief complaint', c.chiefComplaint),
      ('Symptoms', c.symptoms),
      ('Diagnosis', _diagnosisLabel(c)),
      ('Disposition', c.disposition),
    ].where((b) => b.$2 != null && b.$2!.trim().isNotEmpty).toList();

    if (blocks.isEmpty) {
      return Text('No summary recorded for this visit.',
          style: AppTextStyles.bodyMuted);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: blocks
          .map((b) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(b.$1, style: AppTextStyles.caption),
                    const SizedBox(height: 3),
                    Text(b.$2!, style: AppTextStyles.body),
                  ],
                ),
              ))
          .toList(),
    );
  }

  String? _diagnosisLabel(ConsultationModel c) {
    final text =
        (c.diagnosisText?.trim().isNotEmpty ?? false)
            ? c.diagnosisText!.trim()
            : (c.diagnosis?.trim().isNotEmpty ?? false)
                ? c.diagnosis!.trim()
                : null;
    final code = c.diagnosisCode?.trim();
    if (text == null && (code == null || code.isEmpty)) return null;
    if (text == null) return code;
    if (code == null || code.isEmpty) return text;
    return '$text ($code)';
  }

 Widget _vitalsGrid(BuildContext context, Map<String, String> vitals) {
    final entries = vitals.entries.toList()
      ..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: entries.map((e) {
        return Container(
          padding: const EdgeInsets.symmetric(
              horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e.key, style: AppTextStyles.caption),
              const SizedBox(height: 2),
              Text(e.value, style: AppTextStyles.body),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _prescription(BuildContext context, ConsultationModel c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c.medications.isNotEmpty)
          ...c.medications.map((m) {
            final sub = [m.dose, m.frequency, m.duration]
                .where((s) => s.trim().isNotEmpty)
                .join(' • ');
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.medication_liquid_rounded,
                      size: 16, color: AppColors.patientAccent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.name,
                            style: AppTextStyles.body.copyWith(
                                fontWeight: FontWeight.w600)),
                        if (sub.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(sub, style: AppTextStyles.caption),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        if ((c.rx?.trim().isNotEmpty ?? false)) ...[
          if (c.medications.isNotEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1),
            ),
          Text('Additional prescription notes',
              style: AppTextStyles.caption),
          const SizedBox(height: 4),
          Text(c.rx!, style: AppTextStyles.body),
        ],
        if (c.medications.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _orderPrescription(context, c),
              icon: const Icon(Icons.local_pharmacy_rounded, size: 18),
              label: const Text('Order prescription'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _labTests(BuildContext context, ConsultationModel c) {
    final ids = c.labOrderIds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${ids.length} lab test${ids.length == 1 ? '' : 's'} ordered '
          'for this visit. Reports appear in the Lab reports tab.',
          style: AppTextStyles.bodyMuted,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            icon: const Icon(Icons.science_outlined, size: 16),
            label: const Text('Open lab reports'),
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.info,
              side: const BorderSide(color: AppColors.info),
            ),
          ),
        ),
      ],
    );
  }

  Widget _missingConsultCard(BuildContext context, AppointmentModel a) {
    final label = a.status == AppointmentStatus.completed
        ? 'The doctor has not finalized the notes for this visit yet.'
        : 'Clinical details will appear here after the consultation.';
    return GlassCard(
      child: Row(children: [
        const Icon(Icons.info_outline_rounded,
            color: AppColors.info, size: 20),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label,
              style: AppTextStyles.body.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      ]),
    );
  }

  Widget _section({
    required String title,
    required IconData icon,
    required Color color,
    required Widget child,
  }) {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 9),
            Text(title, style: AppTextStyles.h3),
          ]),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _inlineError(String message) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: AppColors.error.withOpacity(.08),
            borderRadius: BorderRadius.circular(12)),
        child:
            Text(message, style: const TextStyle(color: AppColors.error)),
      );
}

// -----------------------------------------------------------------
// Lab report detail bottom sheet
// -----------------------------------------------------------------
class _LabReportDetailSheet extends StatelessWidget {
  final LabOrderModel order;
  const _LabReportDetailSheet({required this.order});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Lab order', style: AppTextStyles.h3),
            const SizedBox(height: 4),
            Text(order.labName, style: AppTextStyles.bodyMuted),
            const SizedBox(height: 14),
            Row(children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _labStatusColor(order.status).withOpacity(.13),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_labStatusLabel(order.status),
                    style: AppTextStyles.caption
                        .copyWith(color: _labStatusColor(order.status))),
              ),
            ]),
            const SizedBox(height: 14),
            Text('Tests', style: AppTextStyles.caption),
            const SizedBox(height: 6),
            ...order.tests.map((t) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(children: [
                    const Icon(Icons.science_outlined,
                        color: AppColors.info, size: 16),
                    const SizedBox(width: 10),
                    Expanded(child: Text(t.label, style: AppTextStyles.body)),
                  ]),
                )),
            if (order.instructions != null &&
                order.instructions!.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text('Instructions', style: AppTextStyles.caption),
              const SizedBox(height: 4),
              Text(order.instructions!, style: AppTextStyles.bodyMuted),
            ],
            const SizedBox(height: 16),
            Text('Timeline', style: AppTextStyles.caption),
            const SizedBox(height: 6),
            _timelineRow('Ordered', order.orderedAt),
            _timelineRow('Accepted', order.acceptedAt),
            _timelineRow('Sample collected', order.sampleCollectedAt),
            _timelineRow('Processing started', order.processingStartedAt),
            _timelineRow('Report ready', order.reportReadyAt),
            _timelineRow('Delivered', order.deliveredAt),
            if (order.cancelledAt != null)
              _timelineRow('Cancelled', order.cancelledAt),
            if (order.noShowAt != null)
              _timelineRow('No-show', order.noShowAt),
            if (order.reportUrl != null &&
                order.reportUrl!.isNotEmpty) ...[
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    final url = Uri.tryParse(order.reportUrl!);
                    if (url == null) return;
                    await launchUrl(url,
                        mode: LaunchMode.externalApplication);
                  },
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Download report'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _timelineRow(String label, DateTime? at) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Icon(
          at == null
              ? Icons.radio_button_unchecked
              : Icons.radio_button_checked,
          size: 14,
          color: at == null ? AppColors.textMuted : AppColors.success,
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(label, style: AppTextStyles.body)),
        Text(
          at == null ? '—' : DateFormat('dd MMM • hh:mm a').format(at),
          style: AppTextStyles.caption,
        ),
      ]),
    );
  }
}

class _UpiPaymentDialog extends StatefulWidget {
  final ChemistModel chemist;
  final PrescriptionOrderModel order;
  final Uri? upiUri;

  const _UpiPaymentDialog({
    required this.chemist,
    required this.order,
    required this.upiUri,
  });

  @override
  State<_UpiPaymentDialog> createState() => _UpiPaymentDialogState();
}

class _UpiPaymentDialogState extends State<_UpiPaymentDialog> {
  final _utrCtrl = TextEditingController();
  bool _launching = false;

  @override
  void dispose() {
    _utrCtrl.dispose();
    super.dispose();
  }

  Future<void> _launchUpi() async {
    final uri = widget.upiUri;
    if (uri == null || _launching) return;
    setState(() => _launching = true);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'Could not open a UPI app. Pay manually via the UPI ID above.'),
            backgroundColor: AppColors.warning,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open UPI app: $e'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _launching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chemist = widget.chemist;
    final order = widget.order;
    final canSubmit = _utrCtrl.text.trim().length >= 6;

    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surface,
      title: Text(
          'Pay ₹${order.totalAmount?.toStringAsFixed(0) ?? ''}',
          style: AppTextStyles.h3),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pay ${chemist.name} via UPI, then paste the '
              'transaction reference (UTR) below.',
              style: AppTextStyles.bodyMuted,
            ),
            const SizedBox(height: 12),
            if (chemist.upiId.isNotEmpty) ...[
              Text('UPI ID', style: AppTextStyles.caption),
              const SizedBox(height: 2),
              SelectableText(chemist.upiId,
                  style: AppTextStyles.body
                      .copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed:
                    widget.upiUri == null || _launching ? null : _launchUpi,
                icon: _launching
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open UPI app'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.info,
                  side: const BorderSide(color: AppColors.info),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _utrCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'UTR / transaction reference',
                hintText: 'e.g. 1234567890ABCDEF',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: canSubmit
              ? () => Navigator.pop(context, _utrCtrl.text.trim())
              : null,
          child: const Text('Generate receipt'),
        ),
      ],
    );
  }
}