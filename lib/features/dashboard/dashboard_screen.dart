import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/agent/project_chat_screen.dart';
import 'package:opencode/features/dashboard/widgets/empty_state.dart';
import 'package:opencode/features/dashboard/widgets/filter_chips.dart';
import 'package:opencode/features/dashboard/widgets/home_header.dart';
import 'package:opencode/features/dashboard/widgets/project_row.dart';
import 'package:opencode/features/ide/ide_screen.dart';
import 'package:opencode/features/projects/create_project_dialog.dart';
import 'package:opencode/features/settings/settings_screen.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:provider/provider.dart';

/// Main project list.
///
/// The list is empty on first launch by design — projects only ever come from
/// the user creating one. Layout is a single column of dense rows: the previous
/// dashboard spent a third of the viewport on a toolbar, stat blocks and a
/// full-width button before the first project appeared.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ProjectProvider projects = context.watch<ProjectProvider>();
    final bool firstLoad = projects.isLoading && projects.projects.isEmpty;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            HomeHeader(
              summary: _summary(projects),
              onNewProject: () => _createProject(context),
              onSettings: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const SettingsScreen(),
                ),
              ),
            ),
            FilterChips(
              selected: projects.filter,
              allCount: projects.totalCount,
              emptyCount: projects.emptyCount,
              onChanged: projects.setFilter,
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.accent,
                backgroundColor: AppColors.surface,
                onRefresh: projects.load,
                child: _list(context, projects, firstLoad),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _summary(ProjectProvider projects) {
    final int total = projects.totalCount;
    if (total == 0) {
      return 'No projects yet';
    }
    final String noun = total == 1 ? 'project' : 'projects';
    final int empty = projects.emptyCount;
    return empty == 0 ? '$total $noun' : '$total $noun · $empty empty';
  }

  Widget _list(
    BuildContext context,
    ProjectProvider projects,
    bool firstLoad,
  ) {
    if (firstLoad) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: const <Widget>[
          SizedBox(height: 96),
          Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
              ),
            ),
          ),
        ],
      );
    }

    final String? error = projects.errorMessage;
    if (error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.xxxl,
        ),
        children: <Widget>[
          _ErrorCard(error: error, onRetry: projects.load),
        ],
      );
    }

    final List<Project> visible = projects.visibleProjects;
    if (visible.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: <Widget>[
          EmptyState(
            emptyFilter: projects.filter == ProjectFilter.empty,
            onNewProject: () => _createProject(context),
          ),
        ],
      );
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.xxxl,
      ),
      itemCount: visible.length,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: AppSpacing.sm),
      itemBuilder: (BuildContext context, int index) {
        final Project project = visible[index];
        return ProjectRow(
          project: project,
          onTap: () => _openChat(context, project),
          onAction: (ProjectRowAction action) =>
              _handleAction(context, project, action),
        );
      },
    );
  }

  // --- Actions -------------------------------------------------------------

  void _openChat(BuildContext context, Project project) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              ProjectChatScreen(projectId: project.id),
        ),
      );

  void _openIde(BuildContext context, Project project) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext context) => IdeScreen(projectId: project.id),
        ),
      );

  Future<void> _handleAction(
    BuildContext context,
    Project project,
    ProjectRowAction action,
  ) async {
    switch (action) {
      case ProjectRowAction.openIde:
        _openIde(context, project);
      case ProjectRowAction.rename:
        await _renameProject(context, project);
      case ProjectRowAction.delete:
        await _deleteProject(context, project);
    }
  }

  Future<void> _createProject(BuildContext context) async {
    final ProjectProvider provider = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final String? name = await CreateProjectDialog.show(
      context,
      existingNames: <String>[
        for (final Project project in provider.projects) project.name,
      ],
    );
    if (name == null) {
      return;
    }

    try {
      // No model argument: the repository defaults to `big-pickle`, so every new
      // project starts on the free flagship without a picker.
      final Project created = await provider.createProject(name: name);
      messenger.showSnackBar(_snack('Created "${created.name}"'));
    } catch (error) {
      messenger.showSnackBar(_snack('Could not create project: $error'));
    }
  }

  Future<void> _renameProject(BuildContext context, Project project) async {
    final ProjectProvider provider = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final String? name = await CreateProjectDialog.showRename(
      context,
      currentName: project.name,
      otherNames: <String>[
        for (final Project other in provider.projects)
          if (other.id != project.id) other.name,
      ],
    );
    if (name == null || name == project.name) {
      return;
    }

    try {
      await provider.renameProject(project.id, name);
      messenger.showSnackBar(_snack('Renamed to "$name"'));
    } catch (error) {
      messenger.showSnackBar(_snack('Could not rename project: $error'));
    }
  }

  Future<void> _deleteProject(BuildContext context, Project project) async {
    final ProjectProvider provider = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Dialog(
        backgroundColor: AppColors.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.mdAll),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Delete project?',
                style: AppText.cardTitle.copyWith(fontSize: 15),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                '"${project.name}" (${project.fileSummary}, ${project.sizeLabel}) '
                'and its chat history will be removed. Other projects are not '
                'affected.',
                style: AppText.bodySecondary,
              ),
              const SizedBox(height: AppSpacing.lg),
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      label: 'Cancel',
                      variant: AppButtonVariant.ghost,
                      size: AppButtonSize.small,
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: AppButton(
                      label: 'Delete',
                      icon: Icons.delete_outline_rounded,
                      variant: AppButtonVariant.danger,
                      size: AppButtonSize.small,
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true) {
      return;
    }

    try {
      await provider.deleteProject(project.id);
      messenger.showSnackBar(_snack('Deleted "${project.name}"'));
    } catch (error) {
      messenger.showSnackBar(_snack('Could not delete project: $error'));
    }
  }

  SnackBar _snack(String message) => SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(AppSpacing.md),
        duration: const Duration(milliseconds: 2200),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.smAll),
      );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.error, required this.onRetry});

  final String error;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.dangerSoft,
          borderRadius: AppRadii.smAll,
          border: Border.all(color: AppColors.danger.withAlpha(0x33)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 17,
                  color: AppColors.danger,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  'Workspace unavailable',
                  style: AppText.cardTitle.copyWith(
                    fontSize: 13,
                    color: AppColors.danger,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(error, style: AppText.bodySecondary),
            const SizedBox(height: AppSpacing.sm),
            AppButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              variant: AppButtonVariant.secondary,
              size: AppButtonSize.small,
              onPressed: onRetry,
            ),
          ],
        ),
      );
}
