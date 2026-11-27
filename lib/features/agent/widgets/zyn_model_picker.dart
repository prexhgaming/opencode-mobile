import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/data/api/zyn_api_exception.dart';
import 'package:opencode/data/api/zyn_client.dart';
import 'package:opencode/data/api/zyn_models.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';

/// Picks one of the models the engine actually serves.
///
/// The list is read live from zyn-api, so it can never drift from what the
/// engine offers; `auto` stays first because it survives a single free model
/// running out of quota.
Future<ZynModel?> showZynModelPicker(
  BuildContext context, {
  required String baseUrl,
  required String apiKey,
  required String selectedId,
  ZynHttpClientFactory? clientFactory,
}) {
  return showModalBottomSheet<ZynModel>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.xl)),
    ),
    builder: (BuildContext sheetContext) => FractionallySizedBox(
      heightFactor: 0.75,
      child: _ZynModelSheet(
        baseUrl: baseUrl,
        apiKey: apiKey,
        selectedId: selectedId,
        clientFactory: clientFactory,
      ),
    ),
  );
}

class _ZynModelSheet extends StatefulWidget {
  const _ZynModelSheet({
    required this.baseUrl,
    required this.apiKey,
    required this.selectedId,
    this.clientFactory,
  });

  final String baseUrl;
  final String apiKey;
  final String selectedId;
  final ZynHttpClientFactory? clientFactory;

  @override
  State<_ZynModelSheet> createState() => _ZynModelSheetState();
}

class _ZynModelSheetState extends State<_ZynModelSheet> {
  late Future<List<ZynModel>> _models = _load();

  Future<List<ZynModel>> _load() => ZynClient(
        baseUrl: widget.baseUrl,
        apiKey: widget.apiKey,
        clientFactory: widget.clientFactory,
      ).listModels();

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
              Text('Engine model', style: AppText.cardTitle),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                widget.baseUrl,
                style: AppText.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Expanded(
          child: FutureBuilder<List<ZynModel>>(
            future: _models,
            builder: _buildBody,
          ),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    AsyncSnapshot<List<ZynModel>> snapshot,
  ) {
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

    if (snapshot.hasError) {
      final Object error = snapshot.error!;
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              error is ZynApiException ? error.friendlyMessage : '$error',
              textAlign: TextAlign.center,
              style: AppText.bodySecondary,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton(
              label: 'Retry',
              onPressed: () => setState(() => _models = _load()),
            ),
          ],
        ),
      );
    }

    final List<ZynModel> models = snapshot.data ?? const <ZynModel>[];
    if (models.isEmpty) {
      return Center(
        child: Text('The engine lists no models.', style: AppText.bodySecondary),
      );
    }

    final List<ZynModel> ordered = <ZynModel>[
      ...models.where((ZynModel model) => model.isAuto),
      ...models.where((ZynModel model) => !model.isAuto),
    ];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      itemCount: ordered.length,
      itemBuilder: (BuildContext context, int index) {
        final ZynModel model = ordered[index];
        return _ModelTile(
          model: model,
          selected: model.id == widget.selectedId,
          onTap: () => Navigator.of(context).pop(model),
        );
      },
    );
  }
}

/// One model row: avatar, id, and what the engine reports about it.
class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.model,
    required this.selected,
    required this.onTap,
  });

  final ZynModel model;
  final bool selected;
  final VoidCallback onTap;

  static const List<IconData> _icons = <IconData>[
    Icons.bolt_rounded,
    Icons.auto_awesome_rounded,
    Icons.psychology_rounded,
    Icons.speed_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final IconData icon = model.isAuto
        ? Icons.auto_awesome_rounded
        : _icons[model.id.hashCode.abs() % _icons.length];
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm,
          horizontal: AppSpacing.xs,
        ),
        child: Row(
          children: <Widget>[
            SoftIconTile(
              icon: icon,
              size: 36,
              radius: AppRadii.sm,
              background: AppColors.surfaceMuted,
              foreground: model.isAuto
                  ? AppColors.accent
                  : AppColors.textSecondary,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    model.id,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    model.detailLabel,
                    style: AppText.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle_rounded,
                size: 20,
                color: AppColors.success,
              ),
          ],
        ),
      ),
    );
  }
}
