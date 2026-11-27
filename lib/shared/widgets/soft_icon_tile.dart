import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';

/// A softly tinted rounded square holding an icon (folder, gear, logo…).
///
/// Used by the toolbar, project cards and empty states so every icon tile in
/// the app shares the same geometry.
class SoftIconTile extends StatelessWidget {
  const SoftIconTile({
    super.key,
    this.icon,
    this.size = 44,
    this.background = AppColors.accentSoft,
    this.foreground = AppColors.accent,
    this.radius,
    this.child,
    this.borderColor,
  });

  /// Icon shown when [child] is null.
  final IconData? icon;

  final double size;
  final Color background;
  final Color foreground;

  /// Defaults to `size * 0.3`.
  final double? radius;

  /// Custom content (e.g. an [OpencodeLogo]).
  final Widget? child;

  final Color? borderColor;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(radius ?? size * 0.3),
          border: borderColor == null ? null : Border.all(color: borderColor!),
        ),
        child: child ??
            Icon(
              icon,
              size: size * 0.46,
              color: foreground,
            ),
      );
}
