import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/opencode_logo.dart';

/// Dashboard top toolbar.
///
/// Contains only what the product spec asks for: the logo in a small rounded
/// square, the app name, and a settings gear on the right. No profile icon, no
/// notifications, no announcement banner.
class DashboardToolbar extends StatelessWidget {
  const DashboardToolbar({super.key, this.onSettingsTap});

  final VoidCallback? onSettingsTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.md,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: AppColors.beige),
              ),
              child: const OpencodeLogo(
                size: 24,
                showBackground: false,
                foreground: AppColors.accent,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            const Expanded(
              child: Text(
                'Opencode',
                style: AppText.appTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Tooltip(
              message: 'Settings',
              child: Material(
                color: AppColors.surface,
                borderRadius: AppRadii.mdAll,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onSettingsTap,
                  child: Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: AppRadii.mdAll,
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Icon(
                      Icons.settings_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
}
