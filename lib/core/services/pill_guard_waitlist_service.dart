import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class PillGuardWaitlistService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Adds the current patient to the Pill Guard launch waitlist.
  /// Idempotent: if the same auth uid already has a waiting entry,
  /// it updates the contact info instead of creating a duplicate.
  Future<void> joinWaitlist({
    required String fullName,
    required String phone,
    required String email,
    required String patientDocId,
    required String patientId,
    required String clinicId,
    String source = 'bottom_nav_sheet',
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('User must be signed in to join the waitlist.');
    }

    final collection = _db.collection('pillGuardWaitlist');

    // Prevent duplicates for the same auth uid.
    final existing = await collection
        .where('patientAuthUid', isEqualTo: user.uid)
        .where('status', isEqualTo: 'waiting')
        .limit(1)
        .get();

    final data = <String, dynamic>{
      'patientAuthUid': user.uid,
      'patientDocId': patientDocId,
      'patientId': patientId,
      'fullName': fullName.trim(),
      'phone': phone.trim(),
      'email': email.trim().toLowerCase(),
      'clinicId': clinicId,
      'source': source,
      'consentToContact': true,
      'status': 'waiting',
    };

    if (existing.docs.isNotEmpty) {
      await existing.docs.first.reference.update({
        ...data,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await collection.add({
        ...data,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Stream to check whether the current patient is already on the list.
  Stream<bool> watchIsOnWaitlist() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return Stream.value(false);

    return _db
        .collection('pillGuardWaitlist')
        .where('patientAuthUid', isEqualTo: user.uid)
        .where('status', isEqualTo: 'waiting')
        .limit(1)
        .snapshots()
        .map((snap) => snap.docs.isNotEmpty);
  }
}