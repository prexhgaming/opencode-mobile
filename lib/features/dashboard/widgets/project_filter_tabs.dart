import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/app_pill.dart';

/// Segmented `All` / `Empty` filter with a live count on each tab.
class ProjectFilterTabs extends StatelessWidget {
  const ProjectFilterTabs({
    super.key,
    required this.selected,
    required this.allCount,
    required this.emptyCount,
    this.onChanged,
  });

  /// Index 0 = all projects, index 1 = projects without files. Kept as plain
  /// ints so this widget stays reusable outside the dashboard.
  final int selected;
  final int allCount;
  final int emptyCount;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: AppRadii.pillAll,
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
    this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        height: 40,
        decoration: BoxDecoration(
          color: selected ? AppColors.surface : Colors.transparent,
          borderRadius: AppRadii.pillAll,
          boxShadow: selected ? AppShadows.subtle : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadii.pillAll,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.button.copyWith(
                      color: selected
                          ? AppColors.accentDark
                          : AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AppPill(
                    label: '$count',
                    dense: true,
                    background:
                        selected ? AppColors.accentSoft : AppColors.surface,
                    foreground:
                        selected ? AppColors.accentDark : AppColors.textMuted,
                    borderColor: selected ? null : AppColors.border,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
