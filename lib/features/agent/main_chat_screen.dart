import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/data/api/zyn_api_exception.dart';
import 'package:opencode/data/api/zyn_client.dart';
import 'package:opencode/data/api/zyn_models.dart';
import 'package:opencode/features/agent/widgets/agent_composer.dart';
import 'package:opencode/features/agent/widgets/agent_header.dart';
import 'package:opencode/features/agent/widgets/agent_timeline.dart';
import 'package:opencode/features/agent/widgets/execution_status_bar.dart';
import 'package:opencode/features/agent/widgets/zyn_model_picker.dart';
import 'package:opencode/features/projects/create_project_dialog.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:opencode/services/agent_engine.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:opencode/state/settings_provider.dart';
import 'package:provider/provider.dart';

/// The app's main agent chat: one conversation, one project workspace, powered
/// by the zyn-api engine.
///
/// This is deliberately *not* the per-project `ChatScreen` (which keeps its own
/// stored history): this screen is a coding agent that can read and write files
/// and run commands inside the bound project, and its transcript is persisted in
/// that project's sandbox.
class MainChatScreen extends StatefulWidget {
  const MainChatScreen({super.key});

  @override
  State<MainChatScreen> createState() => _MainChatScreenState();
}

class _MainChatScreenState extends State<MainChatScreen> {
  final ScrollController _scroll = ScrollController();

