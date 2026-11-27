import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/file_type_icon.dart';

/// Offers the project's files so one can be pulled into the prompt as context.
///
/// Returns the picked relative path, or null when the sheet is dismissed.
Future<String?> showComposerContextSheet(
  BuildContext context,
  Future<List<String>> Function() loadPaths,
) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.xl)),
    ),
    builder: (BuildContext sheetContext) => FractionallySizedBox(
      heightFactor: 0.7,
      child: _ContextSheet(loadPaths: loadPaths),
    ),
  );
}

class _ContextSheet extends StatefulWidget {
  const _ContextSheet({required this.loadPaths});

  final Future<List<String>> Function() loadPaths;

  @override
  State<_ContextSheet> createState() => _ContextSheetState();
}

class _ContextSheetState extends State<_ContextSheet> {
  late final Future<List<String>> _paths = widget.loadPaths();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        const SizedBox(height: AppSpacing.md),
        Container(
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: AppColors.border,
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('Add context', style: AppText.cardTitle),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Inserts the file path into your message.',
                style: AppText.caption,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: FutureBuilder<List<String>>(
            future: _paths,
            builder: (BuildContext context, AsyncSnapshot<List<String>> snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accent,
                        ),
                      ),
                    );
                  }
                  final List<String> paths = snapshot.data ?? const <String>[];
                  if (paths.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Text(
                          'This project has no files yet — the agent creates '
                          'them as it works.',
                          style: AppText.bodySecondary,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.lg,
                    ),
                    itemCount: paths.length,
                    itemBuilder: (BuildContext context, int index) {
                      final String path = paths[index];
                      return InkWell(
                        onTap: () => Navigator.of(context).pop(path),
                        borderRadius: BorderRadius.circular(AppRadii.sm),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.sm,
                            horizontal: AppSpacing.xs,
                          ),
                          child: Row(
                            children: <Widget>[
                              FileTypeIcon(path: path, size: 20),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Text(
                                  path,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.body,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
          ),
        ),
      ],
    );
  }
}
