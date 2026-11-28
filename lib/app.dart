import 'dart:io';

import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/core/theme/app_theme.dart';
import 'package:opencode/data/repositories/project_repository.dart';
import 'package:opencode/engine/local_engine.dart';
import 'package:opencode/features/dashboard/dashboard_screen.dart';
import 'package:opencode/features/splash/splash_screen.dart';
import 'package:opencode/shared/widgets/app_button.dart';
import 'package:opencode/shared/widgets/soft_icon_tile.dart';
import 'package:opencode/state/project_provider.dart';
import 'package:opencode/state/settings_provider.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

/// Everything the UI needs that has to be read from disk at startup.
class _Bootstrap {
  const _Bootstrap({
    required this.settings,
    required this.projects,
    required this.localEngine,
  });

  final SettingsProvider settings;
  final ProjectProvider projects;

  /// The in-app engine. Started before the first frame so the first chat turn
  /// does not race the socket.
  final LocalEngine localEngine;
}

/// Root widget: boots the storage layer and the built-in engine, exposes the
/// providers and shows the animated splash while that happens.
class OpencodeApp extends StatefulWidget {
  const OpencodeApp({super.key});

  @override
  State<OpencodeApp> createState() => _OpencodeAppState();
}

class _OpencodeAppState extends State<OpencodeApp> {
  late Future<_Bootstrap> _bootstrap = _boot();
  int _attempt = 0;

  /// Kept outside [_Bootstrap] so it can be shut down even if booting failed
  /// half-way through.
  LocalEngine? _engine;

  /// Never throws for the caller: problems surface through [AsyncSnapshot.error]
  /// and are shown by the startup error screen.
  Future<_Bootstrap> _boot() async {
    final Directory documents = await getApplicationDocumentsDirectory();
    final ProjectRepository repository =
        ProjectRepository.forDocumentsDirectory(documents);
    final SettingsProvider settings = SettingsProvider(
      settingsFile: File(p.join(documents.path, 'settings.json')),
      workspacesRootPath: repository.workspacesRootPath,
    );
    final ProjectProvider projects = ProjectProvider(repository);
    await settings.load();
    await projects.load();

    // The engine runs inside the app, so its endpoint and key are never typed by
    // hand: each launch writes this instance's real values into the settings the
    // chat reads. A failure here is not fatal — the chat then reports Offline and
    // the settings screen shows why.
    final LocalEngine localEngine = LocalEngine(
      stateDirectory: Directory(p.join(documents.path, 'engine')),
    );
    _engine = localEngine;
    await localEngine.start();
    if (localEngine.isRunning) {
      await settings.setApiBaseUrl(localEngine.baseUrl);
      await settings.setApiKey(localEngine.apiKey);
    }

    return _Bootstrap(
      settings: settings,
      projects: projects,
      localEngine: localEngine,
    );
  }

  void _retry() {
    setState(() {
      _attempt += 1;
      _bootstrap = _boot();
    });
  }

  @override
  void dispose() {
    _engine?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Bootstrap>(
      future: _bootstrap,
      builder: (BuildContext context, AsyncSnapshot<_Bootstrap> snapshot) {
        final _Bootstrap? boot = snapshot.data;
        return MultiProvider(
          providers: [
            if (boot != null) ...[
              ChangeNotifierProvider<SettingsProvider>.value(
                value: boot.settings,
              ),
              ChangeNotifierProvider<ProjectProvider>.value(
                value: boot.projects,
              ),
              ChangeNotifierProvider<LocalEngine>.value(
                value: boot.localEngine,
              ),
            ],
          ],
          child: MaterialApp(
            key: ValueKey<int>(_attempt),
            title: 'Opencode',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: SplashScreen(
              bootstrap: _bootstrap.then((_) {}),
              reducedMotion: boot?.settings.reducedMotion ?? false,
              nextBuilder: (BuildContext context) => boot == null
                  ? _StartupErrorScreen(error: snapshot.error, onRetry: _retry)
                  : const DashboardScreen(),
            ),
          ),
        );
      },
    );
  }
}

/// Shown when the app documents directory (and therefore the project
/// workspaces) could not be opened.
class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SoftIconTile(
                  icon: Icons.warning_amber_rounded,
                  size: 64,
                  radius: 20,
                  background: AppColors.dangerSoft,
                  foreground: AppColors.danger,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Opencode could not start',
                  style: AppText.cardTitle.copyWith(fontSize: 17),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${error ?? "The app storage directory is unavailable."}',
                  style: AppText.bodySecondary,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xl),
                AppButton(
                  label: 'Try again',
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
