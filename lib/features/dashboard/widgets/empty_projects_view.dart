import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';

/// Shown when the current filter has no projects to display.
///
/// Kept deliberately compact and centred so the empty dashboard still reads as
/// a designed screen rather than a blank canvas.
class EmptyProjectsView extends StatelessWidget {
  const EmptyProjectsView({
    super.key,
    this.emptyTabSelected = false,
    this.onNewProject,
  });

  /// `true` when the "Empty" tab is active, so the copy explains the filter.
  final bool emptyTabSelected;

  final VoidCallback? onNewProject;

  @override
  Widget build(BuildContext context) {
    final String title =
        emptyTabSelected ? 'No empty projects' : 'No projects yet';
    final String message = emptyTabSelected
        ? 'Every project already has files in its workspace.'
        : 'Create your first project to get an isolated workspace with its own '
            'files, chat history and settings.';

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xl,
        vertical: AppSpacing.xxxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SoftIconTile(
            size: 56,
            icon: emptyTabSelected
                ? Icons.filter_alt_off_rounded
                : Icons.folder_open_rounded,
            background: AppColors.accentSoft,
            foreground: AppColors.accent,
            borderColor: AppColors.beige,
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(title, style: AppText.cardTitle, textAlign: TextAlign.center),
          const SizedBox(height: AppSpacing.xs),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 300),
            child: Text(
              message,
              style: AppText.bodySecondary,
              textAlign: TextAlign.center,
            ),
          ),
          if (!emptyTabSelected && onNewProject != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xl),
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
}
