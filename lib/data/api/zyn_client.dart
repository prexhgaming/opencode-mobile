import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:opencode/data/api/completion_types.dart';
import 'package:opencode/data/api/sse_decoder.dart';
import 'package:opencode/data/api/zyn_api_exception.dart';
import 'package:opencode/data/api/zyn_models.dart';

/// Builds the HTTP client used for a single request.
///
/// Streaming needs a dedicated client per request: aborting a generation means
/// closing it, and closing a shared client would also kill unrelated calls.
typedef ZynHttpClientFactory = http.Client Function();

/// A live completion stream plus the ability to abort it.
class ChatStreamHandle {
  ChatStreamHandle._(this.chunks, this._abort);

  /// Parsed chunks: text and reasoning deltas as they arrive, then one terminal
  /// chunk carrying the assembled tool calls and usage, then `done`.
  final Stream<ChatChunk> chunks;

  final Future<void> Function() _abort;
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  /// Aborts the request. Idempotent, and safe after the stream has finished.
  Future<void> cancel() async {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    await _abort();
  }
}

/// Thin client for a zyn-api deployment.
///
/// It speaks the OpenAI-compatible contract that zyn-api exposes and does no
/// provider-specific work: tool-name aliasing, prompt fingerprinting, quota
/// failover and streaming framing all belong to the engine. This client only
/// assembles what the engine streams back.
class ZynClient {
  ZynClient({
    required this.baseUrl,
    this.apiKey = '',
    ZynHttpClientFactory? clientFactory,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _clientFactory = clientFactory ?? http.Client.new;

  /// Base endpoint, normalised to end in `/v1`.
  final String baseUrl;

  /// Local API key minted by zyn-api. May be empty when the engine runs with
  /// `LOCAL_API_KEY` configured to an empty value (open mode).
  final String apiKey;

  final ZynHttpClientFactory _clientFactory;

  /// Deadline for the short calls (health, models, non-streamed completion). A
  /// streamed completion has no deadline of its own: it lives as long as the
  /// agent keeps producing.
  final Duration requestTimeout;

  Uri get healthUri => Uri.parse('${_origin(baseUrl)}/health');

  Uri get modelsUri => Uri.parse('$baseUrl/models');

  Uri get chatCompletionsUri => Uri.parse('$baseUrl/chat/completions');

  static String _origin(String baseUrl) {
    final Uri? uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) {
      return baseUrl;
    }
    return uri.origin;
  }

  Map<String, String> get _headers => <String, String>{
        'content-type': 'application/json',
        'accept': 'application/json',
        if (apiKey.trim().isNotEmpty) 'authorization': 'Bearer ${apiKey.trim()}',
      };

  /// Public health probe (no auth required), used by "Test connection".
  Future<ZynHealth> health() async {
    final http.Client client = _clientFactory();
    try {
      final http.Response response =
          await client.get(healthUri).timeout(requestTimeout);
      _throwIfFailed(response.statusCode, response.body, response.headers);
      return ZynHealth.fromJson(_decodeObject(response.body));
    } on ZynApiException {
      rethrow;
    } on TimeoutException {
      throw ZynApiException.timeout(baseUrl, requestTimeout);
    } catch (error) {
      throw ZynApiException.connection(error, endpoint: baseUrl);
    } finally {
      client.close();
    }
  }

  /// Model catalogue, including zyn-api's own `auto` entry.
  Future<List<ZynModel>> listModels() async {
    final http.Client client = _clientFactory();
    try {
      final http.Response response =
          await client.get(modelsUri, headers: _headers).timeout(requestTimeout);
      _throwIfFailed(response.statusCode, response.body, response.headers);
      final Map<String, dynamic> json = _decodeObject(response.body);
      final Object? data = json['data'];
      if (data is! List<dynamic>) {
        return const <ZynModel>[];
      }
      return data
          .whereType<Map<String, dynamic>>()
          .map(ZynModel.fromJson)
          .where((ZynModel model) => model.id.isNotEmpty)
          .toList(growable: false);
    } on ZynApiException {
      rethrow;
    } on TimeoutException {
      throw ZynApiException.timeout(baseUrl, requestTimeout);
    } catch (error) {
      throw ZynApiException.connection(error, endpoint: baseUrl);
    } finally {
      client.close();
    }
  }

  /// Non-streamed completion.
  Future<ChatCompletion> chat({
    required String model,
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>>? tools,
    double? temperature,
    int? maxTokens,
    bool allowModelFallback = true,
  }) async {
    final http.Client client = _clientFactory();
    try {
      final http.Response response = await client
          .post(
            chatCompletionsUri,
            headers: _headers,
            body: jsonEncode(_payload(
              model: model,
              messages: messages,
              tools: tools,
              temperature: temperature,
              maxTokens: maxTokens,
              stream: false,
              allowModelFallback: allowModelFallback,
            )),
          )
          .timeout(requestTimeout);
      _throwIfFailed(response.statusCode, response.body, response.headers);
      return ChatCompletion.fromJson(_decodeObject(response.body));
    } on ZynApiException {
      rethrow;
    } on TimeoutException {
      throw ZynApiException.timeout(baseUrl, requestTimeout);
    } catch (error) {
      throw ZynApiException.connection(error, endpoint: baseUrl);
    } finally {
      client.close();
    }
  }

  /// Opens a streaming completion.
  ///
  /// The returned handle owns its own HTTP client; [ChatStreamHandle.cancel]
  /// closes it, which is what actually stops an in-flight generation.
  ChatStreamHandle streamChat({
    required String model,
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>>? tools,
    double? temperature,
    int? maxTokens,
    bool allowModelFallback = true,
  }) {
    final http.Client client = _clientFactory();
    final StreamController<ChatChunk> controller = StreamController<ChatChunk>();
    final SseDecoder decoder = SseDecoder();
    final ToolCallAccumulator accumulator = ToolCallAccumulator();

    StreamSubscription<String>? subscription;
    bool aborted = false;
    String? finishReason;
    ZynUsage? usage;

    void handlePayload(String payload) {
      // `[DONE]` only marks the end; the terminal chunk is emitted once the
      // stream closes so that trailing payloads are never lost.
      if (payload == '[DONE]') {
        return;
      }
      Object? decoded;
      try {
        decoded = jsonDecode(payload);
      } on FormatException {
        // Keep-alives and provider noise are not fatal on an open stream.
        return;
      }
      if (decoded is! Map<String, dynamic>) {
        return;
      }
      final Object? error = decoded['error'];
      if (error is Map<String, dynamic>) {
        throw ZynApiException.fromJson(error, endpoint: baseUrl);
      }
      usage = ZynUsage.fromJson(decoded['usage']) ?? usage;
      final Object? choices = decoded['choices'];
      if (choices is! List<dynamic> || choices.isEmpty) {
        return;
      }
      final Object? first = choices.first;
      if (first is! Map<String, dynamic>) {
        return;
      }
      final Object? reason = first['finish_reason'];
      if (reason is String && reason.isNotEmpty) {
        finishReason = reason;
      }
      final Object? delta = first['delta'];
      if (delta is! Map<String, dynamic>) {
        return;
      }
      accumulator.merge(delta['tool_calls']);
      final String? content = _textOf(delta['content']) ?? _textOf(first['text']);
      final String? reasoning =
          _textOf(delta['reasoning_content']) ?? _textOf(delta['reasoning']);
      if (content != null || reasoning != null) {
        controller.add(ChatChunk(content: content, reasoning: reasoning));
      }
    }

    Future<void> run() async {
      try {
        final http.Request request = http.Request('POST', chatCompletionsUri)
          ..headers.addAll(_headers)
          ..body = jsonEncode(_payload(
            model: model,
            messages: messages,
            tools: tools,
            temperature: temperature,
            maxTokens: maxTokens,
            stream: true,
            allowModelFallback: allowModelFallback,
          ));

        final http.StreamedResponse response = await client.send(request);
        if (response.statusCode != 200) {
          final String body = await response.stream.bytesToString();
          throw ZynApiException.fromBody(
            response.statusCode,
            body,
            headers: response.headers,
            endpoint: baseUrl,
          );
        }

        final Completer<void> finished = Completer<void>();
        subscription = response.stream.transform(utf8.decoder).listen(
          (String chunk) {
            try {
              for (final String payload in decoder.add(chunk)) {
                handlePayload(payload);
              }
            } catch (error, stack) {
              if (!finished.isCompleted) {
                finished.completeError(error, stack);
              }
            }
          },
          onError: (Object error, StackTrace stack) {
            if (!finished.isCompleted) {
              finished.completeError(
                error is ZynApiException
                    ? error
                    : ZynApiException.connection(error, endpoint: baseUrl),
                stack,
              );
            }
          },
          onDone: () {
            if (!finished.isCompleted) {
              finished.complete();
            }
          },
          cancelOnError: true,
        );
        await finished.future;

        if (aborted) {
          return;
        }
        // A stream that ended without a final blank line still has a payload
        // worth keeping.
        for (final String payload in decoder.close()) {
          handlePayload(payload);
        }
        final List<ToolCallRequest> calls = accumulator.build();
        controller.add(ChatChunk(
          toolCalls: calls,
          finishReason: calls.isNotEmpty ? 'tool_calls' : (finishReason ?? 'stop'),
          usage: usage,
        ));
        controller.add(const ChatChunk(done: true));
      } on ZynApiException catch (error) {
        if (!aborted) {
          controller.addError(error);
        }
      } catch (error, stack) {
        if (!aborted) {
          controller.addError(
            error is ZynApiException
                ? error
                : ZynApiException.connection(error, endpoint: baseUrl),
            stack,
          );
        }
      } finally {
        await subscription?.cancel();
        client.close();
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }

    unawaited(run());

    return ChatStreamHandle._(controller.stream, () async {
      aborted = true;
      await subscription?.cancel();
      client.close();
      if (!controller.isClosed) {
        await controller.close();
      }
    });
  }

  Map<String, dynamic> _payload({
    required String model,
    required List<Map<String, dynamic>> messages,
    required bool stream,
    List<Map<String, dynamic>>? tools,
    double? temperature,
    int? maxTokens,
    bool allowModelFallback = true,
  }) =>
      <String, dynamic>{
        'model': model,
        'messages': messages,
        'stream': stream,
        if (tools != null && tools.isNotEmpty) 'tools': tools,
        if (tools != null && tools.isNotEmpty) 'tool_choice': 'auto',
        if (temperature != null) 'temperature': temperature,
        if (maxTokens != null) 'max_tokens': maxTokens,
        // zyn-api's per-request opt-out of free-model failover.
        'model_fallback': allowModelFallback,
      };

  static void _throwIfFailed(
    int statusCode,
    String body,
    Map<String, String> headers,
  ) {
    if (statusCode >= 200 && statusCode < 300) {
      return;
    }
    throw ZynApiException.fromBody(statusCode, body, headers: headers);
  }

  static Map<String, dynamic> _decodeObject(String body) {
    if (body.trim().isEmpty) {
      return <String, dynamic>{};
    }
    try {
      final Object? decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  /// Reads a text delta, tolerating both a plain string and content parts.
  static String? _textOf(Object? value) {
    if (value is String) {
      return value.isEmpty ? null : value;
    }
    if (value is List<dynamic>) {
      final StringBuffer buffer = StringBuffer();
      for (final Object? part in value) {
        if (part is Map<String, dynamic>) {
          final Object? text = part['text'];
          if (text is String) {
            buffer.write(text);
          }
        } else if (part is String) {
          buffer.write(part);
        }
      }
      return buffer.isEmpty ? null : buffer.toString();
    }
    return null;
  }
}
