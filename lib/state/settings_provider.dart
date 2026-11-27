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

  /// Default engine endpoint. Termux runs zyn-api on the device itself, so
  /// loopback is the correct starting point; Settings can point at a LAN host.
  static const String defaultApiBaseUrl = 'http://127.0.0.1:18080/v1';

  /// `auto` is a real entry in zyn-api's `/v1/models`: it delegates the choice
  /// of free model to the router instead of pinning one model.
  static const String autoModelId = 'auto';

  String _defaultModelId = AiModel.fallbackId;
  bool _reducedMotion = false;
  bool _isReady = false;
  bool _disposed = false;

  String _apiBaseUrl = defaultApiBaseUrl;
  String _apiKey = '';
  String _engineModelId = autoModelId;
  String? _engineProjectId;

  bool get isReady => _isReady;

  /// Model pre-selected for newly created projects (local catalogue).
  String get defaultModelId => _defaultModelId;

  AiModel get defaultModel => AiModel.resolve(_defaultModelId);

  /// Disables the splash entrance animation (accessibility).
  bool get reducedMotion => _reducedMotion;

  /// Engine endpoint, always normalised so it ends in `/v1`.
  String get apiBaseUrl => _apiBaseUrl;

  /// Local API key zyn-api prints at startup (`sk-local-...`).
  String get apiKey => _apiKey;

  bool get hasApiKey => _apiKey.trim().isNotEmpty;

  /// Model sent to the engine; [autoModelId] unless the user pinned one.
  String get engineModelId => _engineModelId;

  /// Project whose sandbox the agent works in.
  ///
  /// The agent can only reach a project's own `files/` directory, so this value
  /// is part of the isolation contract rather than a UI preference.
  String? get engineProjectId => _engineProjectId;

  /// `POST` target for a completion (streaming or not).
  String get chatCompletionsUrl => '$_apiBaseUrl/chat/completions';

  /// `GET` target for the model catalogue.
  String get modelsUrl => '$_apiBaseUrl/models';

  /// `GET` target for the public health probe, which sits outside `/v1`.
  String get healthUrl {
    final Uri? uri = Uri.tryParse(_apiBaseUrl);
    if (uri == null || uri.host.isEmpty) {
      return Uri.parse(defaultApiBaseUrl).origin + '/health';
    }
    return '${uri.origin}/health';
  }

  static const String appName = 'Opencode';
  static const String appVersion = '0.1.0';
  static const String packageId = 'com.opencode.mobile';

  /// Accepts `host`, `host:port`, `http://host:18080` or a full `.../v1` URL and
  /// returns an absolute base that always ends in `/v1`.
  ///
  /// Users type the address they see in the zyn-api banner, which is quoted as
  /// `http://127.0.0.1:18080/v1` — but a bare host or the web dashboard URL at
  /// `http://127.0.0.1:18080/` is just as likely, so both are accepted.
  static String normalizeBaseUrl(String raw) {
    String value = raw.trim();
    if (value.isEmpty) {
      return defaultApiBaseUrl;
    }
    if (!value.startsWith('http://') && !value.startsWith('https://')) {
      value = 'http://$value';
    }
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    final Uri? uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) {
      return defaultApiBaseUrl;
    }
    final String path = uri.path;
    if (path.isEmpty || path == '/') {
      return '${uri.origin}/v1';
    }
    return value;
  }

  Future<void> load() async {
    final Map<String, dynamic>? data = await _store.readObject();
    if (data != null) {
      _defaultModelId = AiModel.resolve(data['defaultModelId'] as String?).id;
      final Object? motion = data['reducedMotion'];
      _reducedMotion = motion is bool && motion;
      _apiBaseUrl = normalizeBaseUrl(
        data['apiBaseUrl'] is String
            ? data['apiBaseUrl'] as String
            : defaultApiBaseUrl,
      );
      _apiKey = data['apiKey'] is String ? (data['apiKey'] as String).trim() : '';
      final Object? model = data['engineModelId'];
      _engineModelId =
          model is String && model.trim().isNotEmpty ? model.trim() : autoModelId;
      final Object? project = data['engineProjectId'];
      _engineProjectId = project is String && project.trim().isNotEmpty
          ? project.trim()
          : null;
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

  Future<void> setApiBaseUrl(String value) async {
    _apiBaseUrl = normalizeBaseUrl(value);
    _safeNotify();
    await _persist();
  }

  Future<void> setApiKey(String value) async {
    _apiKey = value.trim();
    _safeNotify();
    await _persist();
  }

  Future<void> setEngineModel(String modelId) async {
    final String trimmed = modelId.trim();
    _engineModelId = trimmed.isEmpty ? autoModelId : trimmed;
    _safeNotify();
    await _persist();
  }

  Future<void> setEngineProject(String? projectId) async {
    _engineProjectId = projectId;
    _safeNotify();
    await _persist();
  }

  Future<void> _persist() => _store.writeObject(<String, dynamic>{
        'defaultModelId': _defaultModelId,
        'reducedMotion': _reducedMotion,
        'apiBaseUrl': _apiBaseUrl,
        'apiKey': _apiKey,
        'engineModelId': _engineModelId,
        'engineProjectId': _engineProjectId,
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
