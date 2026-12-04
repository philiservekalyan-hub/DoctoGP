
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

// Core
import '../core/models/user_model.dart';
import '../core/services/auth_service.dart';

// Authentication
import '../features/auth/presentation/login_screen.dart';
import '../features/auth/presentation/signup_screen.dart';
import '../features/auth/presentation/splash_screen.dart';

// Admin
import '../features/admin/presentation/admin_shell.dart';
import '../features/admin/presentation/create_clinic_screen.dart';

// Doctor
import '../features/doctor/presentation/doctor_shell.dart';
import '../features/owner/presentation/doctor_owner_dashboard.dart';

// Patient
import '../features/patient/presentation/patient_shell.dart';

// Nurse
import '../features/nurse/presentation/nurse_shell.dart';

// Receptionist
import '../features/receptionist/presentation/receptionist_shell.dart';
import '../features/receptionist/presentation/clinic_settings_screen.dart';

// Lab
import '../features/lab/presentation/lab_dashboard.dart';
import '../features/lab/presentation/lab_receptionist_dashboard.dart';
import '../features/lab/presentation/lab_shell.dart';
import '../features/lab/presentation/lab_owner_dashboard.dart';

// Chemist
import '../features/chemist/presentation/chemist_dashboard.dart';

// Subscription
import '../features/subscription/widgets/subscription_checkout_screen.dart';

// Partner module
import '../features/partner/partner_shell.dart';
import '../features/partner/capture_page.dart';
import '../features/partner/lead_detail_page.dart';
import '../features/partner/quote_entry_page.dart';
import '../features/partner/quote_status_page.dart';
import '../features/partner/notification_page.dart';
import '../features/partner/sync_status_page.dart';

// ================================================================
// PROVIDERS
// ================================================================

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService();
});

final authStateProvider = StreamProvider<User?>((ref) {
  return FirebaseAuth.instance.authStateChanges();
});

final currentUserProvider = FutureProvider<UserModel?>((ref) async {
  User? authState;

  try {
    authState = await ref
        .watch(authStateProvider.future)
        .timeout(const Duration(seconds: 5));
  } on TimeoutException catch (e) {
    debugPrint('[currentUserProvider] Auth timeout: $e');
    return null;
  } catch (e) {
    debugPrint('[currentUserProvider] Auth error: $e');
    return null;
  }

  if (authState == null) return null;

  try {
    final email = authState.email?.trim().toLowerCase();

    if (email == null || email.isEmpty) return null;

    final doc = await FirebaseFirestore.instance
        .collection('users')
        .where('email', isEqualTo: email)
        .limit(1)
        .get()
        .timeout(const Duration(seconds: 6));

    if (doc.docs.isEmpty) return null;

    final d = doc.docs.first;

    return UserModel.fromMap(d.id, d.data());
  } on TimeoutException catch (e) {
    debugPrint('[currentUserProvider] User lookup timeout: $e');
    return null;
  } catch (e) {
    debugPrint('[currentUserProvider] User lookup error: $e');
    return null;
  }
});

// ================================================================
// ROLE-BASED LANDING PAGE
// ================================================================

Future<String> _landingForUser(UserModel user) async {
  switch (user.role) {
    case UserRole.patient:
      return '/patient';

    case UserRole.owner:
      if (user.orgType == 'lab') return '/lab';

      if (user.orgType == 'clinic') {
        return '/doctor/owner';
      }

      if (user.clinicId == null || user.clinicId!.isEmpty) {
        return '/doctor/owner';
      }

      try {
        final org = await FirebaseFirestore.instance
            .collection('clinics')
            .doc(user.clinicId)
            .get();

        if (org.data()?['type'] == 'lab') {
          return '/lab';
        }
      } catch (e) {
        debugPrint('[Router] Owner organization lookup: $e');
      }

      return '/doctor/owner';

    case UserRole.doctor:
      return '/doctor';

    case UserRole.nurse:
      return '/nurse';

    case UserRole.lab:
      return '/lab';

    case UserRole.admin:
      return '/admin';

    case UserRole.receptionist:
      if (user.orgType == 'lab') return '/lab-reception';

      if (user.orgType == 'clinic') return '/reception';

      if (user.clinicId == null || user.clinicId!.isEmpty) {
        return '/reception';
      }

      try {
        final org = await FirebaseFirestore.instance
            .collection('clinics')
            .doc(user.clinicId)
            .get();

        if (org.data()?['type'] == 'lab') {
          return '/lab-reception';
        }
      } catch (e) {
        debugPrint('[Router] Receptionist organization lookup: $e');
      }

      return '/reception';

    case UserRole.chemist:
      return '/chemist';
    case UserRole.partner:
      return '/today';	
   
    default:
      return '/login';
  }
}

