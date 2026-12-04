import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  // ── DARK (your existing palette) ─────────────────────────────
  static const Color background = Color(0xFF070B14);
  static const Color surface = Color(0xFF0F1624);
  static const Color surfaceElevated = Color(0xFF162033);
  static const Color cardBorder = Color(0xFF1F2A44);

  static const Color primary = Color(0xFF00D4B8);
  static const Color primaryDark = Color(0xFF00A88F);
  static const Color secondary = Color(0xFF6C8BFF);
  static const Color accent = Color(0xFFFFB020);

  static const Color success = Color(0xFF2ED47A);
  static const Color warning = Color(0xFFFFA940);
  static const Color error = Color(0xFFFF5C5C);
  static const Color info = Color(0xFF4FC3F7);

  static const Color patientAccent = Color(0xFF00D4B8);
  static const Color receptionAccent = Color(0xFF6C8BFF);
  static const Color doctorAccent = Color(0xFFFF6B9D);
  static const Color labAccent = Color(0xFFFFB020);
  static const Color nurseAccent = Color(0xFF8B5CF6);

  static const Color textPrimary = Color(0xFFF5F7FA);
  static const Color textSecondary = Color(0xFF9BA5B7);
  static const Color textMuted = Color(0xFF5C6984);

  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF00D4B8), Color(0xFF00A88F)],
    begin: Alignment.topLeft, end: Alignment.bottomRight);

  static const LinearGradient cardGradient = LinearGradient(
    colors: [Color(0xFF162033), Color(0xFF0F1624)],
    begin: Alignment.topLeft, end: Alignment.bottomRight);

  static const LinearGradient bgGradient = LinearGradient(
    colors: [Color(0xFF070B14), Color(0xFF0B1220)],
    begin: Alignment.topCenter, end: Alignment.bottomCenter);

  // ── LIGHT (screenshot-matched) ───────────────────────────────
  static const Color lBackground = Color(0xFFFFFFFF);
  static const Color lSurface = Color(0xFFFFFFFF);
  static const Color lSurfaceElevated = Color(0xFFF5F7FA);
  static const Color lCardBorder = Color(0xFFEEF1F6);

  static const Color lPrimary = Color(0xFF4B8CF6);       // banner blue
  static const Color lPrimaryDark = Color(0xFF3574E0);
  static const Color lSecondary = Color(0xFF6C8BFF);
  static const Color lAccent = Color(0xFFFFB020);

  static const Color lSuccess = Color(0xFF2ED47A);
  static const Color lWarning = Color(0xFFFFA940);
  static const Color lError = Color(0xFFFF5C5C);
  static const Color lInfo = Color(0xFF3B82F6);

  static const Color lPatientAccent = Color(0xFF4B8CF6);
  static const Color lReceptionAccent = Color(0xFF6C8BFF);
  static const Color lDoctorAccent = Color(0xFFDB2777);
  static const Color lLabAccent = Color(0xFFFFB020);
  static const Color lNurseAccent = Color(0xFF8B5CF6);

  static const Color lTextPrimary = Color(0xFF1E1E1E);
  static const Color lTextSecondary = Color(0xFF6B7280);
  static const Color lTextMuted = Color(0xFF9AA3B2);

  // screenshot pills
  static const Color walkInBg = Color(0xFFE0F2FE);
  static const Color walkInText = Color(0xFF0284C7);
  static const Color rxBg = Color(0xFFFCE7F3);
  static const Color rxText = Color(0xFFDB2777);
  static const Color symptomBlue = Color(0xFF3B82F6);

  static const LinearGradient bannerGradient = LinearGradient(
    colors: [Color(0xFF6DA4FF), Color(0xFF4B8CF6)],
    begin: Alignment.topLeft, end: Alignment.bottomRight);

  static const LinearGradient lPrimaryGradient = LinearGradient(
    colors: [Color(0xFF6DA4FF), Color(0xFF4B8CF6)],
    begin: Alignment.topLeft, end: Alignment.bottomRight);


  // THEME-AWARE COLOURS

  static Color backgroundFor(BuildContext context) =>
      Theme.of(context).scaffoldBackgroundColor;

  static Color surfaceFor(BuildContext context) =>
      Theme.of(context).colorScheme.surface;

  static Color textPrimaryFor(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface;

  static Color textSecondaryFor(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;

  static Color borderFor(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant;

  static Color primaryFor(BuildContext context) =>
      Theme.of(context).colorScheme.primary;

  static Color errorFor(BuildContext context) =>
      Theme.of(context).colorScheme.error;

}