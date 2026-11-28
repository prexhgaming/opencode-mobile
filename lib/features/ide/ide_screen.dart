import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/shared/widgets/app_pill.dart';
import 'package:opencode/shared/widgets/screen_header.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:provider/provider.dart';

/// The IDE works inside **one** project sandbox.
///
/// Every call is scoped with [widget.projectId], so this screen can only ever
/// read or write files of the project it was opened for.
class IdeScreen extends StatefulWidget {
  const IdeScreen({super.key, required this.projectId});

  final String projectId;

  @override
  State<IdeScreen> createState() => _IdeScreenState();
}

class _IdeScreenState extends State<IdeScreen> {
  final TextEditingController _editor = TextEditingController();

  String? _openPath;
  String? _openContent;
  bool _loadingFile = false;
  bool _editing = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // The agent writes straight to the sandbox, so re-scan on entry instead of
    // trusting the list loaded at app start.
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (mounted) {
        context.read<ProjectProvider>().refresh();
      }
    });
  }

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  /// Re-scans the workspace and reloads the open file.
  ///
  /// This is the manual counterpart to the automatic refresh after a turn: if
  /// the tree still looks stale, this proves whether the file is on disk or the
  /// view is.
  Future<void> _refresh() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    await projects.refresh();
    if (!mounted) {
      return;
    }
    final String? openPath = _openPath;
    if (openPath != null && !_editing) {
      await _openFile(openPath);
    }
  }

  // --- File actions --------------------------------------------------------

  Future<void> _openFile(String relativePath) async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    setState(() {
      _openPath = relativePath;
      _openContent = null;
      _loadingFile = true;
      _editing = false;
    });
    try {
      final String content =
          await projects.readFile(widget.projectId, relativePath);
      if (!mounted) {
        return;
      }
      setState(() {
        _openContent = content;
        _loadingFile = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _openContent = 'Could not read this file.\n\n$error';
        _loadingFile = false;
      });
    }
  }

  void _closeFile() {
    setState(() {
      _openPath = null;
      _openContent = null;
      _editing = false;
    });
  }

  void _startEditing() {
    setState(() {
      _editing = true;
      _editor.text = _openContent ?? '';
    });
  }

  void _cancelEditing() {
    setState(() => _editing = false);
  }

  Future<void> _save(String relativePath) async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      await projects.createFileWithBackup(
        widget.projectId,
        relativePath: relativePath,
        content: _editor.text,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _editing = false;
        _openContent = _editor.text;
      });
      messenger.showSnackBar(_snack('Saved $relativePath'));
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _saving = false);
      messenger.showSnackBar(_snack('Could not save the file: $error'));
    }
  }

  /// Shows the files that have a saved backup and restores the chosen one.
  Future<void> _restoreFile() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final List<String> paths =
        await projects.listRestorablePaths(widget.projectId);
    if (!mounted) {
      return;
    }
    if (paths.isEmpty) {
      messenger.showSnackBar(_snack('No saved backups for this project yet.'));
      return;
    }
    final String? picked = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        backgroundColor: AppColors.surface,
        title: Text('Restore a file', style: AppText.cardTitle),
        children: <Widget>[
          for (final String path in paths)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(path),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.history_rounded,
                      size: 17,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        path,
                        style: AppText.body,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) {
      return;
    }
    try {
      final WorkspaceFile? restored = await projects.restoreFileFromBackup(
        widget.projectId,
        picked,
      );
      if (restored == null) {
        messenger.showSnackBar(_snack('No backup was found for $picked.'));
        return;
      }
      await _refresh();
      if (!mounted) {
        return;
      }
      if (_openPath == picked) {
        await _openFile(picked);
      }
      messenger.showSnackBar(_snack('Restored $picked from backup'));
    } catch (error) {
      messenger.showSnackBar(_snack('Could not restore $picked: $error'));
    }
  }

  Future<void> _createFile() async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String? path = await _NewFileDialog.show(context);
    if (path == null || !mounted) {
      return;
    }
    try {
      await projects.createFile(widget.projectId, relativePath: path);
      messenger.showSnackBar(_snack('Created $path'));
      await _openFile(path);
    } catch (error) {
      messenger.showSnackBar(_snack('Could not create the file: $error'));
    }
  }

  Future<void> _deleteFile(String relativePath) async {
    final ProjectProvider projects = context.read<ProjectProvider>();
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String name = projects.byId(widget.projectId)?.name ?? widget.projectId;
    final bool confirmed = await _confirm(
      title: 'Delete file?',
      message: '"$relativePath" will be removed from "$name". '
          'Other projects are not affected.',
    );
    if (!confirmed) {
      return;
    }
    try {
      await projects.deleteFile(widget.projectId, relativePath);
      if (!mounted) {
        return;
      }
      if (_openPath == relativePath) {
        _closeFile();
      }
      messenger.showSnackBar(_snack('Deleted $relativePath'));
    } catch (error) {
      messenger.showSnackBar(_snack('Could not delete the file: $error'));
    }
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    String confirmLabel = 'Delete',
  }) async {
    final bool? result = await showDialog<bool>(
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
              Text(title, style: AppText.cardTitle.copyWith(fontSize: 17)),
              const SizedBox(height: AppSpacing.sm),
              Text(message, style: AppText.bodySecondary),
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
                      label: confirmLabel,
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
    return result ?? false;
  }

  SnackBar _snack(String message) => SnackBar(
        content: Text(message, style: AppText.bodySecondary),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.surface,
        duration: const Duration(milliseconds: 2200),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.mdAll),
        margin: const EdgeInsets.all(AppSpacing.lg),
      );

  // --- Build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ProjectProvider projects = context.watch<ProjectProvider>();
    final Project? project = projects.byId(widget.projectId);

    if (project == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Column(
            children: <Widget>[
              ScreenHeader(
                title: 'IDE',
                onBack: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    'This project is no longer available.',
                    style: AppText.bodySecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final String? openPath = _openPath;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            ScreenHeader(
              title: project.name,
              subtitle: 'Isolated workspace · ${project.fileSummary} · '
                  '${project.sizeLabel} · ${project.branchSummary}',
              onBack: () {
                if (openPath == null) {
                  Navigator.of(context).maybePop();
                } else {
                  _closeFile();
                }
              },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton(
                    tooltip: 'Restore a file from backup',
                    onPressed: _restoreFile,
                    icon: const Icon(
                      Icons.restore_rounded,
                      size: 19,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh workspace',
                    onPressed: _refresh,
                    icon: const Icon(
                      Icons.refresh_rounded,
                      size: 19,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  AppButton(
                    label: 'New file',
                    icon: Icons.note_add_rounded,
                    size: AppButtonSize.small,
                    onPressed: _createFile,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.md,
              ),
              child: Row(
                children: <Widget>[
                  AppPill(
                    label: 'files/ of ${project.id}',
                    icon: Icons.lock_outline_rounded,
                    background: AppColors.surfaceMuted,
                    foreground: AppColors.textSecondary,
                    borderColor: AppColors.border,
                    maxLabelWidth: 190,
                  ),
                  const Spacer(),
                  AppPill(
                    label: project.modelLabel,
                    icon: Icons.auto_awesome_rounded,
                    background: AppColors.accentSoft,
                    foreground: AppColors.accentDark,
                    iconColor: AppColors.accent,
                  ),
                ],
              ),
            ),
            Expanded(
              child: openPath == null
                  ? _buildFileList(project)
                  : _buildCodePanel(openPath),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFileList(Project project) {
    if (project.files.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const SoftIconTile(
                icon: Icons.folder_open_rounded,
                size: 72,
                radius: 22,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                'This workspace is empty',
                style: AppText.cardTitle,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'No files yet — the project keeps counting as empty on the '
                'dashboard until you add one.',
                style: AppText.bodySecondary,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xl),
              AppButton(
                label: 'Create a file',
                icon: Icons.note_add_rounded,
                onPressed: _createFile,
              ),
            ],
          ),
        ),
      );
    }

    final List<WorkspaceFile> files = project.files;
    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: _refresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.xxl,
        ),
        itemCount: files.length,
        itemBuilder: (BuildContext context, int index) {
          final WorkspaceFile file = files[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: AppCard(
              padding: EdgeInsets.zero,
              shadows: const <BoxShadow>[],
              onTap: () => _openFile(file.relativePath),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  AppSpacing.sm,
                  AppSpacing.xs,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: <Widget>[
                    SoftIconTile(
                      icon: _iconFor(file.extension),
                      size: 38,
                      radius: 12,
                      background: AppColors.surfaceMuted,
                      foreground: AppColors.textSecondary,
                      borderColor: AppColors.border,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            file.name,
                            style: AppText.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${file.sizeLabel} · '
                            '${Formatters.relativeTime(file.updatedAt)}',
                            style: AppText.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete file',
                      onPressed: () => _deleteFile(file.relativePath),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 34,
                        height: 34,
                      ),
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 19,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCodePanel(String openPath) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppColors.codeSurface,
          borderRadius: AppRadii.lgAll,
          border: Border.all(color: AppColors.codeBorder),
          boxShadow: AppShadows.raised,
        ),
        child: Column(
          children: <Widget>[
            _buildCodeHeader(openPath),
            Expanded(
              child: _loadingFile
                  ? const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      ),
                    )
                  : _editing
                      ? _buildEditor()
                      : _buildReader(_openContent ?? ''),
            ),
            _buildEditorActions(openPath),
          ],
        ),
      ),
    );
  }

  Widget _buildCodeHeader(String openPath) => Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.xs,
          AppSpacing.sm,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.codeBorder)),
        ),
        child: Row(
          children: <Widget>[
            const Icon(
              Icons.description_outlined,
              size: 16,
              color: AppColors.accent,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                openPath,
                style: AppText.caption.copyWith(
                  color: AppColors.codeText,
                  fontFamily: 'monospace',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              tooltip: _editing ? 'Cancel editing' : 'Edit file',
              onPressed: _editing ? _cancelEditing : _startEditing,
              icon: Icon(
                _editing ? Icons.close_rounded : Icons.edit_outlined,
                size: 18,
                color: AppColors.textMuted,
              ),
            ),
            IconButton(
              tooltip: 'Delete file',
              onPressed: () => _deleteFile(openPath),
              icon: const Icon(
                Icons.delete_outline_rounded,
                size: 18,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
      );

  Widget _buildReader(String content) {
    if (content.trim().isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Text(
            'This file is empty.\nTap the edit icon to write some content.',
            style: AppText.caption.copyWith(color: AppColors.codeText),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return SingleChildScrollView(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: SelectableText(content, style: AppText.mono),
      ),
    );
  }

  Widget _buildEditor() => Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: TextField(
          controller: _editor,
          autofocus: true,
          expands: true,
          maxLines: null,
          style: AppText.mono,
          cursorColor: AppColors.accent,
          keyboardType: TextInputType.multiline,
          textAlignVertical: TextAlignVertical.top,
          decoration: const InputDecoration(
            border: InputBorder.none,
            hintText: 'Write the file content here…',
            hintStyle: TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              fontFamily: 'monospace',
            ),
          ),
        ),
      );

  Widget _buildEditorActions(String openPath) {
    if (!_editing) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.codeBorder)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: AppButton(
              label: 'Cancel',
              variant: AppButtonVariant.secondary,
              onPressed: _cancelEditing,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: AppButton(
              label: _saving ? 'Saving…' : 'Save file',
              icon: Icons.check_rounded,
              onPressed: _saving ? null : () => _save(openPath),
            ),
          ),
        ],
      ),
    );
  }

  IconData _iconFor(String? extension) {
    switch (extension) {
      case 'dart':
      case 'kt':
      case 'java':
      case 'js':
      case 'ts':
        return Icons.code_rounded;
      case 'json':
      case 'yaml':
      case 'yml':
      case 'xml':
        return Icons.data_object_rounded;
      case 'md':
      case 'txt':
        return Icons.article_outlined;
      case 'png':
      case 'jpg':
      case 'webp':
      case 'svg':
        return Icons.image_outlined;
      default:
        return Icons.description_outlined;
    }
  }
}

