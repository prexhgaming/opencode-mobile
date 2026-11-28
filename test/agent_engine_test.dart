import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:opencode/data/api/zyn_client.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/services/agent_engine.dart';

/// One SSE event, framed the way zyn-api frames it.
String _chunk(
  Map<String, dynamic> delta, {
  String? finish,
  Map<String, dynamic>? usage,
}) {
  final Map<String, dynamic> body = <String, dynamic>{
    'choices': <Map<String, dynamic>>[
      <String, dynamic>{
        'delta': delta,
        if (finish != null) 'finish_reason': finish,
      },
    ],
    if (usage != null) 'usage': usage,
  };
  return 'data: ${jsonEncode(body)}\n\n';
}

http.StreamedResponse _sse(List<String> events, {int status = 200}) =>
    http.StreamedResponse(
      Stream<List<int>>.fromIterable(
        events.map((String event) => utf8.encode(event)),
      ),
      status,
      headers: <String, String>{'content-type': 'text/event-stream'},
    );

void main() {
  late Directory root;
  late ProjectSandbox sandbox;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('opencode_engine_test');
    sandbox = ProjectSandbox.forProject(
      workspacesRoot: root.path,
      projectId: 'demo',
    );
    await sandbox.ensure();
  });

  tearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  /// An engine whose every request is answered by [handler].
  AgentEngine engineFor(
    Future<http.StreamedResponse> Function(
      http.BaseRequest request,
      http.ByteStream body,
    ) handler,
  ) {
    return AgentEngine(
      sandbox: sandbox,
      projectName: 'Demo',
      // A fresh client per request: the client is closed when a stream ends.
      clientFactory: () => ZynClient(
        baseUrl: 'http://127.0.0.1:18080/v1',
        apiKey: 'sk-local-test',
        clientFactory: () => MockClient.streaming(handler),
      ),
    );
  }

  test('streams a reply into one assistant turn and closes the run', () async {
    final AgentEngine engine = engineFor(
      (http.BaseRequest request, http.ByteStream body) async {
        expect(request.url.path, '/v1/chat/completions');
        expect(request.headers['authorization'], 'Bearer sk-local-test');
        return _sse(<String>[
          _chunk(<String, dynamic>{'content': 'Hel'}),
          _chunk(<String, dynamic>{'content': 'lo'}),
          _chunk(
            <String, dynamic>{},
            finish: 'stop',
            usage: <String, dynamic>{'total_tokens': 42},
          ),
          'data: [DONE]\n\n',
        ]);
      },
    );
    addTearDown(engine.dispose);

    await engine.send('say hello');

    final List<AgentEventKind> kinds = engine.events
        .map((AgentEvent event) => event.kind)
        .toList(growable: false);
    expect(kinds.first, AgentEventKind.user);
    expect(kinds.last, AgentEventKind.completed);

    // Exactly one bubble: the live row must be completed, not duplicated.
    final List<AgentEvent> replies = engine.events
        .where((AgentEvent event) => event.kind == AgentEventKind.assistant)
        .toList(growable: false);
    expect(replies, hasLength(1));
    expect(replies.single.text, 'Hello');
    expect(replies.single.status, AgentEventStatus.success);

    expect(engine.isRunning, isFalse);
    expect(engine.totalTokens, greaterThanOrEqualTo(42));
  });

  test('executes a tool call, then sends its result back', () async {
    int requests = 0;
    final AgentEngine engine = engineFor(
      (http.BaseRequest request, http.ByteStream body) async {
        requests++;
        final Map<String, dynamic> payload =
            jsonDecode(utf8.decode(await body.toBytes())) as Map<String, dynamic>;

        if (requests == 1) {
          // The tools must be declared, or the engine cannot call any.
          expect(payload['tools'], isA<List<dynamic>>());
          expect(payload['stream'], isTrue);
          return _sse(<String>[
            _chunk(<String, dynamic>{
              'tool_calls': <Map<String, dynamic>>[
                <String, dynamic>{
                  'index': 0,
                  'id': 'call_1',
                  'function': <String, dynamic>{
                    'name': 'write',
                    'arguments': jsonEncode(<String, String>{
                      'path': 'notes.md',
                      'content': 'hello from the agent',
                    }),
                  },
                },
              ],
            }),
            _chunk(<String, dynamic>{}, finish: 'tool_calls'),
            'data: [DONE]\n\n',
          ]);
        }

        // Second request: the transcript must carry the tool result, paired to
        // the call id the model used.
        final List<dynamic> messages = payload['messages'] as List<dynamic>;
        final Map<String, dynamic> toolMessage = messages
            .whereType<Map<String, dynamic>>()
            .firstWhere((Map<String, dynamic> message) => message['role'] == 'tool');
        expect(toolMessage['tool_call_id'], 'call_1');
        expect(toolMessage['content'], contains('notes.md'));

        final Map<String, dynamic> assistant = messages
            .whereType<Map<String, dynamic>>()
            .firstWhere((Map<String, dynamic> message) =>
                message['role'] == 'assistant' && message['tool_calls'] != null);
        expect((assistant['tool_calls'] as List<dynamic>).single['id'], 'call_1');

        return _sse(<String>[
          _chunk(<String, dynamic>{'content': 'Done.'}),
          _chunk(<String, dynamic>{}, finish: 'stop'),
          'data: [DONE]\n\n',
        ]);
      },
    );
    addTearDown(engine.dispose);

    await engine.send('write a note');

    // The tool really ran against the sandbox.
    final File written = File('${sandbox.filesPath}/notes.md');
    expect(await written.exists(), isTrue);
    expect(await written.readAsString(), 'hello from the agent');

    final AgentEvent tool = engine.events
        .firstWhere((AgentEvent event) => event.kind == AgentEventKind.tool);
    expect(tool.toolName, 'write');
    expect(tool.toolTarget, 'notes.md');
    expect(tool.status, AgentEventStatus.success);
    expect(tool.detail, contains('hello from the agent'));

    // Two steps: the tool turn, then the final answer. The completed event
    // snapshots the count; the live counter is reset once the turn is idle.
    expect(engine.events.last.steps, 2);
    expect(engine.stepCount, 0);
    expect(requests, 2);
    expect(
      engine.events
          .where((AgentEvent event) => event.kind == AgentEventKind.assistant)
          .length,
      2,
    );
    expect(engine.events.last.kind, AgentEventKind.completed);
  });

  test('reports a bad API key as an actionable error', () async {
    final AgentEngine engine = engineFor(
      (http.BaseRequest request, http.ByteStream body) async => http.StreamedResponse(
        Stream<List<int>>.value(
          utf8.encode(
            jsonEncode(<String, dynamic>{
              'error': <String, dynamic>{
                'message': 'Invalid or missing API key.',
                'type': 'authentication_error',
                'code': 'invalid_api_key',
              },
            }),
          ),
        ),
        401,
        headers: <String, String>{'content-type': 'application/json'},
      ),
    );
    addTearDown(engine.dispose);

    await engine.send('hello');

    final AgentEvent error = engine.events.last;
    expect(error.kind, AgentEventKind.error);
    expect(error.text, contains('API key'));
    expect(engine.lastError, contains('API key'));
    expect(engine.isRunning, isFalse);
    // A failure produced by this session is live, not history.
    expect(error.historical, isFalse);
  });

  test('stop() ends the run without leaving it stuck running', () async {
    final AgentEngine engine = engineFor(
      (http.BaseRequest request, http.ByteStream body) async {
        // Deliberately never closed: an agent turn that is still streaming is
        // exactly the state the Stop button has to interrupt.
        final StreamController<List<int>> controller =
            StreamController<List<int>>();
        controller.add(utf8.encode(_chunk(<String, dynamic>{'content': 'streaming…'})));
        return http.StreamedResponse(
          controller.stream,
          200,
          headers: <String, String>{'content-type': 'text/event-stream'},
        );
      },
    );
    addTearDown(engine.dispose);

    final Future<void> run = engine.send('go');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.isRunning, isTrue);

    await engine.stop();
    await run.timeout(const Duration(seconds: 5));

    expect(engine.isRunning, isFalse);
    expect(engine.events.last.kind, AgentEventKind.completed);
    expect(engine.events.last.text, 'Stopped');
  });

  test('a restored transcript reports a past failure as history', () async {
    // Exactly what history.json holds after a turn failed: the error was saved
    // with the rest of the transcript.
    final AgentEvent saved = AgentEvent.fromJson(<String, dynamic>{
      'id': 'saved-1',
      'kind': AgentEventKind.error.name,
      'createdAt': DateTime.now().toIso8601String(),
      'text': 'The engine is unreachable.',
      'detail': 'ZynApiException(503)',
      'status': AgentEventStatus.failed.name,
    });

    final AgentEngine engine = AgentEngine(
      sandbox: sandbox,
      projectName: 'Demo',
      clientFactory: () => ZynClient(
        baseUrl: 'http://127.0.0.1:18080/v1',
        apiKey: 'sk-local-test',
      ),
      restored: <AgentEvent>[saved],
    );
    addTearDown(engine.dispose);

    // The row stays in the transcript — dropping it would lose information —
    // but it is flagged so the UI can stop presenting it as a new failure.
    expect(engine.events, hasLength(1));
    expect(engine.events.single.kind, AgentEventKind.error);
    expect(engine.events.single.text, 'The engine is unreachable.');
    expect(engine.events.single.historical, isTrue);
    expect(engine.isRunning, isFalse);
    expect(engine.stepCount, 0);
  });

  test('an idle engine forgets the step count of the finished turn', () async {
    final AgentEngine engine = engineFor(
      (http.BaseRequest request, http.ByteStream body) async => _sse(<String>[
        _chunk(<String, dynamic>{'content': 'done'}),
        'data: [DONE]\n\n',
      ]),
    );
    addTearDown(engine.dispose);

    await engine.send('go');

    // The transcript keeps the real count in its summary row; the live counter
    // must not survive the turn, or the status strip would never go away.
    expect(engine.isRunning, isFalse);
    expect(engine.stepCount, 0);
    expect(engine.events.last.steps, greaterThan(0));
  });
}
