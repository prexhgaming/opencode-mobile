import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/models/ai_model.dart';
import 'package:opencode/shared/widgets/app_pill.dart';

/// Bottom sheet listing [AiModel.catalog].
///
/// Shared by the dashboard card action ("Change AI model") and by the settings
/// screen ("Default model"), so the picker behaves identically everywhere.
abstract final class AiModelPicker {
  /// Convenience label lookup used by snackbars.
  static String labelFor(String modelId) => AiModel.resolve(modelId).label;

  /// Returns the chosen model id, or `null` when dismissed.
  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String selectedId,
    String? caption,
  }) =>
      showModalBottomSheet<String>(
        context: context,
        backgroundColor: AppColors.background,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.xl)),
        ),
        builder: (BuildContext sheetContext) => _AiModelSheet(
          title: title,
          caption: caption,
          selectedId: selectedId,
        ),
      );
}

class _AiModelSheet extends StatelessWidget {
  const _AiModelSheet({
    required this.title,
    required this.selectedId,
    this.caption,
  });

  final String title;
  final String selectedId;
  final String? caption;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.md,
              AppSpacing.xl,
              AppSpacing.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: AppRadii.pillAll,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text(
                  title,
                  style: AppText.cardTitle.copyWith(fontSize: 17),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (caption != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.xs),
                  Text(caption!, style: AppText.caption),
                ],
                const SizedBox(height: AppSpacing.lg),
                for (final AiModel model in AiModel.catalog)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: _ModelTile(
                      model: model,
                      selected: model.id == AiModel.resolve(selectedId).id,
                      onTap: () => Navigator.of(context).pop(model.id),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.model,
    required this.selected,
    this.onTap,
  });

  final AiModel model;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected ? AppColors.accentSoft : AppColors.surface,
        borderRadius: AppRadii.mdAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              borderRadius: AppRadii.mdAll,
              border: Border.all(
                color: selected ? AppColors.accent : AppColors.border,
              ),
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 20,
                  color: selected ? AppColors.accent : AppColors.textMuted,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        model.label,
                        style: AppText.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        model.description,
                        style: AppText.caption.copyWith(height: 1.35),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppPill(
                  label: model.contextLabel,
                  dense: true,
                  background: AppColors.surfaceMuted,
                  foreground: AppColors.textSecondary,
                  borderColor: AppColors.border,
                ),
              ],
            ),
          ),
        ),
      );
}
