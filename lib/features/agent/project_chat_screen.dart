import 'dart:async';

import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/data/api/zyn_api_exception.dart';
import 'package:opencode/data/api/zyn_client.dart';
import 'package:opencode/data/api/zyn_models.dart';
import 'package:opencode/features/agent/widgets/agent_composer.dart';
import 'package:opencode/features/agent/widgets/agent_timeline.dart';
import 'package:opencode/features/agent/widgets/execution_status_bar.dart';
import 'package:opencode/features/agent/widgets/zyn_model_picker.dart';
import 'package:opencode/features/ide/ide_screen.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:opencode/services/agent_engine.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/screen_header.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:opencode/state/settings_provider.dart';
import 'package:provider/provider.dart';

/// How the engine looks from the outside, shown next to the project name.
enum _EngineStatus { ready, working, noKey, offline, idle }

/// The chat for exactly one project — the project's entry point.
///
/// This screen owns that project's engine, transcript and sandbox, and it never
/// reads another project's data. Isolation is structural rather than a rule the
/// screen has to remember: the engine is built over `sandboxFor(projectId)` and
/// its transcript is persisted to that same project, so two projects cannot
/// share context even by accident.
class ProjectChatScreen extends StatefulWidget {
  const ProjectChatScreen({super.key, required this.projectId});

  final String projectId;

  @override
  State<ProjectChatScreen> createState() => _ProjectChatScreenState();
}

class _ProjectChatScreenState extends State<ProjectChatScreen> {
  final ScrollController _scroll = ScrollController();

