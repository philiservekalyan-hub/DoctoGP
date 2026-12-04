
// lib/core/services/clinic_service.dart

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/clinic_model.dart';
import '../../app/router.dart';

class ClinicService {
  final _db = FirebaseFirestore.instance;

  Stream<ClinicModel?> watchClinic(String clinicId) {
    return _db
        .collection('clinics')
        .doc(clinicId)
        .snapshots()
        .map((d) =>
            d.exists ? ClinicModel.fromMap(d.id, d.data()!) : null);
  }

  Future<void> updateClinic(
      String clinicId, Map<String, dynamic> data) async {
    await _db.collection('clinics').doc(clinicId).update({
      ...data,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<String> uploadLogo({
    required String clinicId,
    required String localPath,
  }) async {
    final ref = FirebaseStorage.instance
        .ref()
        .child('clinics/$clinicId/logo.jpg');

    await ref.putFile(File(localPath));
    return await ref.getDownloadURL();
  }

  /// Finds active clinics in the exact pincode.
  ///
  /// Supports both:
  /// 1. New top-level field: clinics.pincode
  /// 2. Legacy nested field: clinics.practiceAddress.pincode
  ///
  /// Labs and the patient's already-linked clinic are excluded.
  Future<List<ClinicModel>> findClinicsByPincode({
    required String pincode,
    String? excludeClinicId,
    int limit = 50,
  }) async {
    final normalizedPincode = pincode.trim();

    if (normalizedPincode.isEmpty) {
      return [];
    }

    final clinicsCollection = _db.collection('clinics');

    final results = await Future.wait([
      clinicsCollection
          .where('pincode', isEqualTo: normalizedPincode)
          .limit(limit)
          .get(),
      clinicsCollection
          .where(
            'practiceAddress.pincode',
            isEqualTo: normalizedPincode,
          )
          .limit(limit)
          .get(),
    ]);

    // Merge both query results and remove duplicate documents.
    final documents = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};

    for (final snapshot in results) {
      for (final doc in snapshot.docs) {
        documents[doc.id] = doc;
      }
    }

    final clinics = documents.values
        .map((doc) => ClinicModel.fromMap(doc.id, doc.data()))
        .where((clinic) {
          if (!clinic.isClinic || !clinic.active) {
            return false;
          }

          if (excludeClinicId != null &&
              excludeClinicId.isNotEmpty &&
              clinic.id == excludeClinicId) {
            return false;
          }

          return true;
        })
        .toList();

    clinics.sort((a, b) =>
        (a.displayName ?? a.name).toLowerCase().compareTo(
              (b.displayName ?? b.name).toLowerCase(),
            ));

    return clinics;
  }
}

final clinicServiceProvider =
    Provider<ClinicService>((ref) => ClinicService());

/// Resolves the clinic for the currently signed-in user.
/// Falls back to 'default' if the user's clinicId is null.
final currentClinicProvider =
    StreamProvider.autoDispose<ClinicModel?>((ref) {
  final user = ref.watch(currentUserProvider).valueOrNull;
  final clinicId = user?.clinicId ?? 'default';

  return ref.read(clinicServiceProvider).watchClinic(clinicId);
});