/// Asks for a path and validates it with the same guard the sandbox uses, so an
/// invalid path is rejected before anything touches the file system.
class _NewFileDialog extends StatefulWidget {
  const _NewFileDialog();

  static Future<String?> show(BuildContext context) => showDialog<String>(
        context: context,
        builder: (BuildContext context) => const _NewFileDialog(),
      );

  @override
  State<_NewFileDialog> createState() => _NewFileDialogState();
}

class _NewFileDialogState extends State<_NewFileDialog> {
  final TextEditingController _pathController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pathController.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      final String safe =
          ProjectSandbox.sanitizeRelativePath(_pathController.text);
      Navigator.of(context).pop(safe);
    } on SandboxViolation catch (violation) {
      setState(() => _error = violation.message);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: AppColors.surface,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.xxl,
        ),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.xlAll),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const SoftIconTile(
                    icon: Icons.note_add_rounded,
                    size: 40,
                    radius: 12,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'New file',
                          style: AppText.cardTitle.copyWith(fontSize: 16),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Inside this project sandbox',
                          style: AppText.caption,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              TextField(
                controller: _pathController,
                autofocus: true,
                style: AppText.body,
                textInputAction: TextInputAction.done,
                onSubmitted: (String _) => _submit(),
                onChanged: (String _) {
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: 'File path',
                  hintText: 'src/main.dart',
                  errorText: _error,
                  filled: true,
                  fillColor: AppColors.background,
                  labelStyle: AppText.caption,
                  hintStyle: AppText.caption,
                  border: OutlineInputBorder(
                    borderRadius: AppRadii.mdAll,
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: AppRadii.mdAll,
                    borderSide: const BorderSide(color: AppColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: AppRadii.mdAll,
                    borderSide: const BorderSide(
                      color: AppColors.accent,
                      width: 1.6,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: <Widget>[
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Paths stay inside this project: "..", absolute paths '
                      'and drive letters are rejected.',
                      style: AppText.caption,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: <Widget>[
                  Expanded(
                    child: AppButton(
                      label: 'Cancel',
                      variant: AppButtonVariant.ghost,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: AppButton(
                      label: 'Create',
                      icon: Icons.add_rounded,
                      onPressed: _submit,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}
