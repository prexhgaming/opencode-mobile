import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/shared/widgets/app_pill.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';

/// Actions offered by the card's three-dot overflow menu.
enum ProjectCardAction { rename, changeModel, reload, remove }

/// A single project row on the dashboard.
class ProjectCard extends StatelessWidget {
  const ProjectCard({
    super.key,
    required this.project,
    this.onOpenChat,
    this.onOpenIde,
    this.onTap,
    this.onAction,
  });

  final Project project;
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenIde;
  final VoidCallback? onTap;
  final ValueChanged<ProjectCardAction>? onAction;

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SoftIconTile(
                  size: 46,
                  icon: Icons.folder_rounded,
                  background: AppColors.accentSoft,
                  foreground: AppColors.accent,
                  borderColor: AppColors.beige,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        project.name,
                        style: AppText.cardTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        '${project.fileSummary} · ${project.sizeLabel}',
                        style: AppText.bodySecondary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        project.isEmpty
                            ? 'Empty workspace'
                            : 'Updated ${project.updatedLabel}',
                        style: AppText.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                _ProjectCardMenu(onSelected: onAction),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: <Widget>[
                AppPill(
                  label: project.model.label,
                  icon: Icons.auto_awesome_rounded,
                  background: AppColors.accentSoft,
                  foreground: AppColors.accentDark,
                  iconColor: AppColors.accent,
                  maxLabelWidth: 170,
                ),
                AppPill(
                  label: project.branchSummary,
                  icon: Icons.account_tree_rounded,
                  background: AppColors.surfaceMuted,
                  foreground: AppColors.textSecondary,
                  borderColor: AppColors.border,
                ),
                AppPill(
                  label: project.fileSummary,
                  icon: Icons.description_outlined,
                  background: AppColors.accentAltSoft,
                  foreground: AppColors.accentAlt,
                  iconColor: AppColors.accentAlt,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: <Widget>[
                Expanded(
                  child: AppButton(
                    label: 'Chat',
                    icon: Icons.forum_rounded,
                    onPressed: onOpenChat,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: AppButton(
                    label: 'IDE',
                    icon: Icons.code_rounded,
                    variant: AppButtonVariant.secondary,
                    onPressed: onOpenIde,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}

class _ProjectCardMenu extends StatelessWidget {
  const _ProjectCardMenu({this.onSelected});

  final ValueChanged<ProjectCardAction>? onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<ProjectCardAction>(
        tooltip: 'Project actions',
        onSelected: onSelected,
        color: AppColors.surface,
        elevation: 4,
        position: PopupMenuPosition.under,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.mdAll),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<ProjectCardAction>>[
          _item(
            action: ProjectCardAction.rename,
            icon: Icons.edit_outlined,
            label: 'Rename project',
          ),
          _item(
            action: ProjectCardAction.changeModel,
            icon: Icons.auto_awesome_rounded,
            label: 'Change AI model',
          ),
          _item(
            action: ProjectCardAction.reload,
            icon: Icons.refresh_rounded,
            label: 'Reload from sandbox',
          ),
          _item(
            action: ProjectCardAction.remove,
            icon: Icons.delete_outline_rounded,
            label: 'Delete project',
            destructive: true,
          ),
        ],
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.surfaceMuted,
            borderRadius: AppRadii.smAll,
          ),
          child: const Icon(
            Icons.more_horiz_rounded,
            size: 20,
            color: AppColors.textSecondary,
          ),
        ),
      );

  PopupMenuItem<ProjectCardAction> _item({
    required ProjectCardAction action,
    required IconData icon,
    required String label,
    bool destructive = false,
  }) {
    final Color color =
        destructive ? AppColors.danger : AppColors.textPrimary;
    return PopupMenuItem<ProjectCardAction>(
      value: action,
      height: 44,
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: AppSpacing.md),
          Text(label, style: AppText.body.copyWith(color: color)),
        ],
      ),
    );
  }
}
