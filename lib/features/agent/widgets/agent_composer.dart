import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/agent/widgets/composer_context_sheet.dart';

/// The persistent composer: a multiline field, an add-context button, the model
/// chip and a send button that turns into a stop button while the agent runs.
class AgentComposer extends StatefulWidget {
  const AgentComposer({
    super.key,
    required this.isRunning,
    required this.modelLabel,
    required this.onSend,
    required this.onStop,
    required this.onPickModel,
    this.loadWorkspacePaths,
    this.enabled = true,
    this.hint = 'Ask AI or enter a command…',
  });

  final bool isRunning;
  final String modelLabel;
  final ValueChanged<String> onSend;
  final VoidCallback onStop;
  final VoidCallback onPickModel;

  /// Workspace file paths offered by the add button; hidden when null.
  final Future<List<String>> Function()? loadWorkspacePaths;
  final bool enabled;
  final String hint;

  @override
  State<AgentComposer> createState() => _AgentComposerState();
}

class _AgentComposerState extends State<AgentComposer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    // The send button has to follow the text, not just this widget's own state.
    _controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    _controller
      ..removeListener(_onTextChanged)
      ..dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  void _onTextChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  bool get _canSend =>
      widget.enabled && !widget.isRunning && _controller.text.trim().isNotEmpty;

  void _submit() {
    final String text = _controller.text.trim();
    if (text.isEmpty || widget.isRunning) {
      return;
    }
    _controller.clear();
    widget.onSend(text);
  }

  Future<void> _insertContext() async {
    final Future<List<String>> Function()? loader = widget.loadWorkspacePaths;
    if (loader == null) {
      return;
    }
    final String? picked = await showComposerContextSheet(context, loader);
    if (picked == null || !mounted) {
      return;
    }
    final String current = _controller.text.trimRight();
    final String next = current.isEmpty ? picked : '$current $picked';
    _controller
      ..text = next
      ..selection = TextSelection.collapsed(offset: next.length);
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.xl),
        border: Border.all(
          color: _focused ? AppColors.accent : AppColors.border,
          width: _focused ? 1.4 : 1,
        ),
        boxShadow: AppShadows.card,
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            enabled: widget.enabled,
            minLines: 1,
            maxLines: 6,
            cursorColor: AppColors.accent,
            style: AppText.body,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: AppText.body.copyWith(color: AppColors.textMuted),
              border: InputBorder.none,
              isCollapsed: true,
              contentPadding: const EdgeInsets.symmetric(
                vertical: AppSpacing.sm,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: <Widget>[
              _IconCircle(
                icon: Icons.add_rounded,
                size: 42,
                onTap: widget.enabled ? _insertContext : null,
                tooltip: 'Add workspace file as context',
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _ModelChip(
                    label: widget.modelLabel,
                    onTap: widget.enabled ? widget.onPickModel : null,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              _SendButton(
                isRunning: widget.isRunning,
                canSend: _canSend,
                onSend: _submit,
                onStop: widget.onStop,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Circular outline button used for the secondary composer actions.
class _IconCircle extends StatelessWidget {
  const _IconCircle({
    required this.icon,
    required this.size,
    required this.onTap,
    this.tooltip,
  });

  final IconData icon;
  final double size;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Tooltip(
      message: tooltip ?? '',
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.border),
            color: AppColors.surface,
          ),
          child: Icon(
            icon,
            size: 20,
            color: enabled ? AppColors.textSecondary : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

/// Send ⇄ stop. While the agent runs this is the only way to interrupt it.
class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.isRunning,
    required this.canSend,
    required this.onSend,
    required this.onStop,
  });

  final bool isRunning;
  final bool canSend;
  final VoidCallback onSend;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final bool stop = isRunning;
    final Color background = stop
        ? AppColors.danger
        : (canSend ? AppColors.accent : AppColors.surfaceMuted);
    final Color foreground = stop || canSend
        ? AppColors.textOnAccent
        : AppColors.textMuted;

    return Tooltip(
      message: stop ? 'Stop' : 'Send',
      child: InkWell(
        onTap: stop ? onStop : (canSend ? onSend : null),
        customBorder: const CircleBorder(),
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: background, shape: BoxShape.circle),
          child: Icon(
            stop ? Icons.stop_rounded : Icons.arrow_upward_rounded,
            size: stop ? 22 : 20,
            color: foreground,
          ),
        ),
      ),
    );
  }
}

/// The model the next turn will use, tappable to switch engine models.
class _ModelChip extends StatelessWidget {
  const _ModelChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.grid_view_rounded,
              size: 14,
              color: AppColors.accent,
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.pill.copyWith(color: AppColors.textPrimary),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
