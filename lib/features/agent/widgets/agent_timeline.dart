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
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      itemCount: events.length,
      itemBuilder: (BuildContext context, int index) {
        final AgentEvent event = events[index];
        return Padding(
          padding: _spacingFor(event.kind),
          child: _EventView(
            event: event,
            onApprovePlan: onApprovePlan,
          ),
        );
      },
    );
  }

  /// Activity rows sit close together; prose gets room to breathe. This is what
  /// makes a long run readable instead of one flat list.
  static EdgeInsets _spacingFor(AgentEventKind kind) {
    switch (kind) {
      case AgentEventKind.user:
        return const EdgeInsets.only(bottom: AppSpacing.lg);
      case AgentEventKind.assistant:
        return const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.lg);
      case AgentEventKind.reasoning:
        return const EdgeInsets.only(bottom: AppSpacing.md);
      case AgentEventKind.tool:
        return const EdgeInsets.only(bottom: AppSpacing.sm);
      case AgentEventKind.plan:
        return const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.md);
      case AgentEventKind.completed:
        return const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.sm);
      case AgentEventKind.error:
        return const EdgeInsets.only(bottom: AppSpacing.lg);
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

/// The prompt the user typed, visually set apart from the agent's activity.
class _UserPrompt extends StatelessWidget {
  const _UserPrompt({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Text(text, style: AppText.body),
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
class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.event});

  final AgentEvent event;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: AppColors.danger.withAlpha(60)),
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            size: 18,
            color: AppColors.danger,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  event.text,
                  style: AppText.body.copyWith(color: AppColors.danger),
                ),
                if (event.detail != null && event.detail!.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      event.detail!,
                      style: AppText.caption,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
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
