import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:opencode/engine/opencode_catalog.dart';
import 'package:opencode/engine/opencode_fingerprint.dart';
import 'package:opencode/engine/opencode_ids.dart';
import 'package:opencode/engine/opencode_tools_alias.dart';

/// The built-in engine: an OpenAI-compatible server on loopback.
///
/// This is the part of zyn-api the app actually needs, ported to Dart so nothing
/// external has to run. It accepts the same requests the app's `ZynClient` sends,
/// rewrites them into the shape upstream's free tier expects (see
/// `opencode_fingerprint.dart`), and streams the answer back with tool names
/// restored.
///
/// Deliberately not ported: the admin SPA/API, relay deployment, forward-proxy
/// egress pools and the Kilo upstream. Those need credentials or infrastructure a
/// phone does not have; direct egress plus quota failover is what makes the agent
/// work.
class EngineServer {
  EngineServer({
    required this.apiKey,
    required this.catalog,
    required this.workingDirectory,
    // `/zen/v1` is the CATALOG host and demands a real Zen key; inference lives
    // on `/inference/v1` and answers the free-tier `Bearer public`. Posting
    // chat completions to `/zen/v1` returns 401 `AuthError: Missing API key.`
    this.upstreamChatUrl = 'https://opencode.ai/inference/v1/chat/completions',
    this.maxFallback = 3,
    this.maxAuto = 6,
    HttpClient Function()? clientFactory,
  }) : _clientFactory = clientFactory ?? HttpClient.new;

  /// The key the app must present. Generated per install, never hard-coded.
  final String apiKey;

  /// Swapped wholesale by `refreshCatalog()`.
  EngineCatalog catalog;

  /// Reported to upstream as the working directory in the `<env>` block.
  final String workingDirectory;

  final String upstreamChatUrl;

  /// Failover budget for a named model, and the wider budget for `auto`.
  final int maxFallback;
  final int maxAuto;

  final HttpClient Function() _clientFactory;

  final Map<String, _Cooldown> _cooldowns = <String, _Cooldown>{};
  final DateTime _startedAt = DateTime.now();

  HttpServer? _server;

  int get port => _server?.port ?? 0;

  bool get isRunning => _server != null;

  Duration get uptime => DateTime.now().difference(_startedAt);

  /// Binds loopback. Port 0 asks the OS for a free one, which is what the app
  /// uses: a fixed port can collide with another app or a previous instance.
  Future<void> start({String host = '127.0.0.1', int preferredPort = 0}) async {
    if (_server != null) {
      return;
    }
    _server = await HttpServer.bind(host, preferredPort);
    _server!.listen(
      (HttpRequest request) {
        // A failed request must never take the listener down.
        unawaited(_handle(request));
      },
      onError: (Object _) {},
    );
  }

  Future<void> stop() async {
    final HttpServer? server = _server;
    _server = null;
    await server?.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final HttpResponse response = request.response;
    _applyHeaders(response);
    try {
      final String path = request.uri.path;
      if (request.method == 'OPTIONS') {
        response.statusCode = HttpStatus.noContent;
        await response.close();
        return;
      }
      if (_hasPathTraversal(request.uri.toString())) {
        await _sendError(response, HttpStatus.badRequest, 'Invalid path');
        return;
      }

      if (path == '/health' || path == '/v1/health') {
        await _sendJson(response, HttpStatus.ok, _healthJson());
        return;
      }
      if (path == '/v1/models' && request.method == 'GET') {
        if (!_authorized(request)) {
          await _unauthorized(response);
          return;
        }
        await _sendJson(response, HttpStatus.ok, <String, dynamic>{
          'object': 'list',
          'data': catalog.modelEntries,
        });
        return;
      }
      if (path == '/v1/status' && request.method == 'GET') {
        if (!_authorized(request)) {
          await _unauthorized(response);
          return;
        }
        await _sendJson(response, HttpStatus.ok, _statusJson());
        return;
      }
      if (path == '/v1/chat/completions' && request.method == 'POST') {
        if (!_authorized(request)) {
          await _unauthorized(response);
          return;
        }
        await _chatCompletions(request, response);
        return;
      }

      await _sendError(response, HttpStatus.notFound, 'Unknown endpoint: $path');
    } on Object catch (error) {
      try {
        await _sendError(
          response,
          HttpStatus.internalServerError,
          'Engine failure: $error',
        );
      } on Object {
        await response.close();
      }
    }
  }

