import 'package:flutter/material.dart';

/// Design tokens (60/30/10 rule, 8-point grid). Change the palette here only.
class Tokens {
  static const iris = Color(0xFF4F6EF7);
  static const irisDark = Color(0xFF8AA2FF);

  static const bgLight = Color(0xFFF7F8FC);
  static const cardLight = Colors.white;
  static const inkLight = Color(0xFF1A1D2B);

  static const bgDark = Color(0xFF0F121B);
  static const cardDark = Color(0xFF1A2030);
  static const inkDark = Color(0xFFF2F3F7);

  static const positiveLight = Color(0xFF3E9B72);
  static const positiveDark = Color(0xFF7FD3AE);
  static const surfaceStrong = Color(0xFFDCE5FF);
  static const surfaceSoft = Color(0xFFEEF2FF);
  static const placeholder = Color(0xFF8A94B8);
  static const mutedBlue = Color(0xFFB8C7FF);
  static const primaryDark = Color(0xFF2F4FD6);

  // spacing
  static const s4 = 4.0,
      s8 = 8.0,
      s12 = 12.0,
      s16 = 16.0,
      s20 = 20.0,
      s24 = 24.0;
  static const s32 = 32.0, s48 = 48.0, s64 = 64.0;

  // radius
  static const rCard = 24.0, rSheet = 32.0, rInput = 16.0, rPill = 999.0;
}

/// Category tints (light, dark).
enum Tint { lavender, sky, peach, sage, butter, support }

extension TintColors on Tint {
  Color color(bool dark) => switch (this) {
    Tint.lavender => dark ? const Color(0xFF263B70) : Tokens.surfaceSoft,
    Tint.sky => dark ? const Color(0xFF20365F) : Tokens.surfaceStrong,
    Tint.peach => dark ? const Color(0xFF263B70) : Tokens.surfaceSoft,
    Tint.sage => dark ? const Color(0xFF20365F) : Tokens.surfaceStrong,
    Tint.butter => dark ? const Color(0xFF263B70) : Tokens.surfaceSoft,
    Tint.support => dark ? const Color(0xFF20365F) : Tokens.surfaceSoft,
  };

  Color onColor(bool dark) => this == Tint.support
      ? (dark ? Tokens.inkDark : Tokens.iris)
      : (dark ? Tokens.inkDark : Tokens.inkLight);
}

bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color accent(BuildContext c) => Theme.of(c).colorScheme.primary;
Color ink(BuildContext c) => Theme.of(c).colorScheme.onSurface;
Color cardColor(BuildContext c) => Theme.of(c).colorScheme.surface;

List<BoxShadow> softShadow(BuildContext c) => const [];

BoxBorder? darkBorder(BuildContext c) =>
    isDark(c) ? Border.all(color: Colors.white.withValues(alpha: 0.08)) : null;
