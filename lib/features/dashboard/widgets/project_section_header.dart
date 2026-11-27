import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/app_pill.dart';

/// `ALL PROJECTS` + total counter + `New project` button.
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
          const Flexible(
            child: Text(
              'ALL PROJECTS',
              style: AppText.sectionLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          AppPill(
            label: '$totalCount',
            dense: true,
            background: AppColors.surfaceMuted,
            foreground: AppColors.textSecondary,
            borderColor: AppColors.border,
          ),
          const Spacer(),
          AppButton(
            label: 'New project',
            icon: Icons.add_rounded,
            size: AppButtonSize.small,
            onPressed: onNewProject,
          ),
        ],
      );
}