// ================================================================
// SINGLE APPLICATION ROUTER
// ================================================================

final routerProvider = Provider<GoRouter>((ref) {

  // Firebase authentication listener.
  // Refreshes redirects immediately on login/logout.

  final authListenable =
      ValueNotifier<User?>(FirebaseAuth.instance.currentUser);

  final subscription = FirebaseAuth.instance.authStateChanges().listen(
    (user) {
      authListenable.value = user;
    },
  );

  ref.onDispose(() {
    subscription.cancel();
    authListenable.dispose();
  });

  return GoRouter(
    initialLocation: '/',
    refreshListenable: authListenable,

    // ============================================================
    // GLOBAL REDIRECT / AUTHENTICATION
    // ============================================================

    redirect: (context, state) async {
      final location = state.matchedLocation;

      final isPublic =
          location == '/' ||
          location == '/login' ||
          location == '/signup';

      // Immediately redirect after logout.
      if (FirebaseAuth.instance.currentUser == null) {
        return isPublic ? null : '/login';
      }

      final user = await ref.read(currentUserProvider.future);

      if (user == null) {
        return isPublic ? null : '/login';
      }

      // Block inactive accounts.
      if (user.active == false) {
        await FirebaseAuth.instance.signOut();
        return '/login';
      }

      // Logged-in users should not return to login/signup.
      if (isPublic) {
        return await _landingForUser(user);
      }

      // Receptionist clinic/lab route protection.
      if (user.role == UserRole.receptionist) {
        final landing = await _landingForUser(user);

        if (landing == '/lab-reception' &&
            location.startsWith('/reception')) {
          return '/lab-reception';
        }

        if (landing == '/reception' &&
            location.startsWith('/lab-reception')) {
          return '/reception';
        }
      }

      return null;
    },

    // ============================================================
    // APPLICATION ROUTES
    // ============================================================

    routes: [

      // ----------------------------------------------------------
      // AUTHENTICATION
      // ----------------------------------------------------------

      GoRoute(
        path: '/',
        builder: (_, __) => const SplashScreen(),
      ),

      GoRoute(
        path: '/login',
        builder: (_, __) => const LoginScreen(),
      ),

      GoRoute(
        path: '/signup',
        builder: (_, __) => const SignupScreen(),
      ),

      // ----------------------------------------------------------
      // PATIENT
      // ----------------------------------------------------------

      GoRoute(
        path: '/patient',
        builder: (_, __) => const PatientShell(),
      ),

      // ----------------------------------------------------------
      // DOCTOR
      // ----------------------------------------------------------

      GoRoute(
        path: '/doctor',
        builder: (_, __) => const DoctorShell(),
      ),

      GoRoute(
        path: '/doctor/owner',
        builder: (_, __) => const DoctorOwnerDashboard(),
      ),

      GoRoute(
        path: '/owner',
        builder: (_, __) => const DoctorOwnerDashboard(),
      ),

      // ----------------------------------------------------------
      // NURSE
      // ----------------------------------------------------------

      GoRoute(
        path: '/nurse',
        builder: (_, __) => const NurseShell(),
      ),

      // ----------------------------------------------------------
      // RECEPTIONIST
      // ----------------------------------------------------------

      GoRoute(
        path: '/reception',
        builder: (_, __) => const ReceptionistShell(),
      ),

      GoRoute(
        path: '/clinic-settings',
        builder: (_, __) => const ClinicSettingsScreen(),
      ),

      // ----------------------------------------------------------
      // LAB
      // ----------------------------------------------------------

      GoRoute(
        path: '/lab',
        builder: (_, __) => const LabShell(),
      ),

      GoRoute(
        path: '/lab/tech',
        builder: (_, __) => const LabDashboard(),
      ),

      GoRoute(
        path: '/lab-reception',
        builder: (_, __) => const LabReceptionistDashboard(),
      ),

      GoRoute(
        path: '/lab-owner',
        builder: (_, __) => const LabOwnerDashboard(),
      ),

      // ----------------------------------------------------------
      // CHEMIST
      // ----------------------------------------------------------

      GoRoute(
        path: '/chemist',
        builder: (_, __) => const ChemistDashboard(),
      ),

      // ----------------------------------------------------------
      // ADMIN
      // ----------------------------------------------------------

      GoRoute(
        path: '/admin',
        builder: (_, __) => const AdminShell(),
      ),

      GoRoute(
        path: '/admin/create-clinic',
        builder: (_, __) => const CreateClinicScreen(),
      ),

      // ----------------------------------------------------------
      // SUBSCRIPTION
      // ----------------------------------------------------------

      GoRoute(
        path: '/subscription/checkout',
        builder: (context, state) {
          final q = state.uri.queryParameters;

          return SubscriptionCheckoutScreen(
            entityType: q['entityType'] ?? '',
            entityId: q['entityId'] ?? '',
            planType: q['planType'] ?? '',
          );
        },
      ),

      // ==========================================================
      // PARTNER MODULE
      // ==========================================================

      // TODAY / PARTNER HOME
      GoRoute(
        path: '/today',
        builder: (_, __) => const PartnerShell(currentIndex: 0),
        routes: [
          GoRoute(
            path: 'lead/:id',
            builder: (_, state) {
              return LeadDetailPage(
                leadId: state.pathParameters['id']!,
              );
            },
          ),
        ],
      ),

      // FUNNEL
      GoRoute(
        path: '/funnel',
        builder: (_, __) => const PartnerShell(currentIndex: 1),
      ),

      // CAPTURE
      GoRoute(
        path: '/capture',
        builder: (_, __) => const CapturePage(),
      ),

      // WALLET
      GoRoute(
        path: '/wallet',
        builder: (_, __) => const PartnerShell(currentIndex: 3),
      ),

      // PROFILE
      GoRoute(
        path: '/profile',
        builder: (_, __) => const PartnerShell(currentIndex: 4),
      ),

      // LEAD DETAILS
      GoRoute(
        path: '/lead/:id',
        builder: (_, state) {
          return LeadDetailPage(
            leadId: state.pathParameters['id']!,
          );
        },
      ),

      // NEW QUOTE
      GoRoute(
        path: '/quote/new',
        builder: (_, state) {
          return QuoteEntryPage(
            leadId: state.uri.queryParameters['leadId'] ?? '',
          );
        },
      ),

GoRoute(
  path: '/payment-success',
  redirect: (context, state) async {
    final user = await ref.read(currentUserProvider.future);

    if (user == null) return '/login';

    return await _landingForUser(user);
  },
),

      // QUOTE STATUS
      GoRoute(
        path: '/quote/:id',
        builder: (_, state) {
          return QuoteStatusPage(
            quoteId: state.pathParameters['id']!,
          );
        },
      ),

      // NOTIFICATIONS
      GoRoute(
        path: '/notifications',
        builder: (_, __) => const NotificationsPage(),
      ),

      // SYNC STATUS
      GoRoute(
        path: '/sync',
        builder: (_, __) => const SyncStatusPage(),
      ),
    ],
  );
});
