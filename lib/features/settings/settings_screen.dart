import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/settings/ai_model_picker.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/shared/widgets/app_pill.dart';
import 'package:opencode/shared/widgets/screen_header.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:opencode/state/settings_provider.dart';
import 'package:provider/provider.dart';

/// App settings: default AI model, workspace root, accessibility, about.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final SettingsProvider settings = context.watch<SettingsProvider>();
    final ProjectProvider projects = context.watch<ProjectProvider>();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            ScreenHeader(
              title: 'Settings',
              subtitle: 'App preferences and workspace layout',
              onBack: () => Navigator.of(context).maybePop(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: <Widget>[
                  const _SectionLabel('DEFAULT AI MODEL'),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: _Row(
                      icon: Icons.auto_awesome_rounded,
                      iconBackground: AppColors.accentSoft,
                      iconColor: AppColors.accent,
                      title: 'Model for new projects',
                      subtitle: settings.defaultModel.description,
                      trailing: AppPill(
                        label: settings.defaultModel.shortLabel,
                        dense: true,
                        background: AppColors.accentSoft,
                        foreground: AppColors.accentDark,
                      ),
                      onTap: () async {
                        final String? picked = await AiModelPicker.show(
                          context,
                          title: 'Default AI model',
                          caption:
                              'Used when a new project workspace is created.',
                          selectedId: settings.defaultModelId,
                        );
                        if (picked != null) {
                          await settings.setDefaultModel(picked);
                        }
                      },
                    ),
                  ),
                  const _SectionLabel('WORKSPACES'),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: <Widget>[
                        _Row(
                          icon: Icons.folder_special_rounded,
                          iconBackground: AppColors.beige,
                          iconColor: AppColors.textSecondary,
                          title: 'Sandbox root',
                          subtitleWidget: SelectableText(
                            projects.workspacesRootPath,
                            style: AppText.caption.copyWith(
                              fontFamily: 'monospace',
                              height: 1.4,
                            ),
                          ),
                        ),
                        const _RowDivider(),
                        _Row(
                          icon: Icons.grid_view_rounded,
                          iconBackground: AppColors.accentAltSoft,
                          iconColor: AppColors.accentAlt,
                          title: 'Projects',
                          subtitle:
                              '${projects.totalCount} total · ${projects.emptyCount} empty · ${projects.populatedCount} with files',
                        ),
                        const _RowDivider(),
                        const _Row(
                          icon: Icons.lock_outline_rounded,
                          iconBackground: AppColors.successSoft,
                          iconColor: AppColors.success,
                          title: 'Isolation',
                          subtitle:
                              'One folder per project: files, chat history and settings never overlap.',
                        ),
                      ],
                    ),
                  ),
                  const _SectionLabel('ACCESSIBILITY'),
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
                          title: 'App',
                          subtitle:
                              '${SettingsProvider.appName} · ${SettingsProvider.appVersion}',
                        ),
                        const _RowDivider(),
                        const _Row(
                          icon: Icons.android_rounded,
                          iconBackground: AppColors.successSoft,
                          iconColor: AppColors.success,
                          title: 'Package',
                          subtitle: SettingsProvider.packageId,
                        ),
                        const _RowDivider(),
                        const _Row(
                          icon: Icons.cloud_upload_outlined,
                          iconBackground: AppColors.accentAltSoft,
                          iconColor: AppColors.accentAlt,
                          title: 'Build pipeline',
                          subtitle:
                              'Compiled and released by GitHub Actions (flutter build apk --release).',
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
          top: AppSpacing.xl,
          bottom: AppSpacing.sm,
        ),
        child: Text(label, style: AppText.sectionLabel),
      );
}

/// Divider aligned with the row text column (12 gutter + 40 icon + 12 gap).
class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(left: _Row.gutter + _Row.iconSize + AppSpacing.md),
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
    this.subtitleWidget,
    this.trailing,
    this.onTap,
  });

  /// Row metrics shared with the divider so everything lines up.
  static const double gutter = AppSpacing.md;
  static const double iconSize = 40;

  final IconData icon;
  final Color iconBackground;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: gutter,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: <Widget>[
          SoftIconTile(
            size: iconSize,
            radius: 12,
            icon: icon,
            background: iconBackground,
            foreground: iconColor,
          ),
          const SizedBox(width: AppSpacing.md),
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
                const SizedBox(height: AppSpacing.xxs),
                if (subtitleWidget != null)
                  subtitleWidget!
                else
                  Text(
                    subtitle ?? '',
                    style: AppText.caption.copyWith(height: 1.4),
                  ),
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
