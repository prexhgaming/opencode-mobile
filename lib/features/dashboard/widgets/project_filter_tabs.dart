import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';

/// Segmented "All / Empty" filter with a live project count on each tab.
///
/// Both tabs share one rounded track so the control reads as a single,
/// aligned element instead of two floating chips.
class ProjectFilterTabs extends StatelessWidget {
  const ProjectFilterTabs({
    super.key,
    required this.selected,
    required this.allCount,
    required this.emptyCount,
    this.onChanged,
  });

  /// `0` = All, `1` = Empty.
  final int selected;

  final int allCount;
  final int emptyCount;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(AppSpacing.xs),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: AppRadii.mdAll,
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: _FilterTab(
                label: 'All',
                count: allCount,
                selected: selected == 0,
                onTap: () => onChanged?.call(0),
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _FilterTab(
                label: 'Empty',
                count: emptyCount,
                selected: selected == 1,
                onTap: () => onChanged?.call(1),
              ),
            ),
          ],
        ),
      );
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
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
        borderRadius: AppRadii.smAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: AppRadii.smAll,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            decoration: BoxDecoration(
              color: selected ? AppColors.surface : Colors.transparent,
              borderRadius: AppRadii.smAll,
              border: Border.all(
                color: selected ? AppColors.border : Colors.transparent,
              ),
              boxShadow: selected ? AppShadows.subtle : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.button.copyWith(
                      fontSize: 13,
                      color: selected
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                _CountBadge(count: count, selected: selected),
              ],
            ),
          ),
        ),
      );
}

class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, required this.selected});

  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 22),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xs + 1,
          vertical: 1,
        ),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.beige,
          borderRadius: AppRadii.pillAll,
        ),
        child: Text(
          '$count',
          style: AppText.pill.copyWith(
            fontSize: 11,
            color: selected ? AppColors.accentDark : AppColors.textSecondary,
          ),
        ),
      );
}
