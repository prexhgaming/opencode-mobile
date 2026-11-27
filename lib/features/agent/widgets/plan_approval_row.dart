import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/shared/widgets/app_button.dart';

/// A plan the agent proposed, plus its approval state.
///
/// While the plan is pending, the engine is suspended inside the `present_plan`
/// tool call, so this row owns the decision.
class PlanApprovalRow extends StatefulWidget {
  const PlanApprovalRow({super.key, required this.event, this.onDecision});

  final AgentEvent event;

  /// Called with `true` to approve and `false` to reject.
  final ValueChanged<bool>? onDecision;

  @override
  State<PlanApprovalRow> createState() => _PlanApprovalRowState();
}

class _PlanApprovalRowState extends State<PlanApprovalRow> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final AgentEvent event = widget.event;
    final bool pending = event.status == AgentEventStatus.waiting;
    final bool rejected = event.status == AgentEventStatus.failed;
    final List<String> steps = event.planSteps;
    final String body = event.detail?.trim() ?? '';
    final bool hasBody = steps.isNotEmpty || body.isNotEmpty;
    final String? title = event.toolTarget?.trim();

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(
          color: pending ? AppColors.accent.withAlpha(120) : AppColors.border,
        ),
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                pending
                    ? Icons.pending_outlined
                    : (rejected
                        ? Icons.cancel_outlined
                        : Icons.check_circle_rounded),
                size: 20,
                color: pending
                    ? AppColors.accent
                    : (rejected ? AppColors.danger : AppColors.success),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  pending
                      ? 'Plan proposed'
                      : (rejected ? 'Plan rejected' : 'Plan approved'),
                  style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              if (hasBody && !pending)
                _DetailsToggle(
                  expanded: _expanded,
                  onTap: () => setState(() => _expanded = !_expanded),
                ),
            ],
          ),
          if (title != null && title.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(title, style: AppText.bodySecondary),
          ],
          if (pending && widget.onDecision != null) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: <Widget>[
                const Spacer(),
                AppButton(
                  label: 'Reject',
                  variant: AppButtonVariant.ghost,
                  size: AppButtonSize.small,
                  onPressed: () => widget.onDecision!(false),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppButton(
                  label: 'Approve',
                  size: AppButtonSize.small,
                  onPressed: () => widget.onDecision!(true),
                ),
              ],
            ),
          ],
          if (_expanded && hasBody) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            if (steps.isNotEmpty)
              for (int index = 0; index < steps.length; index++)
                _PlanStep(index: index + 1, text: steps[index])
            else
              Text(body, style: AppText.bodySecondary),
          ],
        ],
      ),
    );
  }
}

class _DetailsToggle extends StatelessWidget {
  const _DetailsToggle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs,
          vertical: AppSpacing.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Details',
              style: AppText.caption.copyWith(
                color: AppColors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: AppSpacing.xxs),
            Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.open_in_full_rounded,
              size: 14,
              color: AppColors.accent,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanStep extends StatelessWidget {
  const _PlanStep({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.surfaceMuted,
              shape: BoxShape.circle,
            ),
            child: Text('$index', style: AppText.caption),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: Text(text, style: AppText.bodySecondary)),
        ],
      ),
    );
  }
}