  SettingsProvider? _settings;
  AgentEngine? _engine;
  String? _boundProjectId;
  bool _loading = true;
  bool _binding = false;
  bool _followTail = true;
  EngineStatus _status = EngineStatus.idle;
  String _statusDetail = '';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((Duration _) => _boot());
  }

  @override
  void dispose() {
    _settings?.removeListener(_onSettingsChanged);
    _engine
      ?..removeListener(_onEngineChanged)
      ..dispose();
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final SettingsProvider settings = context.read<SettingsProvider>();
    _settings = settings;
    settings.addListener(_onSettingsChanged);

    final ProjectProvider projects = context.read<ProjectProvider>();
    final String? wanted = settings.engineProjectId;
    final Project? target = (wanted == null ? null : projects.byId(wanted)) ??
        (projects.projects.isEmpty ? null : projects.projects.first);

    await _bindProject(target?.id);
    await _probeHealth(silent: true);
  }

  /// Rebuilds the engine around [projectId], restoring its saved transcript.
  Future<void> _bindProject(String? projectId) async {
    if (_binding || !mounted) {
      return;
    }
    _binding = true;
    try {
      final ProjectProvider projects = context.read<ProjectProvider>();
      final SettingsProvider settings = context.read<SettingsProvider>();
      final Project? project = projectId == null ? null : projects.byId(projectId);

      if (project == null) {
        final AgentEngine? previous = _engine;
        previous?.removeListener(_onEngineChanged);
        previous?.dispose();
        if (!mounted) {
          return;
        }
        setState(() {
          _engine = null;
          _boundProjectId = null;
          _loading = false;
        });
        return;
      }

      final List<AgentEvent> restored =
          await projects.loadAgentTimeline(project.id);
      final AgentEngine engine = AgentEngine(
        sandbox: projects.sandboxFor(project.id),
        projectName: project.name,
        // Built per request so a changed URL/key applies to the next turn.
        clientFactory: () => ZynClient(
          baseUrl: settings.apiBaseUrl,
          apiKey: settings.apiKey,
        ),
        persist: (List<AgentEvent> events) =>
            projects.saveAgentTimeline(project.id, events),
        restored: restored,
      );
      engine.setModel(ZynModel(id: settings.engineModelId));
      engine.addListener(_onEngineChanged);

      final AgentEngine? previous = _engine;
      previous?.removeListener(_onEngineChanged);
      previous?.dispose();
      if (!mounted) {
        engine.dispose();
        return;
      }
      setState(() {
        _engine = engine;
        _boundProjectId = project.id;
        _loading = false;
      });
      _followTail = true;
      _scrollToBottom(animate: false);
    } finally {
      _binding = false;
    }
  }

  void _onSettingsChanged() {
    final SettingsProvider? settings = _settings;
    if (settings == null || !mounted) {
      return;
    }
    final String? wanted = settings.engineProjectId;
    if (wanted != _boundProjectId) {
      // A bind touches the disk and the engine, so never do it inside the
      // notification that a provider is currently delivering.
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        // Re-checked at run time: a pick may already have bound this project
        // before the callback fires, and binding twice would reload the
        // transcript and rebuild the engine for nothing.
        if (mounted && settings.engineProjectId != _boundProjectId) {
          _bindProject(settings.engineProjectId);
        }
      });
      return;
    }
    final AgentEngine? engine = _engine;
    if (engine != null && engine.modelId != settings.engineModelId) {
      engine.setModel(ZynModel(id: settings.engineModelId));
    }
    setState(() {});
  }

  void _onEngineChanged() {
    if (!mounted) {
      return;
    }
    setState(() {});
    if (_followTail) {
      _scrollToBottom();
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) {
      return;
    }
    final bool atBottom =
        _scroll.position.maxScrollExtent - _scroll.position.pixels < 80;
    if (atBottom != _followTail) {
      setState(() => _followTail = atBottom);
    }
  }

  /// Follows new activity only while the user is at the bottom: scrolling up to
  /// read something must not be yanked away by the next streamed token.
  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted || !_scroll.hasClients) {
        return;
      }
      final double target = _scroll.position.maxScrollExtent;
      if (!animate) {
        _scroll.jumpTo(target);
        return;
      }
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _probeHealth({bool silent = false}) async {
    final SettingsProvider settings = context.read<SettingsProvider>();
    if (!settings.hasApiKey) {
      setState(() {
        _status = EngineStatus.noKey;
        _statusDetail = 'No API key yet. zyn-api prints one at startup.';
      });
      if (!silent) {
        _snack(_statusDetail);
      }
      return;
    }
    try {
      final ZynHealth health = await ZynClient(
        baseUrl: settings.apiBaseUrl,
        apiKey: settings.apiKey,
      ).health();
      if (!mounted) {
        return;
      }
      setState(() {
        _status = health.isOk ? EngineStatus.ready : EngineStatus.offline;
        _statusDetail = health.summary;
      });
      if (!silent) {
        _snack(health.isOk ? 'Connected · ${health.summary}' : _statusDetail);
      }
    } on ZynApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _status = EngineStatus.offline;
        _statusDetail = error.friendlyMessage;
      });
      if (!silent) {
        _snack(error.friendlyMessage);
      }
    }
  }

  Future<void> _pickModel() async {
    final SettingsProvider settings = context.read<SettingsProvider>();
    final ZynModel? picked = await showZynModelPicker(
      context,
      baseUrl: settings.apiBaseUrl,
      apiKey: settings.apiKey,
      selectedId: settings.engineModelId,
    );
    if (picked == null || !mounted) {
      return;
    }
    await settings.setEngineModel(picked.id);
    _engine?.setModel(picked);
  }

  Future<void> _pickProject() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.xl)),
      ),
      builder: (BuildContext sheetContext) => FractionallySizedBox(
        heightFactor: 0.6,
        child: _ProjectSheet(
          projects: projects.projects,
          selectedId: _boundProjectId,
        ),
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    await context.read<SettingsProvider>().setEngineProject(picked);
    await _bindProject(picked);
  }

  Future<void> _createProject() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final String? name = await CreateProjectDialog.show(
      context,
      existingNames: projects.projects
          .map((Project project) => project.name)
          .toList(growable: false),
    );
    if (name == null || !mounted) {
      return;
    }
    final Project created = await projects.createProject(name: name);
    if (!mounted) {
      return;
    }
    await context.read<SettingsProvider>().setEngineProject(created.id);
    await _bindProject(created.id);
  }

  Future<void> _clearConversation() async {
    final AgentEngine? engine = _engine;
    if (engine == null) {
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Clear conversation?', style: AppText.cardTitle),
        content: Text(
          'The transcript for this project is deleted. Workspace files are not '
          'touched.',
          style: AppText.bodySecondary,
        ),
        actions: <Widget>[
          AppButton(
            label: 'Cancel',
            variant: AppButtonVariant.ghost,
            size: AppButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          AppButton(
            label: 'Clear',
            variant: AppButtonVariant.danger,
            size: AppButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await engine.clear();
    }
  }

  void _send(String text) {
    final AgentEngine? engine = _engine;
    if (engine == null) {
      return;
    }
    _followTail = true;
    engine.send(text);
    _scrollToBottom();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: AppText.bodySecondary),
        backgroundColor: AppColors.surface,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  EngineStatus get _headerStatus {
    if (_engine?.isRunning ?? false) {
      return EngineStatus.working;
    }
    if (!(_settings?.hasApiKey ?? false)) {
      return EngineStatus.noKey;
    }
    return _status;
  }

  String get _modelLabel {
    final String id = _settings?.engineModelId ?? SettingsProvider.autoModelId;
    if (id == SettingsProvider.autoModelId) {
      return 'Auto (free models)';
    }
    final String withoutProvider =
        id.contains('/') ? id.substring(id.lastIndexOf('/') + 1) : id;
    return withoutProvider
        .replaceAll(':free', '')
        .replaceAll('-free', '');
  }

  @override
  Widget build(BuildContext context) {
    // Watched so a project rename or deletion repaints the header.
    final ProjectProvider projects = context.watch<ProjectProvider>();
    final Project? project =
        _boundProjectId == null ? null : projects.byId(_boundProjectId!);
    final AgentEngine? engine = _engine;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AgentHeader(
              projectName: project?.name ?? 'No project selected',
              workspacePath: project == null
                  ? 'The agent needs a project to work in'
                  : '${project.id}/files · ${project.fileSummary}',
              status: _headerStatus,
              onPickProject: _pickProject,
              onTestConnection: () => _probeHealth(),
              onClear: _clearConversation,
            ),
            const Divider(height: 1, color: AppColors.border),
            Expanded(
              child: Stack(
                children: <Widget>[
                  Positioned.fill(child: _buildBody(project, engine)),
                  if (!_followTail && (engine?.events.isNotEmpty ?? false))
                    Positioned(
                      right: AppSpacing.lg,
                      bottom: AppSpacing.md,
                      child: _JumpToLatest(onTap: () {
                        setState(() => _followTail = true);
                        _scrollToBottom();
                      }),
                    ),
                ],
              ),
            ),
            if (engine != null && (engine.isRunning || engine.events.isNotEmpty))
              ExecutionStatusBar(
                isRunning: engine.isRunning,
                currentStep: engine.currentStep,
                stepCount: engine.stepCount,
                totalTokens: engine.totalTokens,
                contextLimit: engine.contextLimit,
              ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: AgentComposer(
                  isRunning: engine?.isRunning ?? false,
                  enabled: engine != null,
                  modelLabel: _modelLabel,
                  onSend: _send,
                  onStop: () => engine?.stop(),
                  onPickModel: _pickModel,
                  loadWorkspacePaths: _workspacePaths,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(Project? project, AgentEngine? engine) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.accent,
          ),
        ),
      );
    }
    if (project == null || engine == null) {
      return _NoProjectView(onCreate: _createProject);
    }
    if (engine.isEmpty) {
      return _EmptyChatView(project: project, statusDetail: _statusDetail);
    }
    return AgentTimeline(
      events: engine.events,
      controller: _scroll,
      onApprovePlan: (AgentEvent event, bool approved) =>
          engine.resolvePlan(approved),
    );
  }

  /// Context files come from the already-loaded project, so opening the sheet
  /// costs no disk scan.
  Future<List<String>> _workspacePaths() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final String? id = _boundProjectId;
    if (id == null) {
      return const <String>[];
    }
    final Project? project = projects.byId(id);
    if (project == null) {
      return const <String>[];
    }
    return project.files
        .map((WorkspaceFile file) => file.relativePath)
        .toList(growable: false);
  }
}

