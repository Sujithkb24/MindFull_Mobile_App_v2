import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Modern Poppins typography for a clean, friendly feel.
class AppTypography {
  static TextStyle display(Locale l) => _s(l, 30, 38, weight: FontWeight.w700);
  static TextStyle title(Locale l) => _s(l, 22, 30, weight: FontWeight.w600);
  static TextStyle label(Locale l) => _s(l, 15, 22, weight: FontWeight.w600);
  static TextStyle body(Locale l) => _s(l, 15, 24, weight: FontWeight.w400);
  static TextStyle caption(Locale l) => _s(l, 12, 18, weight: FontWeight.w400);

  static TextStyle _s(
    Locale l,
    double size,
    double line, {
    required FontWeight weight,
  }) {
    // Poppins works well for Latin; fall back gracefully for Indic scripts.
    final base = GoogleFonts.poppins(
      fontSize: size,
      height: line / size,
      fontWeight: weight,
      letterSpacing: size >= 22 ? -0.2 : 0,
    );
    return base.copyWith(
      fontFamilyFallback: const [
        'Noto Sans Devanagari',
        'Noto Sans Kannada',
        'sans-serif',
      ],
    );
  }
}
