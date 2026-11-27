import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';

/// How the session currently stands, as shown next to the project name.
enum EngineStatus { ready, noKey, offline, working, idle }

/// Header of the main chat screen.
///
/// The chip is the isolation contract made visible: the agent can only ever
/// touch the project named here.
class AgentHeader extends StatelessWidget {
  const AgentHeader({
    super.key,
    required this.projectName,
    required this.workspacePath,
    required this.status,
    required this.onPickProject,
    required this.onTestConnection,
    required this.onClear,
  });

  final String projectName;
  final String workspacePath;
  final EngineStatus status;
  final VoidCallback onPickProject;
  final VoidCallback onTestConnection;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          const SoftIconTile(
            icon: Icons.folder_open_rounded,
            size: 38,
            radius: AppRadii.sm,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: InkWell(
              onTap: onPickProject,
              borderRadius: BorderRadius.circular(AppRadii.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          projectName,
                          style: AppText.cardTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      const Icon(
                        Icons.expand_more_rounded,
                        size: 18,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    workspacePath,
                    style: AppText.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          _StatusPill(status: status, onTap: onTestConnection),
          IconButton(
            onPressed: onClear,
            icon: const Icon(Icons.delete_sweep_outlined, size: 20),
            color: AppColors.textMuted,
            tooltip: 'Clear this conversation',
          ),
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.onTap});

  final EngineStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (String label, Color color) = switch (status) {
      EngineStatus.ready => ('Ready', AppColors.success),
      EngineStatus.working => ('Working', AppColors.accent),
      EngineStatus.idle => ('Idle', AppColors.textMuted),
      EngineStatus.noKey => ('No API key', AppColors.danger),
      EngineStatus.offline => ('Offline', AppColors.danger),
    };

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.pill),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(label, style: AppText.pill),
          ],
        ),
      ),
    );
  }
}