/// Shown until the agent has a project to work in.
class _NoProjectView extends StatelessWidget {
  const _NoProjectView({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SoftIconTile(
              icon: Icons.create_new_folder_outlined,
              size: 64,
              radius: AppRadii.lg,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Pick a workspace first',
              style: AppText.cardTitle.copyWith(fontSize: 17),
            ),
            const SizedBox(height: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                'The agent works inside one project at a time, so it can never '
                'reach another project\'s files. Create a project to start.',
                textAlign: TextAlign.center,
                style: AppText.bodySecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
            AppButton(
              label: 'New project',
              icon: Icons.add_rounded,
              onPressed: onCreate,
            ),
          ],
        ),
      ),
    );
  }
}

/// An empty but ready conversation.
class _EmptyChatView extends StatelessWidget {
  const _EmptyChatView({required this.project, required this.statusDetail});

  final Project project;
  final String statusDetail;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SoftIconTile(
              icon: Icons.terminal_rounded,
              size: 64,
              radius: AppRadii.lg,
              background: AppColors.accentSoft,
              foreground: AppColors.accent,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'What should we build in ${project.name}?',
              textAlign: TextAlign.center,
              style: AppText.cardTitle.copyWith(fontSize: 17),
            ),
            const SizedBox(height: AppSpacing.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                'The agent can read and write this project\'s files, search '
                'them and run commands in its workspace. Every action shows up '
                'in the timeline as it happens.',
                textAlign: TextAlign.center,
                style: AppText.bodySecondary,
              ),
            ),
            if (statusDetail.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(
                statusDetail,
                textAlign: TextAlign.center,
                style: AppText.caption,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Back to the newest activity" affordance for a scrolled-up transcript.
class _JumpToLatest extends StatelessWidget {
  const _JumpToLatest({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: const StadiumBorder(
        side: BorderSide(color: AppColors.border),
      ),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.arrow_downward_rounded,
                size: 15,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text('Latest', style: AppText.pill),
            ],
          ),
        ),
      ),
    );
  }
}

