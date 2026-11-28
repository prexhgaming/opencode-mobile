import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/data/api/zyn_api_exception.dart';
import 'package:opencode/data/api/zyn_client.dart';
import 'package:opencode/data/api/zyn_models.dart';
import 'package:opencode/features/agent/widgets/zyn_model_picker.dart';
import 'package:opencode/features/settings/ai_model_picker.dart';
import 'package:opencode/features/settings/widgets/built_in_engine_row.dart';
import 'package:opencode/shared/widgets/app_button.dart';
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
                  const _SectionLabel('BUILT-IN ENGINE'),
                  const BuiltInEngineRow(),
                  const SizedBox(height: AppSpacing.sm),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: <Widget>[
                        _Row(
                          icon: Icons.link_rounded,
                          iconBackground: AppColors.accentAltSoft,
                          iconColor: AppColors.accentAlt,
                          title: 'Endpoint',
                          subtitleWidget: Text(
                            settings.apiBaseUrl,
                            style: AppText.caption.copyWith(
                              fontFamily: 'monospace',
                              height: 1.4,
                            ),
                          ),
                          onTap: () => _editEndpoint(context, settings),
                        ),
                        const _RowDivider(),
                        _Row(
                          icon: Icons.key_rounded,
                          iconBackground: AppColors.beige,
                          iconColor: AppColors.textSecondary,
                          title: 'Local API key',
                          subtitle: settings.hasApiKey
                              ? '${_maskedKey(settings.apiKey)} · printed by zyn-api at startup'
                              : 'Not set — copy the key zyn-api prints at startup',
                          onTap: () => _editApiKey(context, settings),
                        ),
                        const _RowDivider(),
                        _EngineTestRow(settings: settings),
                        const _RowDivider(),
                        _Row(
                          icon: Icons.memory_rounded,
                          iconBackground: AppColors.accentSoft,
                          iconColor: AppColors.accent,
                          title: 'Engine model',
                          subtitle: 'Used by the main agent chat',
                          trailing: AppPill(
                            label: settings.engineModelId,
                            dense: true,
                            maxLabelWidth: 104,
                            background: AppColors.accentSoft,
                            foreground: AppColors.accentDark,
                          ),
                          onTap: () async {
                            final ZynModel? picked = await showZynModelPicker(
                              context,
                              baseUrl: settings.apiBaseUrl,
                              apiKey: settings.apiKey,
                              selectedId: settings.engineModelId,
                            );
                            if (picked != null) {
                              await settings.setEngineModel(picked.id);
                            }
                          },
                        ),
                      ],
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

/// `sk-local-1a2b3c4d••••` — enough to recognise a key, never enough to leak it.
String _maskedKey(String key) {
  final String trimmed = key.trim();
  if (trimmed.length <= 10) {
    return '••••';
  }
  return '${trimmed.substring(0, 10)}••••';
}

/// Edits the engine endpoint. The value is normalised on save, so a bare host
/// or the dashboard URL both end up as a usable `/v1` base.
Future<void> _editEndpoint(
  BuildContext context,
  SettingsProvider settings,
) async {
  final TextEditingController controller =
      TextEditingController(text: settings.apiBaseUrl);
  final String? value = await showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text('Engine endpoint', style: AppText.cardTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Base URL of your zyn-api server. Loopback works when it runs on '
            'this device (Termux).',
            style: AppText.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            style: AppText.mono.copyWith(color: AppColors.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: SettingsProvider.defaultApiBaseUrl,
              hintStyle: AppText.caption,
              border: OutlineInputBorder(borderRadius: AppRadii.smAll),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        AppButton(
          label: 'Cancel',
          variant: AppButtonVariant.ghost,
          size: AppButtonSize.small,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        AppButton(
          label: 'Save',
          size: AppButtonSize.small,
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
        ),
      ],
    ),
  );
  controller.dispose();
  if (value != null && value.trim().isNotEmpty) {
    await settings.setApiBaseUrl(value);
  }
}

/// Edits the local API key zyn-api prints at startup.
Future<void> _editApiKey(
  BuildContext context,
  SettingsProvider settings,
) async {
  final TextEditingController controller =
      TextEditingController(text: settings.apiKey);
  final String? value = await showDialog<String>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text('Local API key', style: AppText.cardTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'The key zyn-api prints at startup (sk-local-…), or one created in '
            'its admin dashboard.',
            style: AppText.caption,
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: controller,
            autofocus: true,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            style: AppText.mono.copyWith(color: AppColors.textPrimary),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'sk-local-…',
              hintStyle: AppText.caption,
              border: OutlineInputBorder(borderRadius: AppRadii.smAll),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        AppButton(
          label: 'Cancel',
          variant: AppButtonVariant.ghost,
          size: AppButtonSize.small,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        AppButton(
          label: 'Save',
          size: AppButtonSize.small,
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
        ),
      ],
    ),
  );
  controller.dispose();
  await settings.setApiKey(value ?? settings.apiKey);
}

/// Probes `GET /health` and reports the result in place.
class _EngineTestRow extends StatefulWidget {
  const _EngineTestRow({required this.settings});

  final SettingsProvider settings;

  @override
  State<_EngineTestRow> createState() => _EngineTestRowState();
}

class _EngineTestRowState extends State<_EngineTestRow> {
  bool _testing = false;
  bool _ok = false;
  String? _result;

  Future<void> _test() async {
    setState(() {
      _testing = true;
      _result = null;
    });
    final SettingsProvider settings = widget.settings;
    if (!settings.hasApiKey) {
      setState(() {
        _testing = false;
        _ok = false;
        _result = 'Add the local API key first.';
      });
      return;
    }
    try {
      final ZynHealth health = await ZynClient(
        baseUrl: settings.apiBaseUrl,
        apiKey: settings.apiKey,
      ).health();
      if (!mounted) {
        return;
      }
      setState(() {
        _testing = false;
        _ok = health.isOk;
        _result = health.isOk
            ? 'Connected · ${health.summary}'
            : 'Reached the server, but it reports "${health.status}".';
      });
    } on ZynApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _testing = false;
        _ok = false;
        _result = error.friendlyMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Row(
      icon: Icons.wifi_tethering_rounded,
      iconBackground: AppColors.successSoft,
      iconColor: AppColors.success,
      title: 'Test connection',
      subtitle: _result ?? 'Calls GET /health on the engine',
      trailing: _testing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accent,
              ),
            )
          : Icon(
              _ok ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
              size: 20,
              color: _ok ? AppColors.success : AppColors.textMuted,
            ),
      onTap: _testing ? null : _test,
    );
  }
}
