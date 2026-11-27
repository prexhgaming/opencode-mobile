import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

/// Small rounded label (AI model, branch count, counters).
class AppPill extends StatelessWidget {
  const AppPill({
    super.key,
    required this.label,
    this.icon,
    this.background = AppColors.surfaceMuted,
    this.foreground = AppColors.textSecondary,
    this.iconColor,
    this.borderColor,
    this.dense = false,
    this.maxLabelWidth,
  });

  final String label;
  final IconData? icon;
  final Color background;
  final Color foreground;

  /// Defaults to [foreground] when omitted.
  final Color? iconColor;

  /// Optional hairline border (used for outline-style pills).
  final Color? borderColor;

  /// Tighter padding for inline use inside dense rows.
  final bool dense;

  /// Truncates long labels (e.g. AI model names on narrow cards).
  final double? maxLabelWidth;

  @override
  Widget build(BuildContext context) {
    final double vertical = dense ? 3 : 5;
    final double horizontal = dense ? 7 : 10;
    final double iconSize = dense ? 12 : 13;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontal,
        vertical: vertical,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppRadii.pillAll,
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(
              icon,
              size: iconSize,
              color: iconColor ?? foreground,
            ),
            const SizedBox(width: AppSpacing.xs),
          ],
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxLabelWidth ?? double.infinity,
            ),
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: AppText.pill.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
