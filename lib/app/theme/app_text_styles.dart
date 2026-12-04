import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTextStyles {
  AppTextStyles._();

  // Pure typography. Apply color via Theme.of(context).colorScheme.onSurface
  // or Theme.of(context).textTheme.* when rendering.

  static final TextStyle h1 = GoogleFonts.inter(
    fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5);
  static final TextStyle h2 = GoogleFonts.inter(
    fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.3);
  static final TextStyle h3 = GoogleFonts.inter(
    fontSize: 18, fontWeight: FontWeight.w600);
  static final TextStyle body = GoogleFonts.inter(
    fontSize: 14, fontWeight: FontWeight.w400);
  static final TextStyle bodyMuted = GoogleFonts.inter(
    fontSize: 14, fontWeight: FontWeight.w400);
  static final TextStyle caption = GoogleFonts.inter(
    fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.2);
  static final TextStyle button = GoogleFonts.inter(
    fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0.2);
  static final TextStyle label = GoogleFonts.inter(
    fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.6);
}