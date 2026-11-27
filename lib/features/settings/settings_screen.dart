import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/settings/ai_model_picker.dart';
import 'package:opencode/shared/widgets/app_card.dart';
import 'package:opencode/shared/widgets/app_pill.dart';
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
            _SettingsHeader(title: 'Settings'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.xs,
                  AppSpacing.lg,
                  AppSpacing.xxxl,
                ),
                children: <Widget>[
                  const _SectionLabel('DEFAULT AI MODEL'),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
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
                  const SizedBox(height: AppSpacing.xl),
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
                  const SizedBox(height: AppSpacing.xl),
                  const _SectionLabel('ACCESSIBILITY'),
                  AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.xs,
                    ),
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
                  const SizedBox(height: AppSpacing.xl),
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

class _SettingsHeader extends StatelessWidget {
  const _SettingsHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Row(
          children: <Widget>[
            Material(
              color: Colors.transparent,
              borderRadius: AppRadii.mdAll,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                child: const SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                title,
                style: AppText.appTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(
          left: AppSpacing.xs,
          bottom: AppSpacing.sm,
          top: AppSpacing.xs,
        ),
        child: Text(label, style: AppText.sectionLabel),
      );
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(left: 68),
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
        horizontal: AppSpacing.md,
        vertical: AppSpacing.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SoftIconTile(
            size: 40,
            radius: 12,
            icon: icon,
            background: iconBackground,
            foreground: iconColor,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: AppText.body.copyWith(fontWeight: FontWeight.w600),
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