  // ── Auth ────────────────────────────────────────────────────────────────

  /// Accepts the three shapes the app and curl use, and compares without an
  /// early exit so the key cannot be probed byte by byte.
  bool _authorized(HttpRequest request) {
    String? presented;
    final String authorization = request.headers.value('authorization') ?? '';
    if (authorization.toLowerCase().startsWith('bearer ')) {
      presented = authorization.substring(7).trim();
    }
    presented ??= request.headers.value('x-api-key')?.trim();
    presented ??= request.uri.queryParameters['api_key']?.trim();
    if (presented == null || presented.isEmpty) {
      return false;
    }
    return _constantTimeEquals(presented, apiKey);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    int diff = 0;
    for (int i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  Future<void> _unauthorized(HttpResponse response) => _sendError(
        response,
        HttpStatus.unauthorized,
        'Invalid or missing API key. The app stores its key automatically; '
        'other clients must send it as a Bearer token.',
        type: 'authentication_error',
        code: 'invalid_api_key',
      );

  // ── Completions ─────────────────────────────────────────────────────────

  Future<void> _chatCompletions(
    HttpRequest request,
    HttpResponse response,
  ) async {
    final String raw;
    try {
      raw = await _readBody(request);
    } on Object {
      await _sendError(response, HttpStatus.badRequest, 'Request body too large');
      return;
    }

    Map<String, dynamic> parsed;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('body is not an object');
      }
      parsed = decoded.cast<String, dynamic>();
    } on Object {
      await _sendError(
        response,
        HttpStatus.badRequest,
        'Request body must be a JSON object',
        code: 'invalid_json',
      );
      return;
    }

    final bool clientWantsStream = parsed['stream'] == true;
    final bool allowFallback = parsed['model_fallback'] != false;
    final Object? rawModel = parsed['model'];
    final String requestedModel =
        rawModel is String && rawModel.trim().isNotEmpty ? rawModel.trim() : 'auto';

    final List<String> freeModels = catalog.freeModelIds;
    List<String> attempts = planModelAttempts(
      requestedModel,
      freeModels: freeModels,
      max: isAutoModel(requestedModel) ? maxAuto : maxFallback,
      inCooldown: _inCooldown,
    );
    if (attempts.isEmpty && freeModels.isEmpty) {
      // No catalog yet (offline first run). Honour the caller's model only when
      // its id is free-shaped: a stale saved id such as `claude-sonnet-4` would
      // bill or 401, so anything else becomes `auto` and the upstream default
      // applies.
      attempts = <String>[
        isAutoModel(requestedModel) || looksFreeModelId(requestedModel)
            ? requestedModel
            : 'auto',
      ];
    }
    if (attempts.isEmpty && !allowFallback) {
      attempts = <String>[requestedModel];
    }
    if (attempts.isEmpty) {
      final int retrySeconds = _soonestRetrySeconds();
      await _sendError(
        response,
        HttpStatus.tooManyRequests,
        'Every free model is in quota cooldown. Retry in ${retrySeconds}s.',
        type: 'rate_limit_error',
        code: 'quota_exhausted',
        retryAfterSeconds: retrySeconds,
      );
      return;
    }

    _UpstreamFailure? lastFailure;
    for (int index = 0; index < attempts.length; index++) {
      final String modelId = attempts[index];
      final bool hasMore = index < attempts.length - 1;

      final Map<String, dynamic> body = Map<String, dynamic>.of(parsed)
        ..['model'] = modelId
        // An engine-level hint, not an upstream field: upstream rejects unknown
        // keys, so it must not be forwarded.
        ..remove('model_fallback');

      final OpencodeTransform transform = transformOpencodeBody(
        body,
        workingDirectory: workingDirectory,
      );

      HttpClient? client;
      try {
        client = _clientFactory();
        client.connectionTimeout = const Duration(seconds: 20);
        final HttpClientRequest upstream =
            await client.postUrl(Uri.parse(upstreamChatUrl));
        // Identity encoding keeps chunks flowing; gzip would buffer the stream.
        upstream.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        opencodeHeaders(callerKey: 'key:local').forEach((String key, String value) {
          upstream.headers.set(key, value);
        });
        upstream.add(encodeBody(transform.body));

        final HttpClientResponse upstreamResponse = await upstream.close();

        if (upstreamResponse.statusCode != HttpStatus.ok) {
          final String errorText =
              await const Utf8Decoder(allowMalformed: true).bind(upstreamResponse).join();
          lastFailure = _recordFailure(
            modelId,
            upstreamResponse.statusCode,
            errorText,
            upstreamResponse.headers.value('retry-after'),
          );
          if (lastFailure.kind == _FailureKind.quota) {
            // The session carries the budget upstream meters, so a burned one
            // must be replaced or every later request inherits the refusal.
            burnSession('key:local');
          }
          if (hasMore && allowFallback && lastFailure.shouldFailover) {
            continue;
          }
          await _sendUpstreamError(response, lastFailure);
          return;
        }

        if (clientWantsStream) {
          await _pipeStream(upstreamResponse, response, transform.aliases, client);
        } else {
          await _aggregate(upstreamResponse, response, transform.aliases, modelId);
          // The non-streamed path owns its client: the streaming path closes it
          // in its own `finally`, and leaving this one open would leak a socket
          // per request.
          client.close(force: true);
        }
        return;
      } on Object catch (error) {
        client?.close(force: true);
        lastFailure = _UpstreamFailure(
          kind: _FailureKind.transport,
          status: 0,
          message: '$error',
          retryAfterSeconds: 5,
        );
        if (hasMore && allowFallback) {
          continue;
        }
        await _sendError(
          response,
          HttpStatus.badGateway,
          'Could not reach the OpenCode upstream: $error',
          type: 'api_error',
          code: 'upstream_unreachable',
          retryAfterSeconds: 5,
        );
        return;
      }
    }

    await _sendUpstreamError(response, lastFailure);
  }

