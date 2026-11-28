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
    this.dense = false,
  });

  final String title;
  final String? subtitle;

  /// Takes precedence over [subtitle] (e.g. a selectable sandbox path).
  final Widget? subtitleWidget;

  final Widget? trailing;
  final VoidCallback? onBack;

  /// 52px instead of 58px, for screens where the conversation matters more than
  /// the chrome (the project chat).
  final bool dense;

  /// Control size shared with the home header.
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
        height: dense ? 52 : 58,
        child: Row(
          children: <Widget>[
            if (onBack != null) ...<Widget>[
              _BackButton(onTap: onBack!, dense: dense),
              SizedBox(width: dense ? AppSpacing.sm : AppSpacing.md),
            ],
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: dense
                        ? AppText.appTitle.copyWith(fontSize: 15.5)
                        : AppText.appTitle,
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
  const _BackButton({required this.onTap, this.dense = false});

  final VoidCallback onTap;
  final bool dense;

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
              width: dense ? 32 : ScreenHeader.controlSize,
              height: dense ? 32 : ScreenHeader.controlSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: AppRadii.smAll,
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(
                Icons.arrow_back_rounded,
                size: dense ? 18 : 19,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
      );
}