  AgentEngine? _engine;
  bool _loading = true;
  bool _missing = false;
  bool _followTail = true;
  _EngineStatus _status = _EngineStatus.idle;
  ZynModel? _model;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // Deferred: the providers are not readable during initState, and building
    // the engine touches the file system.
    WidgetsBinding.instance.addPostFrameCallback((Duration _) => _boot());
  }

  @override
  void dispose() {
    _engine?.removeListener(_onEngineChanged);
    _engine?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final SettingsProvider settings = context.read<SettingsProvider>();
    final Project? project = projects.byId(widget.projectId);
    if (project == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _missing = true;
        });
      }
      return;
    }

    final List<AgentEvent> restored =
        await projects.loadAgentTimeline(widget.projectId);
    if (!mounted) {
      return;
    }

    final AgentEngine engine = AgentEngine(
      sandbox: projects.sandboxFor(widget.projectId),
      projectName: project.name,
      // Built per request from the current settings, so changing the endpoint or
      // key in Settings applies to the next turn without recreating the engine.
      clientFactory: () => ZynClient(
        baseUrl: settings.apiBaseUrl,
        apiKey: settings.apiKey,
      ),
      restored: restored,
      persist: (List<AgentEvent> events) =>
          projects.saveAgentTimeline(widget.projectId, events),
    );
    engine.addListener(_onEngineChanged);

    setState(() {
      _engine = engine;
      _loading = false;
    });
    await _probe();
  }

  void _onEngineChanged() {
    if (!mounted) {
      return;
    }
    final bool wasWorking = _status == _EngineStatus.working;
    setState(() {
      if (_engine?.isRunning == true) {
        _status = _EngineStatus.working;
      } else if (_status == _EngineStatus.working) {
        // The turn finished; whatever went wrong is already an error row.
        _status = _EngineStatus.ready;
      }
    });
    if (wasWorking && _engine?.isRunning != true) {
      // Tools write straight to the sandbox, so the file list the IDE and the
      // dashboard read has to be re-scanned or agent writes look missing.
      unawaited(context.read<ProjectProvider>().refresh());
    }
    if (_followTail) {
      WidgetsBinding.instance.addPostFrameCallback((Duration _) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) {
      return;
    }
    final bool atBottom =
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 96;
    if (atBottom != _followTail) {
      setState(() => _followTail = atBottom);
    }
  }

  Future<void> _probe() async {
    final SettingsProvider settings = context.read<SettingsProvider>();
    if (!settings.hasApiKey) {
      if (mounted) {
        setState(() => _status = _EngineStatus.noKey);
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
      setState(
        () => _status = health.isOk ? _EngineStatus.ready : _EngineStatus.offline,
      );
    } on ZynApiException {
      if (mounted) {
        setState(() => _status = _EngineStatus.offline);
      }
    } on Object {
      // A probe must never break the screen: any transport failure is "offline".
      if (mounted) {
        setState(() => _status = _EngineStatus.offline);
      }
    }
  }

  Future<void> _send(String text) async {
    final AgentEngine? engine = _engine;
    if (engine == null || engine.isRunning) {
      return;
    }
    _followTail = true;
    await engine.send(text);
  }

  void _stop() => _engine?.stop();

  Future<void> _pickModel() async {
    final SettingsProvider settings = context.read<SettingsProvider>();
    final ZynModel? picked = await showZynModelPicker(
      context,
      baseUrl: settings.apiBaseUrl,
      apiKey: settings.apiKey,
      selectedId: _engine?.modelId ?? settings.engineModelId,
    );
    if (picked == null || !mounted) {
      return;
    }
    _engine?.setModel(picked);
    await settings.setEngineModel(picked.id);
    if (mounted) {
      setState(() => _model = picked);
    }
  }

  Future<void> _clear() async {
    final AgentEngine? engine = _engine;
    if (engine == null || engine.isRunning) {
      return;
    }
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Clear this conversation?'),
        content: const Text(
          'The transcript is deleted from this project only. Files in the '
          'workspace are not touched.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    engine.clear();
    final ProjectProvider projects = context.read<ProjectProvider>();
    await projects.saveAgentTimeline(widget.projectId, engine.events);
    if (mounted) {
      setState(() {});
    }
  }

  void _jumpToLatest() {
    setState(() => _followTail = true);
    if (!_scroll.hasClients) {
      return;
    }
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOut,
    );
  }

  void _openIde() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => IdeScreen(projectId: widget.projectId),
      ),
    );
  }

  /// Feeds the composer's "+" sheet from this project's own files.
  Future<List<String>> _workspacePaths() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    await projects.refreshProject(widget.projectId);
    final Project? project = projects.byId(widget.projectId);
    if (project == null) {
      return const <String>[];
    }
    return project.sortedFiles
        .map((WorkspaceFile file) => file.relativePath)
        .take(200)
        .toList(growable: false);
  }

  String _modelLabel(AgentEngine? engine) {
    final ZynModel? model = _model;
    if (model != null) {
      return model.shortLabel;
    }
    final String id = (engine?.modelId ?? 'auto').trim();
    return id.isEmpty || id == 'auto' ? 'Auto' : id;
  }

  @override
  Widget build(BuildContext context) {
    final Project? project =
        context.watch<ProjectProvider>().byId(widget.projectId);

    if (_missing || project == null) {
      return _MissingProject(onBack: () => Navigator.of(context).maybePop());
    }

    final AgentEngine? engine = _engine;

    return Scaffold(
      backgroundColor: AppColors.background,
      // The keyboard resizes the body instead of covering the composer.
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            ScreenHeader(
              dense: true,
              title: project.name,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _StatusPill(status: _status, onTap: _probe),
                  const SizedBox(width: AppSpacing.xs),
                  _HeaderMenu(
                    onOpenIde: _openIde,
                    onClear: _clear,
                    canClear: engine != null && !(engine.isRunning),
                  ),
                ],
              ),
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: _loading || engine == null
                  ? const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      ),
                    )
                  : Stack(
                      children: <Widget>[
                        if (engine.isEmpty)
                          _EmptyChat(onOpenIde: _openIde)
                        else
                          AgentTimeline(
                            events: engine.events,
                            controller: _scroll,
                            onApprovePlan: (AgentEvent _, bool approved) =>
                                engine.resolvePlan(approved),
                          ),
                        if (!_followTail)
                          Positioned(
                            right: AppSpacing.lg,
                            bottom: AppSpacing.md,
                            child: _JumpToLatest(onTap: _jumpToLatest),
                          ),
                      ],
                    ),
            ),
            // Live only: a finished turn already ends with its own summary line,
            // so an idle chat must not keep a stale progress strip above the
            // composer.
            if (engine != null && engine.isRunning)
              ExecutionStatusBar(
                isRunning: engine.isRunning,
                currentStep: engine.currentStep,
                stepCount: engine.stepCount,
                totalTokens: engine.totalTokens,
                contextLimit: engine.contextLimit,
              ),
            // Bottom inset is the keyboard's job (resizeToAvoidBottomInset) plus
            // the gesture/nav bar, so the composer never hides the last message.
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.xs,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: AgentComposer(
                  isRunning: engine?.isRunning ?? false,
                  enabled: engine != null && !_loading,
                  modelLabel: _modelLabel(engine),
                  onSend: _send,
                  onStop: _stop,
                  onPickModel: _pickModel,
                  loadWorkspacePaths: _workspacePaths,
                  hint: 'Ask the agent about ${project.name}…',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Overflow menu holding the two actions that used to sit under the composer.
///
/// Moving them here reclaims a whole row of vertical space on every chat screen
/// and keeps the header to: back, title, status dot, menu.
class _HeaderMenu extends StatelessWidget {
  const _HeaderMenu({
    required this.onOpenIde,
    required this.onClear,
    required this.canClear,
  });

  final VoidCallback onOpenIde;
  final VoidCallback onClear;
  final bool canClear;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'More',
      padding: EdgeInsets.zero,
      offset: const Offset(0, 34),
      color: AppColors.surface,
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: AppRadii.smAll),
      icon: const Icon(
        Icons.more_horiz_rounded,
        size: 20,
        color: AppColors.textSecondary,
      ),
      onSelected: (String value) {
        if (value == 'files') {
          onOpenIde();
        } else if (value == 'clear') {
          onClear();
        }
      },
      itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(
          value: 'files',
          height: 42,
          child: _MenuRow(
            icon: Icons.folder_open_rounded,
            label: 'Browse files',
          ),
        ),
        PopupMenuItem<String>(
          value: 'clear',
          height: 42,
          enabled: canClear,
          child: const _MenuRow(
            icon: Icons.delete_sweep_rounded,
            label: 'Clear chat',
          ),
        ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 17, color: AppColors.textSecondary),
        const SizedBox(width: AppSpacing.sm),
        Text(label, style: AppText.body),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.onTap});

  final _EngineStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // A dot, not a pill: the header should read as a title, and the state is
    // only interesting when it is not "ready".
    final (String label, Color color) = switch (status) {
      _EngineStatus.ready => ('Engine ready', AppColors.success),
      _EngineStatus.working => ('Working', AppColors.accent),
      _EngineStatus.noKey => ('Engine not configured', AppColors.accentAlt),
      _EngineStatus.offline => ('Engine offline', AppColors.danger),
      _EngineStatus.idle => ('Idle', AppColors.textMuted),
    };

    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
      ),
    );
  }
}

