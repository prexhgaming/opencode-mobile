import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/agent/widgets/composer_context_sheet.dart';

/// The persistent chat input.
///
/// Layout is deliberately simple and predictable, even on a small phone:
///
/// ```
/// ┌──────────────────────────────────────┐
/// │ prompt text (grows, then scrolls)    │
/// ├──────────────────────────────────────┤
/// │ [+ context]   [model ▾]      [send]  │
/// └──────────────────────────────────────┘
/// ```
///
/// The field grows with the text up to [maxFieldHeight] and then scrolls
/// internally, so a long prompt stays editable without pushing the transcript
/// off screen. The draft lives in this widget's state, which is why switching
/// models, opening the context sheet or scrolling the conversation never loses
/// it.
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

  /// Tallest the field may get before it scrolls instead of growing.
  static const double maxFieldHeight = 132;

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
    // The send button follows the text, not just this widget's own state.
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
    // Append instead of replacing: the draft typed before opening the sheet is
    // part of the message.
    final String current = _controller.text.trimRight();
    final String next = current.isEmpty ? picked : '$current $picked';
    _controller
      ..text = next
      ..selection = TextSelection.collapsed(offset: next.length);
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final Color borderColor = _focused ? AppColors.accent : AppColors.border;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppRadii.lgAll,
        border: Border.all(
          color: borderColor,
          width: _focused ? 1.4 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Prompt area. Padding lives here, not on the whole card, so the
          // toolbar below keeps a full-width baseline for its divider.
          ConstrainedBox(
            constraints: const BoxConstraints(
              maxHeight: AgentComposer.maxFieldHeight,
            ),
            child: CallbackShortcuts(
              // Hardware keyboards (tablets, DeX) get the usual send chord; the
              // soft keyboard keeps Enter = newline, which is what multiline
              // code input needs.
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.enter, control: true):
                    _submit,
                const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                    _submit,
              },
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                // Prompts here are often paths, commands and snippets: automatic
                // capitalisation and autocorrect would rewrite them.
                textCapitalization: TextCapitalization.none,
                autocorrect: false,
                // Smart punctuation mangles code and paths.
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                cursorColor: AppColors.accent,
                style: AppText.body.copyWith(color: AppColors.textPrimary),
                scrollPadding: const EdgeInsets.only(bottom: 48),
                onTapOutside: (PointerDownEvent _) => _focusNode.unfocus(),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: AppText.body.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.md,
                    AppSpacing.sm,
                  ),
                ),
              ),
            ),
          ),
          // Toolbar: one row, evenly spaced, with a clear divider so it reads
          // as a footer of the input rather than a floating strip of buttons.
          Container(
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: AppColors.border),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.xs,
            ),
            child: Row(
              children: <Widget>[
                if (widget.loadWorkspacePaths != null)
                  _ToolbarButton(
                    icon: Icons.add_rounded,
                    label: 'Context',
                    onTap: widget.enabled ? _insertContext : null,
                    tooltip: 'Add a workspace file as context',
                  ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _ModelChip(
                      label: widget.modelLabel,
                      onTap: widget.enabled ? widget.onPickModel : null,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                _SendButton(
                  isRunning: widget.isRunning,
                  canSend: _canSend,
                  onSend: _submit,
                  onStop: widget.onStop,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Toolbar action with a visible label: an icon-only square was too easy to
/// miss next to the model chip on a phone.
class _ToolbarButton extends StatelessWidget {
  const _ToolbarButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.smAll,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xxs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                icon,
                size: 17,
                color: enabled ? AppColors.textSecondary : AppColors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xxs),
              Text(
                label,
                style: AppText.caption.copyWith(
                  color: enabled ? AppColors.textSecondary : AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
    final bool active = stop || canSend;
    final Color background = stop
        ? AppColors.danger
        : (canSend ? AppColors.accent : AppColors.surfaceMuted);
    final Color foreground = active
        ? AppColors.textOnAccent
        : AppColors.textMuted.withAlpha(0x8A);

    return Tooltip(
      message: stop ? 'Stop' : 'Send',
      child: Material(
        color: background,
        borderRadius: AppRadii.smAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: stop ? onStop : (canSend ? onSend : null),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  stop ? Icons.stop_rounded : Icons.arrow_upward_rounded,
                  size: 17,
                  color: foreground,
                ),
                const SizedBox(width: AppSpacing.xxs),
                Text(
                  stop ? 'Stop' : 'Send',
                  style: AppText.caption.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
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
      borderRadius: AppRadii.smAll,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs + 2,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: AppRadii.smAll,
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.auto_awesome_rounded,
              size: 13,
              color: AppColors.accent,
            ),
            const SizedBox(width: AppSpacing.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 132),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.xxs),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
