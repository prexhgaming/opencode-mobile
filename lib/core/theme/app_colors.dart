import 'package:flutter/material.dart';

/// Central colour palette for Opencode.
///
/// The app uses a warm, light palette (beige surfaces + orange accent) for the
/// work areas and an inverted warm-dark palette for the splash / code surfaces.
abstract final class AppColors {
  // --- Light workspace -----------------------------------------------------
  /// Warm light background used behind every screen.
  static const Color background = Color(0xFFFAF6F0);

  /// Card / sheet surface.
  static const Color surface = Color(0xFFFFFFFF);

  /// Slightly tinted surface (toolbars, filter tracks).
  static const Color surfaceMuted = Color(0xFFF5EEE5);

  /// Beige tint used for tiles and dividers.
  static const Color beige = Color(0xFFEFE3D4);

  /// Hairline borders.
  static const Color border = Color(0xFFEDE2D6);

  // --- Accent --------------------------------------------------------------
  /// Primary orange accent.
  static const Color accent = Color(0xFFE4632C);

  /// Soft orange used behind icons and pills.
  static const Color accentSoft = Color(0xFFFDE7DB);

  /// Darker orange for pressed states / links.
  static const Color accentDark = Color(0xFFC24E1F);

  /// Secondary (cool) accent used for the IDE affordances.
  static const Color accentAlt = Color(0xFF3F6E7A);

  /// Soft tint behind the secondary accent.
  static const Color accentAltSoft = Color(0xFFE3EEF0);

  // --- Text ----------------------------------------------------------------
  static const Color textPrimary = Color(0xFF2B2622);
  static const Color textSecondary = Color(0xFF7A6E63);
  static const Color textMuted = Color(0xFFA79A8D);
  static const Color textOnAccent = Color(0xFFFFFFFF);

  // --- Semantic ------------------------------------------------------------
  static const Color danger = Color(0xFFC0392B);
  static const Color dangerSoft = Color(0xFFFBE7E4);
  static const Color success = Color(0xFF3E8E5A);
  static const Color successSoft = Color(0xFFE6F2E9);

  // --- Warm dark (splash, code viewer, chat code) --------------------------
  static const Color splashTop = Color(0xFF211C19);
  static const Color splashBottom = Color(0xFF141110);
  static const Color codeSurface = Color(0xFF241F1C);
  static const Color codeText = Color(0xFFF3E9DF);
  static const Color codeBorder = Color(0xFF3A322D);

  // --- Elevation -----------------------------------------------------------
  /// Very soft ambient shadow used on cards.
  static const Color shadow = Color(0x14000000);

  /// Stronger shadow for raised surfaces (dialogs, FAB-like buttons).
  static const Color shadowStrong = Color(0x1F000000);
}