/// Project chooser for the header chip.
class _ProjectSheet extends StatelessWidget {
  const _ProjectSheet({required this.projects, required this.selectedId});

  final List<Project> projects;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        const SizedBox(height: AppSpacing.md),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: AppColors.border,
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Agent workspace', style: AppText.cardTitle),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'The agent can only touch the selected project.',
                style: AppText.caption,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: projects.isEmpty
              ? Center(
                  child: Text(
                    'No projects yet.',
                    style: AppText.bodySecondary,
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.lg,
                  ),
                  itemCount: projects.length,
                  itemBuilder: (BuildContext context, int index) {
                    final Project project = projects[index];
                    final bool selected = project.id == selectedId;
                    return InkWell(
                      onTap: () => Navigator.of(context).pop(project.id),
                      borderRadius: BorderRadius.circular(AppRadii.sm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.sm,
                          horizontal: AppSpacing.xs,
                        ),
                        child: Row(
                          children: <Widget>[
                            SoftIconTile(
                              icon: Icons.folder_rounded,
                              size: 34,
                              radius: AppRadii.xs,
                              background: AppColors.surfaceMuted,
                              foreground: selected
                                  ? AppColors.accent
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    project.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.body.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    '${project.fileSummary} · ${project.sizeLabel}',
                                    style: AppText.caption,
                                  ),
                                ],
                              ),
                            ),
                            if (selected)
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 20,
                                color: AppColors.success,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
