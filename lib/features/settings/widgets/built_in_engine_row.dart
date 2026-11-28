import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/engine/local_engine.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:provider/provider.dart';

/// One quiet line about the engine that runs inside the app.
///
/// No port, no base URL, no key: those are private to the app and meaningless to
/// a user. What is worth showing is whether it is working and how many free
/// models it found, plus a refresh for the one case that goes stale.
class BuiltInEngineRow extends StatelessWidget {
  const BuiltInEngineRow({super.key});

  @override
  Widget build(BuildContext context) {
    final LocalEngine engine = context.watch<LocalEngine>();
    final bool running = engine.isRunning;
    final bool starting = engine.isStarting;
    final String? error = engine.error;

    final (String title, Color color) = error != null
        ? ('Engine unavailable', AppColors.danger)
        : running
            ? ('Engine ready', AppColors.success)
            : starting
                ? ('Engine starting', AppColors.accent)
                : ('Engine stopped', AppColors.textMuted);

    final String subtitle = error ??
        (running
            ? '${engine.modelCount} free ${engine.modelCount == 1 ? 'model' : 'models'} · runs on this device'
            : starting
                ? 'Preparing the local engine…'
                : 'Tap refresh to start it again');

    return AppCard(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    subtitle,
                    style: AppText.caption.copyWith(height: 1.35),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (running)
              IconButton(
                tooltip: 'Refresh free models',
                visualDensity: VisualDensity.compact,
                onPressed: engine.refreshCatalog,
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              )
            else
              IconButton(
                tooltip: 'Start the engine',
                visualDensity: VisualDensity.compact,
                onPressed: starting ? null : engine.restart,
                icon: const Icon(
                  Icons.play_arrow_rounded,
                  size: 20,
                  color: AppColors.accent,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
