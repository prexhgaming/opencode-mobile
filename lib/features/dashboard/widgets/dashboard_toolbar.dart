import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/opencode_logo.dart';

/// Top bar of the dashboard: Opencode mark, app name and the settings gear.
///
/// Intentionally minimal — no profile, notification or announcement controls.
class DashboardToolbar extends StatelessWidget {
  const DashboardToolbar({super.key, this.onSettingsTap});

  final VoidCallback? onSettingsTap;

  /// Shared control height so the logo tile and the gear button line up.
  static const double _controlSize = 36;

  @override
  Widget build(BuildContext context) => Container(
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        decoration: const BoxDecoration(
          color: AppColors.background,
          border: Border(bottom: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          children: <Widget>[
            const OpencodeLogo(
              size: _controlSize,
              cornerRadius: AppRadii.sm,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                'Opencode',
                style: AppText.appTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            _ToolbarIconButton(
              icon: Icons.settings_outlined,
              tooltip: 'Settings',
              onTap: onSettingsTap,
            ),
          ],
        ),
      );
}

class _ToolbarIconButton extends StatelessWidget {
  const _ToolbarIconButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.surface,
          borderRadius: AppRadii.smAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadii.smAll,
            child: Container(
              width: DashboardToolbar._controlSize,
              height: DashboardToolbar._controlSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: AppRadii.smAll,
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(icon, size: 19, color: AppColors.textSecondary),
            ),
          ),
        ),
      );
}
