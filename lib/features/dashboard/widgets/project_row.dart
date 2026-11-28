import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/models/project.dart';

/// Actions available from a project row's overflow menu.
enum ProjectRowAction { openIde, rename, delete }

/// One project, one line of ~54 px.
///
/// Replaces the old card, which stacked a name, a model pill, a file/size row,
/// two buttons and an action menu into roughly 150 px. The same information now
/// fits on a single line: the model, file count and age share the subtitle.
class ProjectRow extends StatelessWidget {
  const ProjectRow({
    super.key,
    required this.project,
    required this.onTap,
    required this.onAction,
  });

  final Project project;
  final VoidCallback onTap;
  final ValueChanged<ProjectRowAction> onAction;

  @override
  Widget build(BuildContext context) {
    final String subtitle =
        '${project.modelLabel} · ${project.fileSummary} · ${project.updatedLabel}';

    return Material(
      color: AppColors.surface,
      borderRadius: AppRadii.smAll,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.smAll,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: AppRadii.smAll,
            border: Border.all(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.xxs,
              AppSpacing.sm,
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: AppRadii.xsAll,
                  ),
                  child: const Icon(
                    Icons.folder_rounded,
                    size: 15,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        project.name,
                        style: AppText.cardTitle.copyWith(fontSize: 13.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: AppText.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<ProjectRowAction>(
                  onSelected: onAction,
                  tooltip: 'Project actions',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.more_horiz_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                  itemBuilder: (BuildContext context) =>
                      const <PopupMenuEntry<ProjectRowAction>>[
                    PopupMenuItem<ProjectRowAction>(
                      value: ProjectRowAction.openIde,
                      child: _MenuLabel(
                        icon: Icons.code_rounded,
                        label: 'Open IDE',
                      ),
                    ),
                    PopupMenuItem<ProjectRowAction>(
                      value: ProjectRowAction.rename,
                      child: _MenuLabel(
                        icon: Icons.edit_outlined,
                        label: 'Rename',
                      ),
                    ),
                    PopupMenuItem<ProjectRowAction>(
                      value: ProjectRowAction.delete,
                      child: _MenuLabel(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete',
                        destructive: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuLabel extends StatelessWidget {
  const _MenuLabel({
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final Color colour =
        destructive ? AppColors.danger : AppColors.textPrimary;
    return Row(
      children: <Widget>[
        Icon(icon, size: 17, color: colour),
        const SizedBox(width: AppSpacing.sm),
        Text(
          label,
          style: AppText.body.copyWith(fontSize: 13, color: colour),
        ),
      ],
    );
  }
}
