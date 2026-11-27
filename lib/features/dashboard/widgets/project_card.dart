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
///
/// Arranged as three aligned bands — identity, workspace stats, actions — so
/// every card has the same height and the columns line up from card to card.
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
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md + 2,
          AppSpacing.lg,
          AppSpacing.md + 2,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _header(),
            const SizedBox(height: AppSpacing.md),
            const Divider(height: 1, thickness: 1, color: AppColors.border),
            const SizedBox(height: AppSpacing.md),
            _statsBand(),
            const SizedBox(height: AppSpacing.md),
            _actionBand(),
          ],
        ),
      );

  Widget _header() => Row(
        children: <Widget>[
          const SoftIconTile(
            size: 44,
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
          const SizedBox(width: AppSpacing.sm),
          _ProjectCardMenu(onSelected: onAction),
        ],
      );

  Widget _statsBand() => Row(
        children: <Widget>[
          Expanded(
            child: _Stat(value: '${project.fileCount}', label: 'Files'),
          ),
          const _StatDivider(),
          Expanded(child: _Stat(value: project.sizeLabel, label: 'Size')),
          const _StatDivider(),
          Expanded(
            child: _Stat(
              value: '${project.branchCount}',
              label: project.branchCount == 1 ? 'Branch' : 'Branches',
            ),
          ),
        ],
      );

  Widget _actionBand() => Row(
        children: <Widget>[
          Flexible(
            flex: 5,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Tooltip(
                message: project.model.label,
                child: AppPill(
                  label: project.model.shortLabel,
                  icon: Icons.auto_awesome_rounded,
                  background: AppColors.accentSoft,
                  foreground: AppColors.accentDark,
                  iconColor: AppColors.accent,
                  maxLabelWidth: 96,
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            flex: 4,
            child: AppButton(
              label: 'Chat',
              size: AppButtonSize.small,
              onPressed: onOpenChat,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            flex: 4,
            child: AppButton(
              label: 'IDE',
              size: AppButtonSize.small,
              variant: AppButtonVariant.secondary,
              onPressed: onOpenIde,
            ),
          ),
        ],
      );
}

/// One column of the workspace stats band.
class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: AppText.sectionLabel.copyWith(
              fontSize: 9.5,
              letterSpacing: 0.8,
              color: AppColors.textMuted,
            ),
          ),
        ],
      );
}

class _StatDivider extends StatelessWidget {
  const _StatDivider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 26,
        color: AppColors.border,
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
        itemBuilder: (BuildContext context) =>
            <PopupMenuEntry<ProjectCardAction>>[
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
            border: Border.all(color: AppColors.border),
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
