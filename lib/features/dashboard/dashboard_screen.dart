import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/agent/project_chat_screen.dart';
import 'package:opencode/features/dashboard/widgets/dashboard_toolbar.dart';
import 'package:opencode/features/dashboard/widgets/empty_projects_view.dart';
import 'package:opencode/features/dashboard/widgets/project_card.dart';
import 'package:opencode/features/dashboard/widgets/project_filter_tabs.dart';
import 'package:opencode/features/dashboard/widgets/project_section_header.dart';
import 'package:opencode/features/ide/ide_screen.dart';
import 'package:opencode/features/projects/create_project_dialog.dart';
import 'package:opencode/features/settings/ai_model_picker.dart';
import 'package:opencode/features/settings/settings_screen.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:opencode/state/settings_provider.dart';
import 'package:provider/provider.dart';

/// Main project dashboard.
///
/// The list is empty on first launch by design — projects only ever come from
/// the user creating one.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ProjectProvider projects = context.watch<ProjectProvider>();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            DashboardToolbar(
              onSettingsTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (BuildContext context) => const SettingsScreen(),
                ),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.accent,
                backgroundColor: AppColors.surface,
                onRefresh: projects.load,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: <Widget>[
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.md,
                        AppSpacing.lg,
                        AppSpacing.lg,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            ProjectSectionHeader(
                              totalCount: projects.totalCount,
                              onNewProject: () => _createProject(context),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            ProjectFilterTabs(
                              selected: projects.filter == ProjectFilter.empty
                                  ? 1
                                  : 0,
                              allCount: projects.countFor(ProjectFilter.all),
                              emptyCount:
                                  projects.countFor(ProjectFilter.empty),
                              onChanged: (int index) => projects.setFilter(
                                index == 1
                                    ? ProjectFilter.empty
                                    : ProjectFilter.all,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    ..._contentSlivers(context, projects),
                    const SliverToBoxAdapter(child: SizedBox(height: 32)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _contentSlivers(
    BuildContext context,
    ProjectProvider projects,
  ) {
    if (projects.isLoading && projects.projects.isEmpty) {
      return <Widget>[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: AppSpacing.xxxl),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accent,
                ),
              ),
            ),
          ),
        ),
      ];
    }

    final String? error = projects.errorMessage;
    if (error != null) {
      return <Widget>[
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverToBoxAdapter(
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 20,
                        color: AppColors.danger,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        'Workspace unavailable',
                        style: AppText.cardTitle.copyWith(fontSize: 15),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(error, style: AppText.bodySecondary),
                  const SizedBox(height: AppSpacing.lg),
                  AppButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    variant: AppButtonVariant.secondary,
                    onPressed: projects.load,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    final List<Project> visible = projects.visibleProjects;
    if (visible.isEmpty) {
      return <Widget>[
        SliverToBoxAdapter(
          child: EmptyProjectsView(
            emptyTabSelected: projects.filter == ProjectFilter.empty,
            onNewProject: () => _createProject(context),
          ),
        ),
      ];
    }

    return <Widget>[
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate(
            (BuildContext context, int index) {
              final Project project = visible[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: ProjectCard(
                  project: project,
                  onOpenChat: () => _openChat(context, project),
                  onOpenIde: () => _openIde(context, project),
                  onTap: () => _openChat(context, project),
                  onAction: (ProjectCardAction action) =>
                      _handleAction(context, project, action),
                ),
              );
            },
            childCount: visible.length,
          ),
        ),
      ),
    ];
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
    ProjectCardAction action,
  ) async {
    switch (action) {
      case ProjectCardAction.rename:
        await _renameProject(context, project);
      case ProjectCardAction.changeModel:
        await _changeModel(context, project);
      case ProjectCardAction.reload:
        await context.read<ProjectProvider>().refreshProject(project.id);
      case ProjectCardAction.remove:
        await _deleteProject(context, project);
    }
  }

  Future<void> _createProject(BuildContext context) async {
    final ProjectProvider provider = context.read<ProjectProvider>();
    final SettingsProvider settings = context.read<SettingsProvider>();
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
      final Project created = await provider.createProject(
        name: name,
        modelId: settings.defaultModelId,
      );
      messenger.showSnackBar(
        _snack('Created isolated workspace "${created.name}"'),
      );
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

  Future<void> _changeModel(BuildContext context, Project project) async {
    final ProjectProvider provider = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);

    final String? modelId = await AiModelPicker.show(
      context,
      title: 'AI model for ${project.name}',
      selectedId: project.modelId,
    );
    if (modelId == null || modelId == project.modelId) {
      return;
    }

    try {
      await provider.setProjectModel(project.id, modelId);
      messenger.showSnackBar(
        _snack('${project.name} now uses ${AiModelPicker.labelFor(modelId)}'),
      );
    } catch (error) {
      messenger.showSnackBar(_snack('Could not update the model: $error'));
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
        shape: RoundedRectangleBorder(borderRadius: AppRadii.xlAll),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Delete project?',
                style: AppText.cardTitle.copyWith(fontSize: 17),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'The sandbox "${project.name}" (${project.fileSummary}, '
                '${project.sizeLabel}) and its chat history will be removed. '
                'Other projects are not affected.',
                style: AppText.bodySecondary,
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      label: 'Cancel',
                      variant: AppButtonVariant.ghost,
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: AppButton(
                      label: 'Delete',
                      icon: Icons.delete_outline_rounded,
                      variant: AppButtonVariant.danger,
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
        content: Text(message, style: AppText.bodySecondary.copyWith(
          color: AppColors.codeText,
        )),
        backgroundColor: AppColors.textPrimary,
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.all(AppSpacing.md),
        duration: const Duration(milliseconds: 2200),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.mdAll),
      );
}
