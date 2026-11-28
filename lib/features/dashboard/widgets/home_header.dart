import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/opencode_logo.dart';

/// Slim top bar for the project list.
///
/// Deliberately one line tall: the previous toolbar stacked a logo, a large
/// title, stat blocks and a full-width button, which ate a third of the screen
/// before a single project was visible. The summary lives on the subtitle line
/// and "New" is a compact pill beside it.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.summary,
    required this.onNewProject,
    required this.onSettings,
  });

  final String summary;
  final VoidCallback onNewProject;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.sm,
          AppSpacing.xs,
        ),
        child: Row(
          children: <Widget>[
            const OpencodeLogo(size: 28, showGradient: false),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text('Opencode', style: AppText.appTitle),
                  const SizedBox(height: 1),
                  Text(
                    summary,
                    style: AppText.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            _NewProjectButton(onTap: onNewProject),
            const SizedBox(width: AppSpacing.xxs),
            IconButton(
              onPressed: onSettings,
              icon: const Icon(Icons.settings_outlined),
              iconSize: 19,
              color: AppColors.textSecondary,
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              tooltip: 'Settings',
            ),
          ],
        ),
      );
}

class _NewProjectButton extends StatelessWidget {
  const _NewProjectButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.accent,
        borderRadius: AppRadii.pillAll,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.pillAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.add_rounded,
                  size: 15,
                  color: AppColors.textOnAccent,
                ),
                const SizedBox(width: 4),
                Text(
                  'New',
                  style: AppText.button.copyWith(
                    fontSize: 12.5,
                    color: AppColors.textOnAccent,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
