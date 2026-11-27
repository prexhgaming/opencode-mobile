import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/features/agent/main_chat_screen.dart';
import 'package:opencode/features/dashboard/dashboard_screen.dart';

/// Top-level shell: the project dashboard and the agent chat, side by side.
///
/// Both tabs are kept alive by an [IndexedStack] so switching tabs does not
/// throw away a running agent turn or the dashboard's scroll position.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: IndexedStack(
        index: _index,
        children: const <Widget>[
          DashboardScreen(),
          MainChatScreen(),
        ],
      ),
      bottomNavigationBar: _BottomNav(
        index: _index,
        onSelect: (int index) => setState(() => _index = index),
      ),
    );
  }
}

/// Two destinations only, drawn with the app's own tokens instead of
/// Material's default bar so it matches the rest of the UI.
class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _NavItem(
                  icon: Icons.folder_copy_outlined,
                  activeIcon: Icons.folder_copy_rounded,
                  label: 'Projects',
                  selected: index == 0,
                  onTap: () => onSelect(0),
                ),
              ),
              Expanded(
                child: _NavItem(
                  icon: Icons.forum_outlined,
                  activeIcon: Icons.forum_rounded,
                  label: 'Chat',
                  selected: index == 1,
                  onTap: () => onSelect(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Color color = selected ? AppColors.accent : AppColors.textMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(selected ? activeIcon : icon, size: 21, color: color),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              label,
              style: AppText.pill.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
