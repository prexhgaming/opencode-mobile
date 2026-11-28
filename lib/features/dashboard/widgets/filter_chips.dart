import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/state/project_provider.dart';

/// Compact segmented chips replacing the tall filter tabs.
///
/// Only two filters exist because only two are meaningful: every project, or the
/// ones with no files yet. The old third "Empty" state (an empty *list*) was a
/// tab that could never show anything a user wanted.
class FilterChips extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.selected,
    required this.allCount,
    required this.emptyCount,
    required this.onChanged,
  });

  final ProjectFilter selected;
  final int allCount;
  final int emptyCount;
  final ValueChanged<ProjectFilter> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xs,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            _FilterChip(
              label: 'All',
              count: allCount,
              selected: selected == ProjectFilter.all,
              onTap: () => onChanged(ProjectFilter.all),
            ),
            const SizedBox(width: AppSpacing.xs),
            _FilterChip(
              label: 'Empty',
              count: emptyCount,
              selected: selected == ProjectFilter.empty,
              onTap: () => onChanged(ProjectFilter.empty),
            ),
          ],
        ),
      );
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.pillAll,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 5,
            ),
            decoration: BoxDecoration(
              color: selected ? AppColors.accentSoft : AppColors.surface,
              borderRadius: AppRadii.pillAll,
              border: Border.all(
                color: selected ? AppColors.accent : AppColors.border,
                width: selected ? 1 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  label,
                  style: AppText.pill.copyWith(
                    fontSize: 12,
                    color: selected
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: AppText.pill.copyWith(
                    fontSize: 11,
                    color: selected
                        ? AppColors.accent.withAlpha(0xCC)
                        : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
