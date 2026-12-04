
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/models/user_model.dart';
import '../../../core/widgets/custom_button.dart';
import '../../../core/widgets/custom_text_field.dart';
import '../../../consent/consent_page.dart';

const String kCurrentConsentVersion = '1.0';

class _ClinicConsentInfo {
  final String name;
  final String address;
  final String contact;
  final String grievanceOfficer;
  final String grievanceEmail;
  final String grievancePhone;

  const _ClinicConsentInfo({
    required this.name,
    required this.address,
    required this.contact,
    required this.grievanceOfficer,
    required this.grievanceEmail,
    required this.grievancePhone,
  });

  static const _fallback = _ClinicConsentInfo(
    name: 'Your Clinic',
    address: '—',
    contact: '—',
    grievanceOfficer: 'Clinic Grievance Officer',
    grievanceEmail: 'grievance@example.com',
    grievancePhone: '—',
  );

  factory _ClinicConsentInfo.fromClinicDoc(
    Map<String, dynamic> data, {
    required String clinicId,
  }) {
    String s(String key, String fallback) {
      final v = data[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      return fallback;
    }

    return _ClinicConsentInfo(
      name: s('name', 'Your Clinic'),
      address: s('address', '—'),
      contact: s('contact', s('phone', '—')),
      grievanceOfficer: s(
        'grievanceOfficerName',
        'Clinic Grievance Officer',
      ),
      grievanceEmail: s(
        'grievanceOfficerEmail',
        'grievance@example.com',
      ),
      grievancePhone: s('grievanceOfficerPhone', '—'),
    );
  }

  static const fallback = _fallback;
}

class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _dob = TextEditingController();

