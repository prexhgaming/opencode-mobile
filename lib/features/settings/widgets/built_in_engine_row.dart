import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/engine/local_engine.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/shared/widgets/app_pill.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:provider/provider.dart';

/// Status card for the engine that runs inside the app.
///
/// It is a card rather than a settings row on purpose: the engine is not a
/// preference the user tunes, it is infrastructure the app owns. The actions here
/// exist for the two things that can genuinely need a nudge — a stale model list
/// and a socket that failed to bind.
class BuiltInEngineRow extends StatelessWidget {
  const BuiltInEngineRow({super.key});

  @override
  Widget build(BuildContext context) {
    final LocalEngine engine = context.watch<LocalEngine>();
    final bool running = engine.isRunning;
    final bool starting = engine.isStarting;
    final String? error = engine.error;

    final (String label, Color background, Color foreground) = error != null
        ? ('Error', AppColors.dangerSoft, AppColors.danger)
        : running
            ? ('Running', AppColors.successSoft, AppColors.success)
            : starting
                ? ('Starting', AppColors.accentSoft, AppColors.accentDark)
                : ('Stopped', AppColors.surfaceMuted, AppColors.textSecondary);

    final String subtitle = error ??
        (running
            ? 'Loopback port ${engine.port} · ${engine.modelCount} models'
            : starting
                ? 'Binding the loopback socket…'
                : 'Not running');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const SoftIconTile(
                  icon: Icons.bolt_rounded,
                  size: 40,
                  radius: 12,
                  background: AppColors.accentSoft,
                  foreground: AppColors.accent,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Built-in engine',
                        style: AppText.cardTitle.copyWith(fontSize: 15),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: AppText.caption),
                    ],
                  ),
                ),
                AppPill(
                  label: label,
                  background: background,
                  foreground: foreground,
                  dense: true,
                ),
              ],
            ),
            if (running) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                engine.hasCatalog
                    ? '${engine.baseUrl} · catalog ${engine.catalogFetchedAt?.toIso8601String().split('T').first ?? 'cached'}'
                    : '${engine.baseUrl} · no catalog yet, “auto” still resolves',
                style: AppText.caption,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: <Widget>[
                AppButton(
                  label: 'Refresh models',
                  icon: Icons.refresh_rounded,
                  size: AppButtonSize.small,
                  variant: AppButtonVariant.ghost,
                  onPressed: running ? engine.refreshCatalog : null,
                ),
                const SizedBox(width: AppSpacing.sm),
                AppButton(
                  label: 'Restart',
                  icon: Icons.restart_alt_rounded,
                  size: AppButtonSize.small,
                  variant: AppButtonVariant.ghost,
                  onPressed: starting ? null : engine.restart,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
