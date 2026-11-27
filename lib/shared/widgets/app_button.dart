import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

enum AppButtonVariant { primary, secondary, ghost, danger }

enum AppButtonSize { small, medium }

/// The single button used across Opencode (toolbar, cards, dialogs).
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.size = AppButtonSize.medium,
    this.expand = false,
    this.iconAtEnd = false,
  });

  final String label;

  /// `null` renders the disabled state.
  final VoidCallback? onPressed;

  final IconData? icon;
  final AppButtonVariant variant;
  final AppButtonSize size;

  /// Stretches the button to the available width (used in card action rows).
  final bool expand;

  final bool iconAtEnd;

  @override
  Widget build(BuildContext context) {
    final bool disabled = onPressed == null;
    final _ButtonColors colors = _colorsFor(variant, disabled);
    final bool small = size == AppButtonSize.small;
    final double height = small ? 34 : 46;
    final double iconSize = small ? 16 : 18;
    final TextStyle textStyle = AppText.button.copyWith(
      fontSize: small ? 13 : 14,
      color: colors.foreground,
    );

    final List<Widget> children = <Widget>[
      if (icon != null && !iconAtEnd)
        Icon(icon, size: iconSize, color: colors.foreground),
      if (icon != null) const SizedBox(width: AppSpacing.sm - 2),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textStyle,
        ),
      ),
      if (icon != null && iconAtEnd) const SizedBox(width: AppSpacing.sm - 2),
      if (icon != null && iconAtEnd)
        Icon(icon, size: iconSize, color: colors.foreground),
    ];

    final Widget button = Material(
      color: colors.background,
      borderRadius: AppRadii.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        borderRadius: AppRadii.mdAll,
        child: Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: AppRadii.mdAll,
            border: Border.all(color: colors.border),
          ),
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: children,
          ),
        ),
      ),
    );

    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }

  static _ButtonColors _colorsFor(AppButtonVariant variant, bool disabled) {
    if (disabled) {
      return const _ButtonColors(
        background: AppColors.surfaceMuted,
        foreground: AppColors.textMuted,
        border: AppColors.border,
      );
    }
    return switch (variant) {
      AppButtonVariant.primary => const _ButtonColors(
          background: AppColors.accent,
          foreground: AppColors.textOnAccent,
          border: AppColors.accent,
        ),
      AppButtonVariant.secondary => const _ButtonColors(
          background: AppColors.surface,
          foreground: AppColors.textPrimary,
          border: AppColors.border,
        ),
      AppButtonVariant.ghost => const _ButtonColors(
          background: Colors.transparent,
          foreground: AppColors.textSecondary,
          border: Colors.transparent,
        ),
      AppButtonVariant.danger => const _ButtonColors(
          background: AppColors.danger,
          foreground: AppColors.textOnAccent,
          border: AppColors.danger,
        ),
    };
  }
}

class _ButtonColors {
  const _ButtonColors({
    required this.background,
    required this.foreground,
    required this.border,
  });

  final Color background;
  final Color foreground;
  final Color border;
}