  DateTime? _dobDate;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _dob.dispose();
    super.dispose();
  }

  bool get _isMinor {
    final d = _dobDate;
    if (d == null) return false;

    final now = DateTime.now();
    var age = now.year - d.year;

    if (now.month < d.month ||
        (now.month == d.month && now.day < d.day)) {
      age--;
    }

    return age < 18;
  }

  Future<void> _pickDob() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dobDate ??
          DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(now.year - 120),
      lastDate: now,
      helpText: 'Select date of birth',
    );

    if (picked == null || !mounted) return;

    setState(() {
      _dobDate = picked;
      _dob.text = '${picked.year.toString().padLeft(4, '0')}-'
          '${picked.month.toString().padLeft(2, '0')}-'
          '${picked.day.toString().padLeft(2, '0')}';
    });
  }

  String _normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');

    if (digits.length == 12 && digits.startsWith('91')) {
      return digits.substring(2);
    }
    if (digits.length == 11 && digits.startsWith('0')) {
      return digits.substring(1);
    }

    return digits;
  }

  String _maskPhone(String p) {
    if (p.length <= 4) return '****';
    return '...${p.substring(p.length - 4)}';
  }

  String _maskEmail(String e) {
    if (e.isEmpty) return '—';

    final at = e.indexOf('@');
    if (at <= 0) return e;
    if (at <= 2) return '***@${e.substring(at + 1)}';

    return '${e.substring(0, 2)}***@${e.substring(at + 1)}';
  }

  // ===========================================================================
  // CONSENT — stored on the patient / lab-customer doc, not users/{uid}
  // ===========================================================================

  Future<ConsentRecord?> _collectConsent({
    required _ClinicConsentInfo clinicInfo,
    required String patientCollection,
    required String patientDocId,
  }) async {
    if (!mounted) return null;

    return Navigator.of(context).push<ConsentRecord>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ConsentPage(
          clinicName: clinicInfo.name,
          clinicAddress: clinicInfo.address,
          clinicContact: clinicInfo.contact,
          grievanceOfficer: clinicInfo.grievanceOfficer,
          grievanceEmail: clinicInfo.grievanceEmail,
          grievancePhone: clinicInfo.grievancePhone,
          noticeVersion: kCurrentConsentVersion,
          requireScrollToEnd: true,
          isMinor: _isMinor,
          dateOfBirth: _dob.text.isEmpty ? null : _dob.text,
          onConsentGiven: (record) => _saveConsentToPatient(
            patientCollection: patientCollection,
            patientDocId: patientDocId,
            record: record,
          ),
        ),
      ),
    );
  }

  Future<void> _saveConsentToPatient({
    required String patientCollection,
    required String patientDocId,
    required ConsentRecord record,
  }) async {
    await FirebaseAuth.instance.currentUser?.getIdToken(true);

    final db = FirebaseFirestore.instance;
    final docRef = db.collection(patientCollection).doc(patientDocId);
    final auditRef = docRef.collection('consent_records').doc();

    final batch = db.batch();

    batch.update(docRef, {
      'consent_status': true,
      'consent_version': record.noticeVersion,
      'consent_accepted_purposes': record.acceptedPurposes,
      'consent_updated_at': FieldValue.serverTimestamp(),
      'is_minor': record.isMinorConsent,
      if (record.guardianName != null)
        'guardian_name': record.guardianName,
      if (record.guardianRelationship != null)
        'guardian_relationship': record.guardianRelationship,
    });

    batch.set(auditRef, {
      ...record.toMap(),
      'timestamp': FieldValue.serverTimestamp(),
      'platform': defaultTargetPlatform.name,
    });

    await batch.commit();
  }

  // ===========================================================================
  // SIGN-UP FLOW
  // ===========================================================================

  Future<void> _signUp() async {
    if (_name.text.trim().isEmpty ||
        _email.text.trim().isEmpty ||
        _phone.text.trim().isEmpty) {
      setState(() => _error = 'Please fill all fields');
      return;
    }

    if (_dobDate == null) {
      setState(
        () => _error = 'Please enter the patient\'s date of birth',
      );
      return;
    }

    if (_password.text.length < 6) {
      setState(
        () => _error = 'Password must be at least 6 characters',
      );
      return;
    }

    if (_password.text != _confirmPassword.text) {
      setState(() => _error = 'Passwords do not match');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    final normalizedEmail = _email.text.trim().toLowerCase();
    final normalizedPhone = _normalizePhone(_phone.text);
    final db = FirebaseFirestore.instance;

    // Step 1 — Auth account
    UserCredential? cred;

    try {
      cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: _password.text,
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = switch (e.code) {
          'email-already-in-use' =>
            'This email is already registered. Try signing in.',
          'weak-password' => 'Password must be at least 6 characters.',
          'invalid-email' => 'Please enter a valid email.',
          _ => e.message ?? 'Sign up failed',
        };
      });
      return;
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = 'Sign up failed: $e';
      });
      return;
    }

    final uid = cred.user!.uid;

    // Force a fresh token before the first Firestore write.
    await cred.user!.getIdToken(true);

    try {
      // 2a. Owner
      final ownerSnap = await db
          .collection('clinics')
          .where('ownerEmail', isEqualTo: normalizedEmail)
          .limit(1)
          .get();

      if (ownerSnap.docs.isNotEmpty) {
        final clinicDoc = ownerSnap.docs.first;
        final clinicId = clinicDoc.id;
        final clinicData = clinicDoc.data();

        await clinicDoc.reference.update({
          'ownerUserId': uid,
          'ownerClaimedAt': FieldValue.serverTimestamp(),
        });

        await db.collection('users').doc(uid).set({
          'name': _name.text.trim(),
          'email': normalizedEmail,
          'phone': normalizedPhone,
          'dateOfBirth': _dob.text,
          'role': 'owner',
          'clinicId': clinicId,
          'clinicCode': clinicData['clinicCode'],
          'clinicName': clinicData['name'],
          'orgType': clinicData['orgType'] ?? clinicData['type'],
          'isDoctor': clinicData['ownerIsDoctor'] == true,
          'isLabOwner': clinicData['ownerIsLabOwner'] == true,
          'canPractise': clinicData['ownerIsDoctor'] == true,
          'authUid': uid,
          'active': true,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedByUid': uid,
        });

        if (!mounted) return;
        context.go('/owner');
        return;
      }

      // 2b. Invite
      final inviteSnap = await db
          .collection('invites')
          .where('email', isEqualTo: normalizedEmail)
          .where('status', isEqualTo: 'pending')
          .limit(1)
          .get();

      if (inviteSnap.docs.isNotEmpty) {
        final inviteDoc = inviteSnap.docs.first;
        final invite = inviteDoc.data();
        final role = invite['role'] as String? ?? 'receptionist';
        final clinicId = invite['clinicId'] as String?;
        final inviteOrgType = invite['orgType'] as String?;

        String? clinicCode;
        String? clinicName;
        String? derivedOrgType;

        if (clinicId != null) {
          final clinicDoc =
              await db.collection('clinics').doc(clinicId).get();

          if (clinicDoc.exists) {
            final cData = clinicDoc.data() ?? {};
            clinicCode = cData['clinicCode'] as String?;
            clinicName = cData['name'] as String?;
            derivedOrgType =
                (cData['orgType'] ?? cData['type']) as String?;
          }
        }

        await db.collection('users').doc(uid).set({
          'name': invite['name'] ?? _name.text.trim(),
          'email': normalizedEmail,
          'phone': normalizedPhone.isNotEmpty
              ? normalizedPhone
              : (invite['phone'] ?? ''),
          'dateOfBirth': _dob.text,
          'role': role,
          'clinicId': clinicId,
          'clinicCode': clinicCode,
          'clinicName': clinicName,
          'orgType': inviteOrgType ?? derivedOrgType ?? 'clinic',
          'isDoctor': role == 'doctor',
          'isLabOwner': false,
          'canPractise': role == 'doctor',
          'specialization': invite['specialization'],
          'authUid': uid,
          'active': true,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedByUid': uid,
        });

        await inviteDoc.reference.update({
          'status': 'accepted',
          'acceptedAt': FieldValue.serverTimestamp(),
          'acceptedByUserId': uid,
        });

        if (!mounted) return;
        _routeByRole(_roleFromString(role));
        return;
      }

      // 2c. Clinic patient — CONSENT GATE
      final patientSnap = await db
          .collection('patients')
          .where('email', isEqualTo: normalizedEmail)
          .limit(1)
          .get();

      if (patientSnap.docs.isNotEmpty) {
        final patientDoc = patientSnap.docs.first;
        final patientData = patientDoc.data();
        final clinicId = patientData['clinicId'] as String?;

        String? clinicCode;
        String? clinicName;
        var clinicInfo = _ClinicConsentInfo.fallback;

        if (clinicId != null) {
          final clinicDoc =
              await db.collection('clinics').doc(clinicId).get();

          if (clinicDoc.exists) {
            final cData = clinicDoc.data() ?? {};
            clinicCode = cData['clinicCode'] as String?;
            clinicName = cData['name'] as String?;
            clinicInfo = _ClinicConsentInfo.fromClinicDoc(
              cData,
              clinicId: clinicId,
            );
          }
        }

        // users/{uid} — auth link only
        await db.collection('users').doc(uid).set({
          'name': patientData['fullName'] ?? _name.text.trim(),
          'email': normalizedEmail,
          'phone': patientData['phone'] ?? normalizedPhone,
          'dateOfBirth': _dob.text,
          'isMinor': _isMinor,
          'role': 'patient',
          'clinicId': clinicId,
          'clinicCode': clinicCode,
          'clinicName': clinicName,
          'linkedPatientDocId': patientDoc.id,
          'authUid': uid,
          'active': true,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedByUid': uid,
        });

        // Link userId BEFORE consent.
        await patientDoc.reference.update({
          'userId': uid,
          'appRegisteredAt': FieldValue.serverTimestamp(),
          'dateOfBirth': _dob.text,
        });

        final consent = await _collectConsent(
          clinicInfo: clinicInfo,
          patientCollection: 'patients',
          patientDocId: patientDoc.id,
        );

        if (consent == null) {
          await _rollbackAuth(cred);
          if (!mounted) return;

          setState(() {
            _loading = false;
            _error = 'You must give consent to create your account. '
                'You can try again when you are ready.';
          });
          return;
        }

        if (!mounted) return;
        context.go('/patient');
        return;
      }

      // 2d. Lab customer — CONSENT GATE
      var labCustomerSnap = await db
          .collection('labCustomers')
          .where('phone', isEqualTo: normalizedPhone)
          .limit(5)
          .get();

      if (labCustomerSnap.docs.isEmpty && normalizedEmail.isNotEmpty) {
        labCustomerSnap = await db
            .collection('labCustomers')
            .where('email', isEqualTo: normalizedEmail)
            .limit(5)
            .get();
      }

      if (labCustomerSnap.docs.isNotEmpty) {
        final matched = labCustomerSnap.docs.first;
        final data = matched.data();
        final matchedName = (data['fullName'] ?? '').toString();
        final matchedPhone = (data['phone'] ?? '').toString();
        final matchedEmail = (data['email'] ?? '').toString();
        final labClinicId = (data['labClinicId'] ?? '').toString();

        String? labName;
        var labInfo = _ClinicConsentInfo.fallback;

        if (labClinicId.isNotEmpty) {
          final labDoc =
              await db.collection('clinics').doc(labClinicId).get();

          if (labDoc.exists) {
            final lData = labDoc.data() ?? {};
            labName = lData['name'] as String?;
            labInfo = _ClinicConsentInfo.fromClinicDoc(
              lData,
              clinicId: labClinicId,
            );
          }
        }

        if (!mounted) return;

        final confirmed = await _confirmLabCustomerMatch(
          name: matchedName,
          phone: matchedPhone,
          email: matchedEmail,
          labName: labName ?? 'a lab',
        );

        if (confirmed != true) {
          await _rollbackAuth(cred);
          if (!mounted) return;

          setState(() {
            _loading = false;
            _error = "The record we found doesn't match you. Please contact "
                'your lab to correct your phone or email, then try again.';
          });
          return;
        }

        final displayPatientId = data['displayPatientId'] as String?;

        String? labCode;

        if (labClinicId.isNotEmpty) {
          final labDoc =
              await db.collection('clinics').doc(labClinicId).get();

          if (labDoc.exists) {
            labCode = labDoc.data()?['clinicCode'] as String?;
          }
        }

        // users/{uid} — auth link only
        await db.collection('users').doc(uid).set({
          'name': matchedName.isEmpty ? _name.text.trim() : matchedName,
          'email': normalizedEmail,
          'phone': matchedPhone.isEmpty ? normalizedPhone : matchedPhone,
          'dateOfBirth': _dob.text,
          'isMinor': _isMinor,
          'role': 'patient',
          'clinicId': labClinicId.isEmpty ? null : labClinicId,
          'clinicCode': labCode,
          'clinicName': labName,
          'linkedLabCustomerDocId': matched.id,
          'linkedDisplayPatientId': displayPatientId,
          'authUid': uid,
          'active': true,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedByUid': uid,
        });

        // Link BEFORE consent.
        final linkBatch = db.batch();

        for (final doc in labCustomerSnap.docs) {
          linkBatch.update(doc.reference, {
            'linkedUserUid': uid,
            'linkedAt': FieldValue.serverTimestamp(),
          });
        }

        await linkBatch.commit();

        final consent = await _collectConsent(
          clinicInfo: labInfo,
          patientCollection: 'labCustomers',
          patientDocId: matched.id,
        );

        if (consent == null) {
          await _rollbackAuth(cred);
          if (!mounted) return;

          setState(() {
            _loading = false;
            _error = 'You must give consent to create your account. '
                'You can try again when you are ready.';
          });
          return;
        }

        if (!mounted) return;
        context.go('/patient');
        return;
      }

      // 2e. No match
      await _rollbackAuth(cred);

      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = 'This email or phone is not registered with any clinic '
            'or lab. Ask your clinic or lab to add you, or use the '
            'contact details they registered for you.';
      });
    } catch (e) {
      debugPrint('[SIGNUP] failed after auth creation: $e');
      await _rollbackAuth(cred);

      if (!mounted) return;

      setState(() {
        _loading = false;
        _error = 'Sign up failed: $e';
      });
    }
  }

  Future<bool?> _confirmLabCustomerMatch({
    required String name,
    required String phone,
    required String email,
    required String labName,
  }) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(24),
        ),
      ),
      builder: (sheetContext) {
        final sheetColors = Theme.of(sheetContext).colorScheme;
        final sheetTheme = Theme.of(sheetContext);

        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              MediaQuery.of(sheetContext).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: sheetColors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.person_search_rounded,
                        color: sheetColors.onPrimaryContainer,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'We found a record for you',
                        style: sheetTheme.textTheme.titleLarge?.copyWith(
                          color: sheetColors.onSurface,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Please confirm this is your record before we link it to your '
                  'account. This helps keep your medical data safe.',
                  style: sheetTheme.textTheme.bodyMedium?.copyWith(
                    color: sheetColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: sheetColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: sheetColors.outlineVariant,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _matchRow(sheetContext, 'Name', name.isEmpty ? '—' : name),
                      const SizedBox(height: 8),
                      _matchRow(sheetContext, 'Phone', _maskPhone(phone)),
                      const SizedBox(height: 8),
                      _matchRow(sheetContext, 'Email', _maskEmail(email)),
                      const SizedBox(height: 8),
                      _matchRow(sheetContext, 'Lab', labName),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'If any of the above is wrong, contact the lab to correct it '
                  'before signing up.',
                  style: sheetTheme.textTheme.bodySmall?.copyWith(
                    color: sheetColors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Yes, this is me'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: sheetColors.primary,
                    foregroundColor: sheetColors.onPrimary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => Navigator.of(sheetContext).pop(false),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: sheetColors.error,
                    side: BorderSide(color: sheetColors.error),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('No, this is not my record'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _matchRow(
    BuildContext context,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _rollbackAuth(UserCredential? cred) async {
    final user = cred?.user;
    if (user == null) return;

    try {
      await user.delete();
      debugPrint('[SIGNUP] rolled back auth user ${user.uid}');
    } catch (e) {
      debugPrint('[SIGNUP] delete() failed: $e — falling back to signOut');

      try {
        await FirebaseAuth.instance.signOut();
      } catch (e2) {
        debugPrint('[SIGNUP] signOut() also failed: $e2');
      }
    }
  }

  UserRole _roleFromString(String r) {
    switch (r) {
      case 'owner':
        return UserRole.owner;
      case 'receptionist':
        return UserRole.receptionist;
      case 'doctor':
        return UserRole.doctor;
      case 'nurse':
        return UserRole.nurse;
      case 'lab':
        return UserRole.lab;
      case 'admin':
        return UserRole.admin;
      case 'patient':
        return UserRole.patient;
      default:
        return UserRole.unknown;
    }
  }

  void _routeByRole(UserRole role) {
    switch (role) {
      case UserRole.owner:
        context.go('/owner');
        break;
      case UserRole.receptionist:
        context.go('/reception');
        break;
      case UserRole.doctor:
        context.go('/doctor');
        break;
      case UserRole.nurse:
        context.go('/nurse');
        break;
      case UserRole.lab:
        context.go('/lab');
        break;
      case UserRole.patient:
        context.go('/patient');
        break;
      default:
        context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minorHint = _isMinor;

    return Scaffold(
      backgroundColor: colors.surface,
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: colors.surface,
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 10),
                Row(
                  children: [
                    IconButton(
                      onPressed: () => context.go('/login'),
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Create an account',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'For clinic owners, staff, registered patients, and lab customers',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 32),

                CustomTextField(
                  controller: _name,
                  label: minorHint ? 'Patient (child) name' : 'Full Name',
                  hint: 'e.g. Anita Rao',
                  icon: Icons.person_outline_rounded,
                ),
                const SizedBox(height: 20),
                CustomTextField(
                  controller: _email,
                  label: 'Email',
                  hint: 'you@clinic.com',
                  icon: Icons.alternate_email_rounded,
                  keyboardType: TextInputType.emailAddress,
                ),
                const SizedBox(height: 20),
                CustomTextField(
                  controller: _phone,
                  label: 'Phone',
                  hint: '+91 98xxxxxxxx',
                  icon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                ),
                const SizedBox(height: 20),

                InkWell(
                  onTap: _pickDob,
                  borderRadius: BorderRadius.circular(12),
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Date of Birth',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.cake_outlined),
                    ).copyWith(
                      labelText: minorHint
                          ? 'Date of Birth (required for guardian consent)'
                          : 'Date of Birth',
                    ),
                    child: Text(
                      _dobDate == null ? 'Select date' : _dob.text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 15,
                        color: _dobDate == null
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                    ),
                  ),
                ),

                if (minorHint) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.tertiaryContainer,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.tertiary.withOpacity(.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.family_restroom,
                          color: colors.onTertiaryContainer,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'This patient is under 18. A parent or lawful '
                            'guardian will need to give consent on the next '
                            'screen.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onTertiaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 20),
                CustomTextField(
                  controller: _password,
                  label: 'Password',
                  hint: 'Min 6 characters',
                  icon: Icons.lock_outline_rounded,
                  obscure: true,
                ),
                const SizedBox(height: 20),
                CustomTextField(
                  controller: _confirmPassword,
                  label: 'Confirm Password',
                  hint: 'Re-enter password',
                  icon: Icons.lock_outline_rounded,
                  obscure: true,
                ),

                if (_error != null) ...[
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.error.withOpacity(.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: colors.onErrorContainer,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 28),
                CustomButton(
                  label: 'Create Account',
                  loading: _loading,
                  onPressed: _signUp,
                  icon: Icons.arrow_forward_rounded,
                ),

                const SizedBox(height: 24),
                Center(
                  child: TextButton(
                    onPressed: () => context.go('/login'),
                    child: Text(
                      'Already have an account? Sign in',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
