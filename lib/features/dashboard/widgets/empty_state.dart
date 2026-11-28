import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/opencode_logo.dart';

/// First-run and filtered-empty state.
///
/// Compact by design: the mark is a plain glyph (no badge), the copy is two
/// short lines, and the call to action is the same size as the header's.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.emptyFilter,
    required this.onNewProject,
  });

  /// True when the *filter* is hiding projects rather than the list being empty.
  final bool emptyFilter;
  final VoidCallback onNewProject;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xxxl,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const OpencodeLogo(
              size: 46,
              showBackground: false,
              background: AppColors.accent,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              emptyFilter ? 'No empty projects' : 'No projects yet',
              style: AppText.cardTitle.copyWith(fontSize: 15),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              emptyFilter
                  ? 'Every project already has files in it.'
                  : 'Create a workspace and start building with the agent.',
              style: AppText.bodySecondary,
              textAlign: TextAlign.center,
            ),
            if (!emptyFilter) ...<Widget>[
              const SizedBox(height: AppSpacing.lg),
              AppButton(
                label: 'New project',
                icon: Icons.add_rounded,
                size: AppButtonSize.small,
                onPressed: onNewProject,
              ),
            ],
          ],
        ),
      );
}
