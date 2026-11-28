import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/settings/widgets/built_in_engine_row.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/shared/widgets/screen_header.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/settings_provider.dart';
import 'package:provider/provider.dart';

/// App settings.
///
/// Deliberately short. Endpoint, API key, engine model and the old local model
/// catalogue were all private implementation detail — the built-in engine owns
/// them now — so what is left is the handful of things a user actually changes:
/// engine health, motion, and version information.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final SettingsProvider settings = context.watch<SettingsProvider>();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            ScreenHeader(
              title: 'Settings',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: <Widget>[
                  const _SectionLabel('ENGINE'),
                  const BuiltInEngineRow(),
                  const _SectionLabel('APPEARANCE'),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: _Row(
                      icon: Icons.animation_rounded,
                      iconBackground: AppColors.surfaceMuted,
                      iconColor: AppColors.textSecondary,
                      title: 'Reduced motion',
                      subtitle: 'Skips the animated splash entrance.',
                      trailing: Switch(
                        value: settings.reducedMotion,
                        activeColor: AppColors.accent,
                        onChanged: (bool value) =>
                            settings.setReducedMotion(value),
                      ),
                    ),
                  ),
                  const _SectionLabel('ABOUT'),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: <Widget>[
                        const _Row(
                          icon: Icons.info_outline_rounded,
                          iconBackground: AppColors.surfaceMuted,
                          iconColor: AppColors.textSecondary,
                          title: 'Version',
                          subtitle:
                              '${SettingsProvider.appName} ${SettingsProvider.appVersion}',
                        ),
                        const _RowDivider(),
                        const _Row(
                          icon: Icons.android_rounded,
                          iconBackground: AppColors.successSoft,
                          iconColor: AppColors.success,
                          title: 'Package',
                          subtitle: SettingsProvider.packageId,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Uppercase group label. Its top padding is the only spacing between groups,
/// which keeps the whole list on one predictable rhythm.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(
          left: AppSpacing.xs,
          top: AppSpacing.lg,
          bottom: AppSpacing.xs,
        ),
        child: Text(label, style: AppText.sectionLabel),
      );
}

/// Divider aligned with the row text column (gutter + icon + gap).
class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(
          left: _Row.gutter + _Row.iconSize + AppSpacing.sm,
        ),
        child: Divider(height: 1, thickness: 1, color: AppColors.border),
      );
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.iconBackground,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  /// Row metrics shared with the divider so everything lines up.
  static const double gutter = AppSpacing.md;
  static const double iconSize = 34;

  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: gutter,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          SoftIconTile(
            size: iconSize,
            radius: 11,
            icon: icon,
            background: iconBackground,
            foreground: iconColor,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: AppText.body.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    subtitle!,
                    style: AppText.caption.copyWith(height: 1.35),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: AppSpacing.sm),
            trailing!,
          ],
        ],
      ),
    );

    if (onTap == null) {
      return body;
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: body),
    );
  }
}