  /// Pipes SSE through, restoring aliases **per line**.
  ///
  /// A `data:` line can be split across TCP packets, so bytes are buffered and
  /// only complete lines are decoded and rewritten. Blank lines are written back
  /// as they are — they delimit SSE events, so dropping one would merge two
  /// events into one malformed one.
  Future<void> _pipeStream(
    HttpClientResponse upstream,
    HttpResponse response,
    Map<String, String> aliases,
    HttpClient client,
  ) async {
    final String Function(String) restore = compileToolAliasRestorer(aliases);
    response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8');
    response.headers
      ..set('cache-control', 'no-cache')
      ..set('connection', 'keep-alive')
      ..set('x-accel-buffering', 'no');

    final List<int> buffer = <int>[];
    bool clientGone = false;
    unawaited(
      response.done.catchError((Object _) {
        clientGone = true;
      }),
    );

    try {
      await for (final List<int> chunk in upstream) {
        if (clientGone) {
          break;
        }
        buffer.addAll(chunk);
        int start = 0;
        for (int i = 0; i < buffer.length; i++) {
          if (buffer[i] != 0x0A) {
            continue;
          }
          final String line = utf8.decode(
            buffer.sublist(start, i),
            allowMalformed: true,
          );
          start = i + 1;
          response.write('${restore(line)}\n');
        }
        if (start > 0) {
          buffer.removeRange(0, start);
        }
        await response.flush();
      }
      if (!clientGone && buffer.isNotEmpty) {
        // A stream that ended without a trailing newline: still a full event.
        final String tail = utf8.decode(buffer, allowMalformed: true);
        response.write(restore(tail));
      }
    } on Object {
      // The client hung up mid-stream; nothing left to send.
    } finally {
      client.close(force: true);
      await response.close();
    }
  }

