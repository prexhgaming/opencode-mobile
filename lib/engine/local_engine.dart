import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:opencode/engine/engine_server.dart';
import 'package:opencode/engine/opencode_catalog.dart';
import 'package:opencode/engine/opencode_fingerprint.dart';
import 'package:opencode/engine/opencode_ids.dart';

/// Owns the built-in engine: its state file, its catalog cache and its socket.
///
/// The engine is started once at boot and then never reconfigured by the user —
/// the app learns its base URL and key from here, which is what removes the
/// external process (and the hand-typed endpoint) from the flow.
class LocalEngine extends ChangeNotifier {
  LocalEngine({required this.stateDirectory});

  /// App-private directory holding `engine.json` and `catalog.json`.
  final Directory stateDirectory;

  EngineServer? _server;
  EngineCatalog _catalog = const EngineCatalog.empty();
  String _apiKey = '';
  bool _starting = false;
  String? _error;
  bool _disposed = false;

  bool get isRunning => _server?.isRunning ?? false;
  bool get isStarting => _starting;
  String? get error => _error;

  /// The per-install key. Generated on first boot, then reused.
  String get apiKey => _apiKey;

  int get port => _server?.port ?? 0;

  /// Loopback base the app talks to, always ending in `/v1`.
  String get baseUrl => 'http://127.0.0.1:$port/v1';

  int get modelCount => _catalog.models.length;

  bool get hasCatalog => _catalog.models.isNotEmpty;

  DateTime? get catalogFetchedAt => _catalog.fetchedAt;

  File get _stateFile => File('${stateDirectory.path}/engine.json');

  File get _cacheFile => File('${stateDirectory.path}/catalog.json');

  /// Binds loopback and returns as soon as the socket is up.
  ///
  /// The catalog refresh is deliberately *not* awaited: the splash should not
  /// wait on a network round-trip, and the engine can serve `auto` without a
  /// catalog at all.
  Future<void> start() async {
    if (_server != null || _starting) {
      return;
    }
    _starting = true;
    _safeNotify();
    try {
      await stateDirectory.create(recursive: true);
      final Map<String, dynamic> state = await _readState();
      final Object? storedKey = state['apiKey'];
      _apiKey = storedKey is String && storedKey.trim().isNotEmpty
          ? storedKey.trim()
          : randomHex(24);
      final Object? storedProject = state['projectId'];
      final String projectId = storedProject is String && storedProject.isNotEmpty
          ? storedProject
          : randomHex(20);
      // The project id must survive a restart: it is part of the fingerprint.
      setOpencodeProjectId(projectId);
      await _stateFile.writeAsString(
        jsonEncode(<String, String>{'apiKey': _apiKey, 'projectId': projectId}),
      );

      _catalog = await _loadCachedCatalog();
      final EngineServer server = EngineServer(
        apiKey: _apiKey,
        catalog: _catalog,
        workingDirectory: stateDirectory.path,
      );
      await server.start();
      _server = server;
      _error = null;
    } on Object catch (error) {
      _error = 'The built-in engine could not start: $error';
    } finally {
      _starting = false;
      _safeNotify();
    }
    if (_server != null) {
      unawaited(refreshCatalog());
    }
  }

  /// Re-reads the upstream catalog and swaps it into the running server.
  Future<void> refreshCatalog() async {
    final EngineCatalog fresh = await EngineCatalog.load(
      cacheFile: _cacheFile,
      fetch: _fetch,
      ttl: Duration.zero,
    );
    if (fresh.models.isEmpty) {
      return;
    }
    _catalog = fresh;
    _server?.catalog = fresh;
    _safeNotify();
  }

  Future<void> restart() async {
    await stop();
    await start();
  }

  Future<void> stop() async {
    final EngineServer? server = _server;
    _server = null;
    await server?.stop();
    _safeNotify();
  }

  /// Cache only: a cold start must not block on the network.
  Future<EngineCatalog> _loadCachedCatalog() async {
    try {
      if (!_cacheFile.existsSync()) {
        return const EngineCatalog.empty();
      }
      return EngineCatalog.fromCacheJson(
        jsonDecode(await _cacheFile.readAsString()),
      );
    } on Object {
      return const EngineCatalog.empty();
    }
  }

  Future<Map<String, dynamic>> _readState() async {
    try {
      if (!_stateFile.existsSync()) {
        return <String, dynamic>{};
      }
      final Object? decoded = jsonDecode(await _stateFile.readAsString());
      return decoded is Map
          ? decoded.cast<String, dynamic>()
          : <String, dynamic>{};
    } on Object {
      // A corrupt state file just means a fresh key; nothing here is precious.
      return <String, dynamic>{};
    }
  }

  Future<String> _fetch(Uri uri) async {
    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final HttpClientRequest request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      final HttpClientResponse response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('catalog answered ${response.statusCode}', uri: uri);
      }
      return await const Utf8Decoder(allowMalformed: true)
          .bind(response)
          .join();
    } finally {
      client.close(force: true);
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final EngineServer? server = _server;
    _server = null;
    unawaited(server?.stop());
    super.dispose();
  }
}
