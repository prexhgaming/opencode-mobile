import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/pulsing_dots.dart';

/// The thin status strip between the transcript and the composer: what the agent
/// is doing right now, how many steps it has taken, and how full the context is.
class ExecutionStatusBar extends StatelessWidget {
  const ExecutionStatusBar({
    super.key,
    required this.isRunning,
    required this.currentStep,
    required this.stepCount,
    required this.totalTokens,
    required this.contextLimit,
  });

  final bool isRunning;

  /// Step being worked on right now (0 when idle).
  final int currentStep;

  /// Steps completed in the current turn.
  final int stepCount;

  final int totalTokens;
  final int contextLimit;

  @override
  Widget build(BuildContext context) {
    final double fraction = contextLimit > 0
        ? (totalTokens / contextLimit).clamp(0.0, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (isRunning)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(
                children: <Widget>[
                  const PulsingDots(),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      'Step $currentStep · Agent is responding…',
                      style: AppText.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          _ProgressTrack(fraction: fraction),
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              children: <Widget>[
                if (stepCount > 0) ...<Widget>[
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text('Steps: $stepCount', style: AppText.caption),
                ],
                const Spacer(),
                if (totalTokens > 0)
                  Text(
                    '${_compact(totalTokens)} / ${_compact(contextLimit)}',
                    style: AppText.caption,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// `76.9k` for smaller numbers, `102k` once they get long.
  static String _compact(int value) {
    if (value <= 0) {
      return '0';
    }
    if (value < 1000) {
      return '$value';
    }
    final double thousands = value / 1000;
    return thousands < 10
        ? '${thousands.toStringAsFixed(1)}k'
        : '${thousands.round()}k';
  }
}

class _ProgressTrack extends StatelessWidget {
  const _ProgressTrack({required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: Container(
        height: 3,
        color: AppColors.surfaceMuted,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: fraction,
          child: Container(color: AppColors.accent),
        ),
      ),
    );
  }
}
