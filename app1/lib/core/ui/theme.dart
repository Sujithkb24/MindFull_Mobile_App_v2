import 'package:flutter/material.dart';
import 'tokens.dart';
import 'typography.dart';

ThemeData buildTheme(Brightness b, Locale l) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(seedColor: Tokens.iris, brightness: b)
      .copyWith(
        primary: dark ? Tokens.irisDark : Tokens.iris,
        onPrimary: Colors.white,
        surface: dark ? Tokens.cardDark : Tokens.cardLight,
        onSurface: dark ? Tokens.inkDark : Tokens.inkLight,
        secondary: Tokens.surfaceSoft,
        onSecondary: Tokens.primaryDark,
        surfaceContainerHighest: dark
            ? const Color(0xFF232A3B)
            : Tokens.surfaceSoft,
      );
  final ink = scheme.onSurface;
  TextStyle c(TextStyle s, double o) =>
      s.copyWith(color: ink.withValues(alpha: o));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? Tokens.bgDark : Tokens.bgLight,
    textTheme: TextTheme(
      displayMedium: c(AppTypography.display(l), 1),
      titleLarge: c(AppTypography.title(l), 1),
      titleMedium: c(AppTypography.label(l), 1),
      labelLarge: c(AppTypography.label(l), 1),
      bodyLarge: c(AppTypography.body(l), 0.82),
      bodyMedium: c(AppTypography.body(l), 0.82),
      bodySmall: c(AppTypography.caption(l), 0.7),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tokens.rCard),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF232A3B) : Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tokens.rInput),
        borderSide: BorderSide(color: ink.withValues(alpha: 0.08)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tokens.rInput),
        borderSide: BorderSide(color: ink.withValues(alpha: 0.08)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tokens.rInput),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      labelStyle: AppTypography.label(
        l,
      ).copyWith(color: ink.withValues(alpha: 0.8), fontSize: 14),
      hintStyle: AppTypography.body(l).copyWith(color: Tokens.placeholder),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: dark ? Tokens.bgDark : Tokens.bgLight,
      foregroundColor: ink,
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: AppTypography.title(l).copyWith(color: ink, fontSize: 20),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: dark ? Tokens.cardDark : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Tokens.rSheet),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
