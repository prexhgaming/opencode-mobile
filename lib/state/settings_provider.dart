import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:opencode/data/local/json_store.dart';
import 'package:opencode/models/ai_model.dart';

/// App-level preferences (`<appDocs>/settings.json`).
///
/// These are intentionally *global*: per-project settings live inside each
/// project's sandbox (`meta/settings.json`) so projects stay independent.
class SettingsProvider extends ChangeNotifier {
  SettingsProvider({
    required File settingsFile,
    required this.workspacesRootPath,
  }) : _store = JsonStore(settingsFile);

  final JsonStore _store;

  /// Where all project sandboxes live (read-only, shown in Settings).
  final String workspacesRootPath;

  String _defaultModelId = AiModel.fallbackId;
  bool _reducedMotion = false;
  bool _isReady = false;
  bool _disposed = false;

  bool get isReady => _isReady;

  /// Model pre-selected for newly created projects.
  String get defaultModelId => _defaultModelId;

  AiModel get defaultModel => AiModel.resolve(_defaultModelId);

  /// Disables the splash entrance animation (accessibility).
  bool get reducedMotion => _reducedMotion;

  static const String appName = 'Opencode';
  static const String appVersion = '0.1.0';
  static const String packageId = 'com.opencode.mobile';

  Future<void> load() async {
    final Map<String, dynamic>? data = await _store.readObject();
    if (data != null) {
      _defaultModelId = AiModel.resolve(data['defaultModelId'] as String?).id;
      _reducedMotion = data['reducedMotion'] as bool? ?? false;
    }
    _isReady = true;
    _safeNotify();
  }

  Future<void> setDefaultModel(String modelId) async {
    _defaultModelId = AiModel.resolve(modelId).id;
    _safeNotify();
    await _persist();
  }

  Future<void> setReducedMotion(bool value) async {
    _reducedMotion = value;
    _safeNotify();
    await _persist();
  }

  Future<void> _persist() => _store.writeObject(<String, dynamic>{
        'defaultModelId': _defaultModelId,
        'reducedMotion': _reducedMotion,
      });

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
