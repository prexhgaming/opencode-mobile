import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/features/agent/widgets/assistant_message.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/shared/widgets/pulsing_dots.dart';

/// The model's reasoning, as a quiet row: "Thought completed · 1 m 42 s".
///
/// Collapsed by default — reasoning is useful when something went wrong, noise
/// the rest of the time — and tappable to read the full text.
class ReasoningRow extends StatefulWidget {
  const ReasoningRow({super.key, required this.event});

  final AgentEvent event;

  @override
  State<ReasoningRow> createState() => _ReasoningRowState();
}

class _ReasoningRowState extends State<ReasoningRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final AgentEvent event = widget.event;
    final bool running = event.status == AgentEventStatus.running;
    final bool hasText = event.reasoning.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InkWell(
          onTap: hasText ? () => setState(() => _expanded = !_expanded) : null,
          borderRadius: BorderRadius.circular(AppRadii.sm),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              children: <Widget>[
                const _BrainBadge(),
                const SizedBox(width: AppSpacing.md),
                Text(
                  running ? 'Thinking' : 'Thought completed',
                  style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                if (running) ...<Widget>[
                  const SizedBox(width: AppSpacing.sm),
                  const PulsingDots(),
                ] else if (event.elapsedMs > 0) ...<Widget>[
                  const SizedBox(width: AppSpacing.sm),
                  _DurationChip(label: Formatters.duration(event.elapsedMs)),
                ],
                const Spacer(),
                if (hasText)
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (_expanded && hasText)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(left: 32, bottom: AppSpacing.md),
            padding: const EdgeInsets.only(left: AppSpacing.md),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: AppColors.border, width: 2),
              ),
            ),
            child: MessageBody(
              text: event.reasoning,
              style: AppText.bodySecondary,
            ),
          ),
      ],
    );
  }
}

class _BrainBadge extends StatelessWidget {
  const _BrainBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(AppRadii.xs),
      ),
      child: const Icon(
        Icons.psychology_rounded,
        size: 15,
        color: AppColors.accent,
      ),
    );
  }
}

/// Rounded timing label, e.g. `1 m 42 s`.
class _DurationChip extends StatelessWidget {
  const _DurationChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadii.xs),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(label, style: AppText.pill),
    );
  }
}
