import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';

/// Name dialog used for **creating** and **renaming** a project.
///
/// Creating always produces an empty, fully isolated workspace, so the dialog
/// explains what will happen instead of offering project templates.
class CreateProjectDialog extends StatefulWidget {
  const CreateProjectDialog({
    super.key,
    this.title = 'New project',
    this.subtitle = 'Creates an isolated workspace',
    this.submitLabel = 'Create project',
    this.hintText = 'my-mobile-app',
    this.showWorkspaceNote = true,
    this.initialName = '',
    this.existingNames = const <String>[],
  });

  final String title;
  final String subtitle;
  final String submitLabel;
  final String hintText;

  /// Shows the "starts as an empty workspace" note (create mode only).
  final bool showWorkspaceNote;

  final String initialName;

  /// Used for duplicate-name validation.
  final List<String> existingNames;

  /// Opens the dialog and returns the entered name, or `null` when cancelled.
  static Future<String?> show(
    BuildContext context, {
    required List<String> existingNames,
  }) =>
      showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) =>
            CreateProjectDialog(existingNames: existingNames),
      );

  /// Opens the dialog in rename mode.
  static Future<String?> showRename(
    BuildContext context, {
    required String currentName,
    required List<String> otherNames,
  }) =>
      showDialog<String>(
        context: context,
        builder: (BuildContext dialogContext) => CreateProjectDialog(
          title: 'Rename project',
          subtitle: 'The workspace folder stays the same',
          submitLabel: 'Save name',
          hintText: currentName,
          showWorkspaceNote: false,
          initialName: currentName,
          existingNames: otherNames,
        ),
      );

  @override
  State<CreateProjectDialog> createState() => _CreateProjectDialogState();
}

class _CreateProjectDialogState extends State<CreateProjectDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);

  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String? _validate(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'Enter a project name';
    }
    if (trimmed.length < 2) {
      return 'Use at least 2 characters';
    }
    if (trimmed.length > 40) {
      return 'Keep it under 40 characters';
    }
    if (RegExp(r'[\\/:*?"<>|]').hasMatch(trimmed)) {
      return r'Avoid \ / : * ? " < > | in the name';
    }
    for (final String existing in widget.existingNames) {
      if (existing.trim().toLowerCase() == trimmed.toLowerCase()) {
        return 'A project with this name already exists';
      }
    }
    return null;
  }

  void _submit() {
    final String value = _controller.text;
    final String? error = _validate(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value.trim());
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: AppColors.surface,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.lg,
        ),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.xlAll),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const SoftIconTile(
                      size: 42,
                      radius: 13,
                      icon: Icons.create_new_folder_rounded,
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
                            widget.title,
                            style: AppText.cardTitle.copyWith(fontSize: 17),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            widget.subtitle,
                            style: AppText.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xl),
                TextField(
                  controller: _controller,
                  autofocus: true,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.done,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.deny(RegExp(r'[\\/:*?"<>|]')),
                  ],
                  onChanged: (String value) {
                    if (_error != null) {
                      setState(() => _error = null);
                    }
                  },
                  onSubmitted: (String value) => _submit(),
                  style: AppText.body,
                  decoration: InputDecoration(
                    labelText: 'Project name',
                    hintText: widget.hintText,
                    errorText: _error,
                    counterText: '',
                    filled: true,
                    fillColor: AppColors.background,
                    labelStyle: AppText.bodySecondary,
                    hintStyle: AppText.bodySecondary
                        .copyWith(color: AppColors.textMuted),
                    errorStyle: AppText.caption.copyWith(color: AppColors.danger),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.lg,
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
                    errorBorder: OutlineInputBorder(
                      borderRadius: AppRadii.mdAll,
                      borderSide: const BorderSide(color: AppColors.danger),
                    ),
                    focusedErrorBorder: OutlineInputBorder(
                      borderRadius: AppRadii.mdAll,
                      borderSide: const BorderSide(
                        color: AppColors.danger,
                        width: 1.6,
                      ),
                    ),
                  ),
                ),
                if (widget.showWorkspaceNote) ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceMuted,
                      borderRadius: AppRadii.mdAll,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Icon(
                          Icons.layers_outlined,
                          size: 18,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Text(
                            'Starts as an empty workspace with its own files/, '
                            'chat/ and meta/ folders — no template files and no '
                            'access to other projects.',
                            style: AppText.caption.copyWith(height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
                        label: widget.submitLabel,
                        icon: Icons.check_rounded,
                        onPressed: _submit,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
}
