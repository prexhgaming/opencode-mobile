import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_button.dart';

/// "ALL PROJECTS" label, live project counter and the "New project" action.
///
/// The label and counter form one left-aligned group so the row stays balanced
/// with the button pinned to the right edge.
class ProjectSectionHeader extends StatelessWidget {
  const ProjectSectionHeader({
    super.key,
    required this.totalCount,
    this.onNewProject,
  });

  final int totalCount;
  final VoidCallback? onNewProject;

  @override
  Widget build(BuildContext context) => Row(
        children: <Widget>[
          Flexible(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Flexible(
                  child: Text(
                    'ALL PROJECTS',
                    style: AppText.sectionLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _ProjectCountBadge(count: totalCount),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          AppButton(
            label: 'New project',
            icon: Icons.add_rounded,
            size: AppButtonSize.small,
            onPressed: onNewProject,
          ),
        ],
      );
}

class _ProjectCountBadge extends StatelessWidget {
  const _ProjectCountBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 22),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs + 1,
          vertical: 2,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.beige,
          borderRadius: AppRadii.pillAll,
        ),
        child: Text(
          '$count',
          style: AppText.pill.copyWith(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
      );
}
