import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

/// Rounded surface with a hairline border and a soft ambient shadow.
///
/// Every card-like surface in the app (project card, settings group, IDE
/// panel…) is built on top of this so radius/border/shadow stay consistent.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.onTap,
    this.background = AppColors.surface,
    this.borderColor = AppColors.border,
    this.radius,
    this.shadows = AppShadows.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color background;
  final Color? borderColor;
  final double? radius;
  final List<BoxShadow> shadows;

  @override
  Widget build(BuildContext context) {
    final BorderRadius borderRadius = BorderRadius.circular(radius ?? AppRadii.lg);

    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: borderRadius,
          child: content,
        ),
      );
    }

    return Container(
      margin: margin,
      clipBehavior: onTap == null ? Clip.none : Clip.antiAlias,
      decoration: BoxDecoration(
        color: background,
        borderRadius: borderRadius,
        border: borderColor == null ? null : Border.all(color: borderColor!),
        boxShadow: shadows,
      ),
      child: content,
    );
  }
}
