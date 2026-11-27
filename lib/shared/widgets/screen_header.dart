import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

/// Compact header used by the project-scoped screens (chat, IDE, settings).
///
/// Shares the dashboard toolbar's metrics — 58px tall, 16px gutters, hairline
/// bottom border — so navigating into a project never shifts the layout.
class ScreenHeader extends StatelessWidget {
  const ScreenHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    this.trailing,
    this.onBack,
  });

  final String title;
  final String? subtitle;

  /// Takes precedence over [subtitle] (e.g. a selectable sandbox path).
  final Widget? subtitleWidget;

  final Widget? trailing;
  final VoidCallback? onBack;

  /// Control size shared with [DashboardToolbar].
  static const double controlSize = 38;

  @override
  Widget build(BuildContext context) {
    final Widget? subtitleLine = subtitleWidget ??
        (subtitle == null
            ? null
            : Text(
                subtitle!,
                style: AppText.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: SizedBox(
        height: 58,
        child: Row(
          children: <Widget>[
            if (onBack != null) ...<Widget>[
              _BackButton(onTap: onBack!),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: AppText.appTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitleLine != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.xxs),
                    subtitleLine,
                  ],
                ],
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Back',
        child: Material(
          color: AppColors.surface,
          borderRadius: AppRadii.smAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadii.smAll,
            child: Container(
              width: ScreenHeader.controlSize,
              height: ScreenHeader.controlSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: AppRadii.smAll,
                border: Border.all(color: AppColors.border),
              ),
              child: const Icon(
                Icons.arrow_back_rounded,
                size: 19,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
      );
}