class _JumpToLatest extends StatelessWidget {
  const _JumpToLatest({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: const Padding(
          padding: EdgeInsets.all(AppSpacing.sm),
          child: Icon(
            Icons.arrow_downward_rounded,
            size: 18,
            color: AppColors.accent,
          ),
        ),
      ),
    );
  }
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({required this.onOpenIde});

  final VoidCallback onOpenIde;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SoftIconTile(
              size: 52,
              radius: 16,
              icon: Icons.terminal_rounded,
              background: AppColors.accentSoft,
              foreground: AppColors.accent,
              borderColor: AppColors.beige,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'This project has its own chat',
              style: AppText.cardTitle.copyWith(fontSize: 15),
            ),
            const SizedBox(height: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                'Ask for a file, a fix or a whole feature. The agent can only '
                'read and change files inside this project, and the transcript '
                'stays with it.',
                textAlign: TextAlign.center,
                style: AppText.bodySecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            AppButton(
              label: 'Browse files',
              icon: Icons.folder_open_rounded,
              variant: AppButtonVariant.secondary,
              onPressed: onOpenIde,
            ),
          ],
        ),
      ),
    );
  }
}

class _MissingProject extends StatelessWidget {
  const _MissingProject({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            ScreenHeader(title: 'Chat', onBack: onBack),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(
                    'This project no longer exists.\nIts workspace was deleted.',
                    textAlign: TextAlign.center,
                    style: AppText.bodySecondary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
