import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';

/// Shown when the project list has no entries for the active filter.
class EmptyProjectsView extends StatelessWidget {
  const EmptyProjectsView({
    super.key,
    this.emptyTabSelected = false,
    this.onNewProject,
  });

  /// `true` when the `Empty` tab is selected.
  final bool emptyTabSelected;

  final VoidCallback? onNewProject;

  @override
  Widget build(BuildContext context) {
    final String title =
        emptyTabSelected ? 'No empty projects' : 'No projects yet';
    final String message = emptyTabSelected
        ? 'Every project already contains files. Create a project to start from an empty, isolated workspace.'
        : 'Create your first workspace. Each project keeps its own files, chat history and settings — fully separate from the others.';

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxxl,
      ),
      child: Column(
        children: <Widget>[
          Container(
            width: 108,
            height: 108,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.beige,
              shape: BoxShape.circle,
            ),
            child: SoftIconTile(
              size: 68,
              radius: 22,
              background: AppColors.surface,
              foreground: AppColors.accent,
              borderColor: AppColors.border,
              icon: emptyTabSelected
                  ? Icons.inbox_rounded
                  : Icons.folder_open_rounded,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            title,
            textAlign: TextAlign.center,
            style: AppText.cardTitle.copyWith(fontSize: 17),
          ),
          const SizedBox(height: AppSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: AppText.bodySecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          AppButton(
            label: 'New project',
            icon: Icons.add_rounded,
            onPressed: onNewProject,
          ),
        ],
      ),
    );
  }
}
