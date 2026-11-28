import 'package:flutter/material.dart';

/// Central colour palette for Opencode.
///
/// The app keeps its warm, light canvas — every screen is light. Branding lives
/// in the accent family, which is OpenCode's blue (`#007AFF`), used for primary
/// actions, selection, focus rings and links.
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

  // --- Accent (OpenCode blue) ----------------------------------------------
  /// Primary accent — OpenCode's `#007AFF`.
  static const Color accent = Color(0xFF007AFF);

  /// Soft blue used behind icons, pills and the user's chat bubble.
  static const Color accentSoft = Color(0xFFE8F2FF);

  /// Darker blue for pressed states / links.
  static const Color accentDark = Color(0xFF0062CC);

  /// Secondary accent: a muted slate so it reads as a sibling of the accent
  /// rather than competing with it (it used to be a teal that clashed).
  static const Color accentAlt = Color(0xFF5A6472);

  /// Soft tint behind the secondary accent.
  static const Color accentAltSoft = Color(0xFFEEF1F5);

  // --- Text ----------------------------------------------------------------
  static const Color textPrimary = Color(0xFF2B2622);
  static const Color textSecondary = Color(0xFF7A6E63);
  static const Color textMuted = Color(0xFFA79A8D);
  static const Color textOnAccent = Color(0xFFFFFFFF);

  // --- Semantic ------------------------------------------------------------
  static const Color danger = Color(0xFFC0392B);
  static const Color dangerSoft = Color(0xFFFBE7E4);
  static const Color success = Color(0xFF2E7D4F);
  static const Color successSoft = Color(0xFFE6F2E9);

  // --- Splash --------------------------------------------------------------
  // The splash is light: the app has no dark screens, so a dark launch would
  // flash black before the first frame.
  static const Color splashTop = Color(0xFFFAF6F0);
  static const Color splashBottom = Color(0xFFF5EEE5);

  // --- Code surfaces -------------------------------------------------------
  // Light, not black. Code blocks sit inside light chat bubbles, so a dark slab
  // would break the page; a neutral grey keeps monospace legible.
  static const Color codeSurface = Color(0xFFF6F7F9);
  static const Color codeText = Color(0xFF1F2328);
  static const Color codeBorder = Color(0xFFE3E6EA);

  // --- Elevation -----------------------------------------------------------
  /// Very soft ambient shadow used on cards.
  static const Color shadow = Color(0x14000000);

  /// Stronger shadow for raised surfaces (dialogs, FAB-like buttons).
  static const Color shadowStrong = Color(0x1F000000);
}
