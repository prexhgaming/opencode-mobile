import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/shared/widgets/file_type_icon.dart';

/// One tool execution, in the compact form the references use: icon, target,
/// what happened to it, and how long it took. Tapping expands the output.
///
/// Expansion lives in this widget's own state (keyed by event id upstream), so
/// it survives the constant rebuilds of a streaming conversation.
class ToolActivityRow extends StatefulWidget {
  const ToolActivityRow({super.key, required this.event});

  final AgentEvent event;

  @override
  State<ToolActivityRow> createState() => _ToolActivityRowState();
}

class _ToolActivityRowState extends State<ToolActivityRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final AgentEvent event = widget.event;
    final String detail = (event.detail ?? '').trim();
    final bool hasDetail = detail.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          onTap: hasDetail ? () => setState(() => _expanded = !_expanded) : null,
          borderRadius: BorderRadius.circular(AppRadii.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
            child: Row(
              children: <Widget>[
                _Leading(kind: event.toolKind, target: event.toolTarget ?? ''),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: _title(event)),
                if (event.addedLines > 0)
                  _DeltaChip(
                    label: '+${event.addedLines}',
                    foreground: AppColors.success,
                    background: AppColors.successSoft,
                  ),
                if (event.removedLines > 0) ...<Widget>[
                  const SizedBox(width: AppSpacing.xs),
                  _DeltaChip(
                    label: '-${event.removedLines}',
                    foreground: AppColors.danger,
                    background: AppColors.dangerSoft,
                  ),
                ],
                const SizedBox(width: AppSpacing.sm),
                if (event.elapsedMs > 0)
                  Text(
                    Formatters.duration(event.elapsedMs),
                    style: AppText.caption,
                  ),
                const SizedBox(width: AppSpacing.sm),
                _StatusMark(status: event.status),
                if (hasDetail)
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                  )
                else
                  const SizedBox(width: 18),
              ],
            ),
          ),
        ),
        if (_expanded && hasDetail)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: AppSpacing.xxs, left: 26),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: AppRadii.xsAll,
              border: Border.all(color: AppColors.border),
            ),
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: ConstrainedBox(
              // Long output scrolls instead of being clipped: absolute paths and
              // exit codes are the whole point of expanding a row.
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  // No wrapping and no ellipsis: a path is never shortened, and
                  // the user can select it to copy.
                  child: SelectableText(
                    detail,
                    style: AppText.mono.copyWith(
                      fontSize: 11.5,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// `Terminal:` keeps its command in monospace; file tools show the path.
  Widget _title(AgentEvent event) {
    final String target = event.toolTarget ?? '';
    final TextStyle label = AppText.bodySecondary.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary,
    );
    if (event.toolKind == ToolKind.terminal) {
      return Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(
              text: 'Terminal: ',
              style: label,
            ),
            TextSpan(
              text: target,
              style: AppText.mono.copyWith(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    final String verb = event.toolVerb.isEmpty ? '' : ' (${event.toolVerb})';
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(text: target, style: label),
          if (verb.isNotEmpty)
            TextSpan(
              text: verb,
              style: label.copyWith(
                fontWeight: FontWeight.w400,
                color: AppColors.textMuted,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

}

/// Tool icon: language mark for files, symbols for everything else.
class _Leading extends StatelessWidget {
  const _Leading({required this.kind, required this.target});

  final ToolKind kind;
  final String target;

  @override
  Widget build(BuildContext context) {
    switch (kind) {
      case ToolKind.terminal:
        return _Boxed(
          child: Icon(
            Icons.terminal_rounded,
            size: 15,
            color: AppColors.accent,
          ),
        );
      case ToolKind.plan:
        return const Icon(
          Icons.check_circle_rounded,
          size: 20,
          color: AppColors.success,
        );
      case ToolKind.search:
        return const _Boxed(
          child: Icon(Icons.search_rounded, size: 15, color: AppColors.accentAlt),
        );
      case ToolKind.network:
        return const _Boxed(
          child: Icon(Icons.public_rounded, size: 15, color: AppColors.accentAlt),
        );
      case ToolKind.list:
        return const _Boxed(
          child: Icon(
            Icons.folder_open_rounded,
            size: 15,
            color: AppColors.accentAlt,
          ),
        );
      case ToolKind.unknown:
        return const _Boxed(
          child: Icon(
            Icons.extension_outlined,
            size: 15,
            color: AppColors.textSecondary,
          ),
        );
      case ToolKind.read:
      case ToolKind.write:
      case ToolKind.edit:
        return FileTypeIcon(path: target, size: 20);
    }
  }
}

/// Small square badge used for the non-file tools.
class _Boxed extends StatelessWidget {
  const _Boxed({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.xs),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

/// `+447` / `-2` change indicators.
class _DeltaChip extends StatelessWidget {
  const _DeltaChip({
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadii.xs),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        label,
        style: AppText.pill.copyWith(color: foreground),
      ),
    );
  }
}

/// Running spinner, success tick, failure mark or the "needs you" dot.
class _StatusMark extends StatelessWidget {
  const _StatusMark({required this.status});

  final AgentEventStatus status;

  @override
  Widget build(BuildContext context) {
    switch (status) {
      case AgentEventStatus.running:
        return const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 1.6,
            color: AppColors.textMuted,
          ),
        );
      case AgentEventStatus.success:
        return const Icon(
          Icons.check_circle_rounded,
          size: 16,
          color: AppColors.success,
        );
      case AgentEventStatus.failed:
        return const Icon(
          Icons.error_rounded,
          size: 16,
          color: AppColors.danger,
        );
      case AgentEventStatus.waiting:
        return const Icon(
          Icons.pending_rounded,
          size: 16,
          color: AppColors.accent,
        );
    }
  }
}