  /// Collapses an SSE stream into one non-streamed completion.
  ///
  /// The engine forces `stream:true` upstream, so a caller that asked for a
  /// single reply gets its deltas merged here — content, reasoning, tool-call
  /// fragments and usage.
  Future<void> _aggregate(
    HttpClientResponse upstream,
    HttpResponse response,
    Map<String, String> aliases,
    String modelId,
  ) async {
    final String Function(String) restore = compileToolAliasRestorer(aliases);
    final StringBuffer content = StringBuffer();
    final StringBuffer reasoning = StringBuffer();
    final Map<int, Map<String, dynamic>> toolCalls = <int, Map<String, dynamic>>{};
    Map<String, dynamic>? usage;
    String finishReason = 'stop';

    final String raw = await const Utf8Decoder(allowMalformed: true).bind(upstream).join();
    for (final String line in const LineSplitter().convert(raw)) {
      if (!line.startsWith('data:')) {
        continue;
      }
      final String payload = line.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') {
        continue;
      }
      final Object? decoded = jsonDecode(payload);
      if (decoded is! Map) {
        continue;
      }
      if (decoded['usage'] is Map) {
        usage = (decoded['usage'] as Map).cast<String, dynamic>();
      }
      final Object? choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) {
        continue;
      }
      final Object? first = choices.first;
      if (first is! Map) {
        continue;
      }
      if (first['finish_reason'] is String) {
        finishReason = first['finish_reason'] as String;
      }
      final Object? delta = first['delta'] ?? first['message'];
      if (delta is! Map) {
        continue;
      }
      final Object? text = delta['content'];
      if (text is String) {
        content.write(text);
      }
      final Object? think = delta['reasoning_content'] ?? delta['reasoning'];
      if (think is String) {
        reasoning.write(think);
      }
      final Object? calls = delta['tool_calls'];
      if (calls is List) {
        for (final Object? rawCall in calls) {
          if (rawCall is! Map) {
            continue;
          }
          final int index = rawCall['index'] is num
              ? (rawCall['index'] as num).toInt()
              : toolCalls.length;
          final Map<String, dynamic> entry = toolCalls.putIfAbsent(
            index,
            () => <String, dynamic>{
              'id': rawCall['id'],
              'type': 'function',
              'function': <String, dynamic>{'name': '', 'arguments': ''},
            },
          );
          if (rawCall['id'] is String && rawCall['id'] != '') {
            entry['id'] = rawCall['id'];
          }
          final Object? function = rawCall['function'];
          if (function is Map) {
            final Map<String, dynamic> target =
                (entry['function'] as Map).cast<String, dynamic>();
            final Object? name = function['name'];
            if (name is String) {
              target['name'] = '${target['name']}$name';
            }
            final Object? arguments = function['arguments'];
            if (arguments is String) {
              target['arguments'] = '${target['arguments']}$arguments';
            }
          }
        }
      }
    }

    final List<Map<String, dynamic>> calls = <Map<String, dynamic>>[];
    for (final MapEntry<int, Map<String, dynamic>> entry in toolCalls.entries.toList()
      ..sort((MapEntry<int, Map<String, dynamic>> a, MapEntry<int, Map<String, dynamic>> b) =>
          a.key.compareTo(b.key))) {
      final Map<String, dynamic> call = entry.value;
      final Map<String, dynamic> function =
          (call['function'] as Map).cast<String, dynamic>();
      if ('${function['name']}'.isEmpty) {
        continue;
      }
      call['id'] ??= 'call_${entry.key}';
      if ('${function['arguments']}'.isEmpty) {
        function['arguments'] = '{}';
      }
      calls.add(call);
    }

    final Map<String, dynamic> message = <String, dynamic>{
      'role': 'assistant',
      'content': content.toString(),
      if (reasoning.isNotEmpty) 'reasoning_content': reasoning.toString(),
      if (calls.isNotEmpty) 'tool_calls': calls,
    };

    final Map<String, dynamic> payload = <String, dynamic>{
      'id': 'chatcmpl-${DateTime.now().microsecondsSinceEpoch}',
      'object': 'chat.completion',
      'created': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'model': modelId,
      'choices': <Map<String, dynamic>>[
        <String, dynamic>{
          'index': 0,
          'message': message,
          'finish_reason': calls.isNotEmpty ? 'tool_calls' : finishReason,
        },
      ],
      if (usage != null) 'usage': usage,
    };

    // Restore on the serialised form so tool names inside nested arguments are
    // rewritten exactly as they would be on a streamed line.
    final String restored = restore(jsonEncode(payload));
    response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json;
    response.write(restored);
    await response.close();
  }

  // ── Failure bookkeeping ─────────────────────────────────────────────────

  _UpstreamFailure _recordFailure(
    String modelId,
    int status,
    String body,
    String? retryAfterHeader,
  ) {
    final _FailureKind kind = _classify(status, body);
    final int retrySeconds = _retrySecondsOf(retryAfterHeader, body, kind);
    if (kind == _FailureKind.quota || kind == _FailureKind.ipFlagged) {
      _cooldowns[modelId] = _Cooldown(
        until: DateTime.now().add(Duration(seconds: retrySeconds)),
        kind: kind,
      );
    }
    return _UpstreamFailure(
      kind: kind,
      status: status,
      message: body.trim().isEmpty ? 'Upstream error $status' : body.trim(),
      retryAfterSeconds: retrySeconds,
    );
  }

  static _FailureKind _classify(int status, String body) {
    final String lower = body.toLowerCase();
    if (lower.contains('freeusagelimiterror') || lower.contains('quota')) {
      return _FailureKind.quota;
    }
    if (status == 403 || lower.contains('abusive traffic')) {
      return _FailureKind.ipFlagged;
    }
    if (status == 404 || (lower.contains('model') && lower.contains('not found'))) {
      return _FailureKind.retired;
    }
    return _FailureKind.other;
  }

  static int _retrySecondsOf(String? header, String body, _FailureKind kind) {
    if (header != null) {
      final int? seconds = int.tryParse(header.trim());
      if (seconds != null && seconds > 0) {
        return seconds;
      }
    }
    final RegExpMatch? match =
        RegExp(r'retry in (\d+)s', caseSensitive: false).firstMatch(body);
    if (match != null) {
      final int? seconds = int.tryParse(match.group(1) ?? '');
      if (seconds != null && seconds > 0) {
        return seconds;
      }
    }
    return switch (kind) {
      _FailureKind.quota => 60,
      // An IP flag parks the upstream for an hour upstream-side; retrying sooner
      // only burns the caller's budget.
      _FailureKind.ipFlagged => 3600,
      _ => 5,
    };
  }

  bool _inCooldown(String modelId) {
    final _Cooldown? cooldown = _cooldowns[modelId];
    if (cooldown == null) {
      return false;
    }
    if (cooldown.until.isAfter(DateTime.now())) {
      return true;
    }
    _cooldowns.remove(modelId);
    return false;
  }

  int _soonestRetrySeconds() {
    int soonest = 60;
    final DateTime now = DateTime.now();
    for (final _Cooldown cooldown in _cooldowns.values) {
      final int seconds = cooldown.until.difference(now).inSeconds;
      if (seconds > 0 && seconds < soonest) {
        soonest = seconds;
      }
    }
    return soonest < 1 ? 1 : soonest;
  }

  Future<void> _sendUpstreamError(
    HttpResponse response,
    _UpstreamFailure? failure,
  ) async {
    if (failure == null) {
      await _sendError(response, HttpStatus.badGateway, 'No upstream attempt succeeded');
      return;
    }
    switch (failure.kind) {
      case _FailureKind.quota:
        await _sendError(
          response,
          HttpStatus.tooManyRequests,
          'The free-tier quota for this model is exhausted upstream. Retry in '
          '${failure.retryAfterSeconds}s, or pick another model.',
          type: 'rate_limit_error',
          code: 'quota_exhausted',
          retryAfterSeconds: failure.retryAfterSeconds,
        );
      case _FailureKind.ipFlagged:
        await _sendError(
          response,
          HttpStatus.serviceUnavailable,
          'Upstream blocked this device\'s egress IP (abusive traffic). Retry in '
          '${failure.retryAfterSeconds}s.',
          type: 'rate_limit_error',
          code: 'egress_ip_flagged',
          retryAfterSeconds: failure.retryAfterSeconds,
        );
      case _FailureKind.retired:
        await _sendError(
          response,
          HttpStatus.badGateway,
          'That model is no longer available upstream. Refresh the model list '
          'and pick another one.',
          code: 'model_not_found',
        );
      case _FailureKind.transport:
        await _sendError(
          response,
          HttpStatus.badGateway,
          'Could not reach the OpenCode upstream: ${failure.message}',
          code: 'upstream_unreachable',
          retryAfterSeconds: failure.retryAfterSeconds,
        );
      case _FailureKind.other:
        await _sendError(
          response,
          failure.status == 0 ? HttpStatus.badGateway : failure.status,
          failure.message,
          code: 'upstream_error',
        );
    }
  }

  // ── Payloads ────────────────────────────────────────────────────────────

  Map<String, dynamic> _healthJson() => <String, dynamic>{
        'status': 'ok',
        'engine': 'built-in',
        'version': '1.0.0',
        'runtime': 'dart',
        'uptime': uptime.inSeconds,
        'models': catalog.models.length,
        'modelsCount': catalog.models.length,
      };

  Map<String, dynamic> _statusJson() => <String, dynamic>{
        'status': 'ok',
        'engine': 'built-in',
        'uptime': uptime.inSeconds,
        'catalog': <String, dynamic>{
          'models': catalog.models.length,
          'fetchedAt': catalog.fetchedAt?.toIso8601String(),
          'chatBaseUrl': catalog.chatBaseUrl,
        },
        'cooldowns': <Map<String, dynamic>>[
          for (final MapEntry<String, _Cooldown> entry in _cooldowns.entries)
            <String, dynamic>{
              'model': entry.key,
              'kind': entry.value.kind.name,
              'retryInSeconds': entry.value.until.difference(DateTime.now()).inSeconds,
            },
        ],
      };

  // ── Plumbing ────────────────────────────────────────────────────────────

  void _applyHeaders(HttpResponse response) {
    response.headers
      ..set('x-content-type-options', 'nosniff')
      ..set('access-control-allow-origin', '*')
      ..set('access-control-allow-headers', 'authorization, content-type, x-api-key')
      ..set('access-control-allow-methods', 'GET, POST, OPTIONS');
  }

  /// Rejects `..` in both raw and percent-encoded form.
  static bool _hasPathTraversal(String rawUrl) {
    final RegExp pattern =
        RegExp(r'(?:^|[^a-zA-Z0-9])(?:\.{2,}(?:/|$)|(?:%2e){2})', caseSensitive: false);
    if (pattern.hasMatch(rawUrl)) {
      return true;
    }
    try {
      final String decoded = Uri.decodeFull(rawUrl);
      return decoded != rawUrl && pattern.hasMatch(decoded);
    } on Object {
      return false;
    }
  }

  static Future<String> _readBody(
    HttpRequest request, {
    int maxBytes = 10 * 1024 * 1024,
  }) async {
    final BytesBuilder builder = BytesBuilder(copy: false);
    await for (final List<int> chunk in request) {
      builder.add(chunk);
      if (builder.length > maxBytes) {
        throw const FormatException('Request body too large');
      }
    }
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  }

  Future<void> _sendJson(
    HttpResponse response,
    int status,
    Map<String, dynamic> body,
  ) async {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  Future<void> _sendError(
    HttpResponse response,
    int status,
    String message, {
    String type = 'api_error',
    String? code,
    int? retryAfterSeconds,
  }) async {
    if (retryAfterSeconds != null) {
      response.headers.set('retry-after', '$retryAfterSeconds');
    }
    await _sendJson(response, status, <String, dynamic>{
      'error': <String, dynamic>{
        'message': message,
        'type': type,
        'code': code,
        'param': null,
      },
    });
  }
}

enum _FailureKind { quota, ipFlagged, retired, transport, other }

class _Cooldown {
  const _Cooldown({required this.until, required this.kind});

  final DateTime until;
  final _FailureKind kind;
}

class _UpstreamFailure {
  const _UpstreamFailure({
    required this.kind,
    required this.status,
    required this.message,
    required this.retryAfterSeconds,
  });

  final _FailureKind kind;
  final int status;
  final String message;
  final int retryAfterSeconds;

  /// A quota refusal or a retired model says nothing about the other free
  /// models, so the same payload can be replayed on the next one.
  bool get shouldFailover =>
      kind == _FailureKind.quota ||
      kind == _FailureKind.retired ||
      status == 429 ||
      status == 503;
}
