import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/agent/widgets/assistant_message.dart';
import 'package:opencode/features/agent/widgets/plan_approval_row.dart';
import 'package:opencode/features/agent/widgets/reasoning_row.dart';
import 'package:opencode/features/agent/widgets/tool_activity_row.dart';
import 'package:opencode/models/agent_event.dart';

/// The scrollable agent transcript.
///
/// Owns the scroll view (rather than being wrapped by one) so the screen can
/// hand it the same [ScrollController] it watches for "is the user at the
/// bottom?" decisions while the agent streams.
class AgentTimeline extends StatelessWidget {
  const AgentTimeline({
    super.key,
    required this.events,
    required this.controller,
    this.onApprovePlan,
  });

  final List<AgentEvent> events;
  final ScrollController controller;

  /// Called with the decision when the user answers a plan row.
  final void Function(AgentEvent event, bool approved)? onApprovePlan;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      itemCount: events.length,
      itemBuilder: (BuildContext context, int index) {
        final AgentEvent event = events[index];
        return Padding(
          padding: _spacingFor(
            event.kind,
            previous: index == 0 ? null : events[index - 1].kind,
          ),
          child: _EventView(
            event: event,
            onApprovePlan: onApprovePlan,
          ),
        );
      },
    );
  }

  /// Activity rows sit almost flush against each other (2 px), because a long
  /// run is a sequence of steps, not a list of paragraphs. Only prose and turn
  /// boundaries get breathing room — that contrast is what makes the transcript
  /// scannable.
  static EdgeInsets _spacingFor(AgentEventKind kind, {AgentEventKind? previous}) {
    switch (kind) {
      case AgentEventKind.user:
        return const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.sm);
      case AgentEventKind.assistant:
        // More air below prose than between tool rows: this is where the
        // assistant's answer ends and its actions begin.
        return const EdgeInsets.only(bottom: AppSpacing.md);
      case AgentEventKind.reasoning:
        return const EdgeInsets.only(bottom: AppSpacing.xs);
      case AgentEventKind.tool:
        // The first tool after prose needs a little air; the rest stay tight.
        final bool afterProse = previous != AgentEventKind.tool;
        return EdgeInsets.only(top: afterProse ? AppSpacing.xs : 0);
      case AgentEventKind.plan:
        return const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.sm);
      case AgentEventKind.completed:
        return const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.md);
      case AgentEventKind.error:
        return const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.md);
    }
  }
}

class _EventView extends StatelessWidget {
  const _EventView({required this.event, this.onApprovePlan});

  final AgentEvent event;
  final void Function(AgentEvent event, bool approved)? onApprovePlan;

  @override
  Widget build(BuildContext context) {
    switch (event.kind) {
      case AgentEventKind.user:
        return _UserPrompt(text: event.text);
      case AgentEventKind.assistant:
        return AssistantMessage(text: event.text);
      case AgentEventKind.reasoning:
        return ReasoningRow(event: event);
      case AgentEventKind.tool:
        return ToolActivityRow(event: event);
      case AgentEventKind.plan:
        return PlanApprovalRow(
          event: event,
          onDecision: onApprovePlan == null
              ? null
              : (bool approved) => onApprovePlan!(event, approved),
        );
      case AgentEventKind.completed:
        return _TurnFooter(event: event);
      case AgentEventKind.error:
        return _ErrorNotice(event: event);
    }
  }
}

/// The prompt the user typed, as a right-aligned bubble.
///
/// Right alignment plus a tinted surface is what separates "me" from "the
/// agent" at a glance; the assistant deliberately has no bubble so its code
/// blocks can use the full width.
class _UserPrompt extends StatelessWidget {
  const _UserPrompt({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.86,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppRadii.md),
              topRight: Radius.circular(AppRadii.md),
              bottomLeft: Radius.circular(AppRadii.md),
              bottomRight: Radius.circular(AppRadii.xs),
            ),
            border: Border.all(color: AppColors.accent.withAlpha(28)),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Text(text, style: AppText.body),
        ),
      ),
    );
  }
}

/// End-of-turn summary. Deliberately quiet: the numbers also live in the status
/// bar, this only marks where a turn ended.
class _TurnFooter extends StatelessWidget {
  const _TurnFooter({required this.event});

  final AgentEvent event;

  @override
  Widget build(BuildContext context) {
    final List<String> parts = <String>[];
    if (event.steps > 0) {
      parts.add('${event.steps} ${event.steps == 1 ? 'step' : 'steps'}');
    }
    if (event.totalTokens > 0) {
      parts.add('${(event.totalTokens / 1000).toStringAsFixed(1)}k tokens');
    }
    if (event.elapsedMs > 0) {
      parts.add('${(event.elapsedMs / 1000).round()} s');
    }
    return Row(
      children: <Widget>[
        const Expanded(child: Divider(color: AppColors.border, height: 1)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          child: Text(
            parts.isEmpty ? event.text : '${event.text} · ${parts.join(' · ')}',
            style: AppText.caption,
          ),
        ),
        const Expanded(child: Divider(color: AppColors.border, height: 1)),
      ],
    );
  }
}

/// A failure the user can act on: bad key, unreachable engine, quota.
///
/// A failure restored from history is rendered muted and labelled instead:
/// reopening a chat must not look like something just broke.
class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.event});

  final AgentEvent event;

  @override
  Widget build(BuildContext context) {
    final bool past = event.historical;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: past ? AppColors.surfaceMuted : AppColors.dangerSoft,
        borderRadius: AppRadii.smAll,
        border: Border.all(
          color: past ? AppColors.border : AppColors.danger.withAlpha(60),
        ),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            past ? Icons.history_rounded : Icons.error_outline_rounded,
            size: 16,
            color: past ? AppColors.textMuted : AppColors.danger,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (past)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      'Previous attempt',
                      style: AppText.caption.copyWith(
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Text(
                  event.text,
                  style: AppText.body.copyWith(
                    color: past ? AppColors.textSecondary : AppColors.danger,
                  ),
                ),
                if (event.detail != null && event.detail!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xxs),
                    // Errors often carry a path or an exit code: wrap it instead
                    // of cutting it off, and let the user select it.
                    child: SelectableText(
                      event.detail!,
                      style: past
                          ? AppText.caption.copyWith(color: AppColors.textMuted)
                          : AppText.caption,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
