import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/engine/engine_server.dart';
import 'package:opencode/engine/opencode_catalog.dart';

/// Round-trip tests against a real loopback socket, with a stubbed upstream.
///
/// A mocked `HttpClient` would not prove the thing that matters here: that a tool
/// name aliased on the way upstream comes back under the caller's own name, and
/// that the SSE framing survives the proxy.
void main() {
  late HttpServer upstream;
  late EngineServer engine;
  late HttpClient client;

  String capturedBody = '';
  Map<String, String> capturedHeaders = <String, String>{};

  setUp(() async {
    capturedBody = '';
    capturedHeaders = <String, String>{};

    upstream = await HttpServer.bind('127.0.0.1', 0);
    upstream.listen((HttpRequest request) async {
      capturedBody = await utf8.decodeStream(request);
      capturedHeaders = <String, String>{
        for (final String name in <String>[
          'user-agent',
          'x-opencode-session',
          'x-opencode-session-id',
          'x-opencode-project',
        ])
          name: request.headers.value(name) ?? '',
      };
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType('text', 'event-stream');
      // `read_pi` is the wire alias the engine must hand back as `read`.
      request.response
        ..write(
          'data: {"choices":[{"delta":{"content":"Reading.","tool_calls":'
          '[{"index":0,"id":"c1","function":{"name":"read_pi","arguments":"{}"}}]}}]}\n\n',
        )
        ..write('data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}\n\n')
        ..write('data: [DONE]\n\n');
      await request.response.close();
    });

    engine = EngineServer(
      apiKey: 'test-key',
      catalog: const EngineCatalog(
        models: <CatalogModel>[
          CatalogModel(
            id: 'free-model',
            name: 'Free model',
            contextWindow: 128000,
            maxTokens: 32000,
            reasoning: false,
          ),
        ],
      ),
      workingDirectory: '/data/engine',
      upstreamChatUrl: 'http://127.0.0.1:${upstream.port}/v1/chat/completions',
    );
    await engine.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await engine.stop();
    await upstream.close(force: true);
  });

  Future<HttpClientResponse> post(
    Map<String, dynamic> body, {
    String? key,
  }) async {
    final HttpClientRequest request = await client.postUrl(
      Uri.parse('http://127.0.0.1:${engine.port}/v1/chat/completions'),
    );
    if (key != null) {
      request.headers.set('authorization', 'Bearer $key');
    }
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
    return request.close();
  }

  test('health is public and reports the engine', () async {
    final HttpClientRequest request = await client.getUrl(
      Uri.parse('http://127.0.0.1:${engine.port}/health'),
    );
    final HttpClientResponse response = await request.close();
    final Map<String, dynamic> json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, dynamic>;

    expect(response.statusCode, 200);
    expect(json['status'], 'ok');
    expect(json['engine'], 'built-in');
  });

  test('models requires the key and lists auto', () async {
    final HttpClientRequest denied = await client.getUrl(
      Uri.parse('http://127.0.0.1:${engine.port}/v1/models'),
    );
    final HttpClientResponse deniedResponse = await denied.close();
    expect(deniedResponse.statusCode, 401);
    await utf8.decodeStream(deniedResponse);

    final HttpClientRequest allowed = await client.getUrl(
      Uri.parse('http://127.0.0.1:${engine.port}/v1/models'),
    );
    allowed.headers.set('authorization', 'Bearer test-key');
    final HttpClientResponse response = await allowed.close();
    final Map<String, dynamic> json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, dynamic>;

    expect(response.statusCode, 200);
    final List<dynamic> data = json['data'] as List<dynamic>;
    expect(
      data.map((Object? entry) => (entry as Map)['id']),
      containsAll(<String>['free-model', 'auto']),
    );
  });

  test('streaming restores the caller tool name and fingerprints the request',
      () async {
    final HttpClientResponse response = await post(
      <String, dynamic>{
        'model': 'free-model',
        'stream': true,
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'read the file'},
        ],
        'tools': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'function',
            'function': <String, dynamic>{'name': 'read'},
          },
        ],
      },
      key: 'test-key',
    );

    expect(response.statusCode, 200);
    final String streamed = await utf8.decodeStream(response);

    // The client must never see the wire alias.
    expect(streamed, contains('"name":"read"'));
    expect(streamed, isNot(contains('read_pi')));
    expect(streamed, contains('[DONE]'));

    final Map<String, dynamic> forwarded =
        jsonDecode(capturedBody) as Map<String, dynamic>;
    expect(forwarded['stream'], isTrue);
    // Upstream sees the alias plus the injected exact schemas.
    expect(capturedBody, contains('read_pi'));
    expect(capturedBody, contains('"shell"'));
    // The env block is part of the fingerprint.
    expect(capturedBody, contains('<env>'));
    expect(capturedBody, isNot(contains('model_fallback')));
    // Session headers must agree, and the UA must parse.
    expect(capturedHeaders['x-opencode-session'],
        capturedHeaders['x-opencode-session-id']);
    expect(
      RegExp(r'^opencode\/(?:dev\/)?[\w.-]+\/opencode$')
          .hasMatch(capturedHeaders['user-agent'] ?? ''),
      isTrue,
      reason: capturedHeaders['user-agent'],
    );
    expect(capturedHeaders['x-opencode-project'], hasLength(40));
  });

  test('a non-streamed request is aggregated from the stream', () async {
    final HttpClientResponse response = await post(
      <String, dynamic>{
        'model': 'free-model',
        'stream': false,
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
        // Declared so the engine aliases it upstream and the assertion below
        // proves the aggregated path restores it: without the tool there is no
        // alias map, and `read_pi` would legitimately come back untouched.
        'tools': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'function',
            'function': <String, dynamic>{'name': 'read'},
          },
        ],
      },
      key: 'test-key',
    );

    expect(response.statusCode, 200);
    final Map<String, dynamic> json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, dynamic>;

    expect(json['object'], 'chat.completion');
    final Map<String, dynamic> choice =
        (json['choices'] as List<dynamic>).first as Map<String, dynamic>;
    final Map<String, dynamic> message =
        (choice['message'] as Map).cast<String, dynamic>();
    expect(message['content'], 'Reading.');
    expect(choice['finish_reason'], 'tool_calls');
    final List<dynamic> calls = message['tool_calls'] as List<dynamic>;
    expect(((calls.first as Map)['function'] as Map)['name'], 'read');
  });

  test('an unknown endpoint answers with an OpenAI-shaped error', () async {
    final HttpClientRequest request = await client.getUrl(
      Uri.parse('http://127.0.0.1:${engine.port}/v1/nope'),
    );
    request.headers.set('authorization', 'Bearer test-key');
    final HttpClientResponse response = await request.close();
    final Map<String, dynamic> json =
        jsonDecode(await utf8.decodeStream(response)) as Map<String, dynamic>;

    expect(response.statusCode, 404);
    expect((json['error'] as Map)['message'], isA<String>());
  });
}
