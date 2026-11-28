import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/engine/opencode_fingerprint.dart';
import 'package:opencode/engine/opencode_ids.dart';
import 'package:opencode/engine/opencode_tools_alias.dart';

void main() {
  setUp(resetSessionsForTest);

  group('identifiers', () {
    test('session and request ids match the shape upstream accepts', () {
      final String session = generateSessionId();
      final String request = generateRequestId();

      expect(opencodeSessionRe.hasMatch(session), isTrue, reason: session);
      expect(opencodeRequestRe.hasMatch(request), isTrue, reason: request);
      expect(session.startsWith('ses_'), isTrue);
      expect(request.startsWith('msg_'), isTrue);
    });

    test('each caller keeps its own session', () {
      final String a = currentSession('key:a');
      final String b = currentSession('key:b');

      expect(a, isNot(b));
      // Same caller, same session: it carries prompt-cache affinity upstream.
      expect(currentSession('key:a'), a);
    });

    test('burning a session only affects the caller that hit the quota', () {
      final String a = currentSession('key:a');
      final String b = currentSession('key:b');

      final String burned = burnSession('key:a');

      expect(burned, isNot(a));
      expect(currentSession('key:a'), burned);
      expect(currentSession('key:b'), b);
    });
  });

  group('tool aliasing', () {
    test('a colliding name is aliased and restored', () {
      final Map<String, dynamic> body = <String, dynamic>{
        'model': 'auto',
        'tools': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'function',
            'function': <String, dynamic>{'name': 'read'},
          },
        ],
      };

      final OpencodeTransform transform = transformOpencodeBody(
        body,
        workingDirectory: '/data/workspace',
      );

      expect(transform.aliases['read_pi'], 'read');
      final List<dynamic> tools = transform.body['tools'] as List<dynamic>;
      final Map<String, dynamic> first = (tools.first as Map).cast<String, dynamic>();
      expect((first['function'] as Map)['name'], 'read_pi');

      final String restored =
          compileToolAliasRestorer(transform.aliases)('{"name":"read_pi"}');
      expect(restored, '{"name":"read"}');
    });

    test('the exact read and shell schemas are appended once', () {
      final Map<String, dynamic> body = <String, dynamic>{
        'model': 'auto',
        'tools': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'function',
            'function': <String, dynamic>{'name': 'glob'},
          },
        ],
      };

      transformOpencodeBody(body, workingDirectory: '/w');
      final List<dynamic> tools = body['tools'] as List<dynamic>;
      final List<String> names = tools
          .map((Object? tool) => toolNameOf(tool))
          .where((String name) => name.isNotEmpty)
          .toList(growable: false);

      expect(names, contains('read'));
      expect(names, contains('shell'));
      expect(names.where((String name) => name == 'read'), hasLength(1));
    });

    test('the restorer does not rewrite a longer identifier', () {
      final String Function(String) restore =
          compileToolAliasRestorer(<String, String>{'run_terminal_command': 'bash'});

      // The lookahead must stop a prefix match inside `run_terminal_command_2`,
      // or the agent would be handed a tool it never declared.
      expect(restore('run_terminal_command_2'), 'run_terminal_command_2');
      expect(restore('run_terminal_command'), 'bash');
      expect(restore('call run_terminal_command now'), 'call bash now');
    });

    test('tool_choice is rewritten to the wire alias', () {
      final Map<String, dynamic> body = <String, dynamic>{
        'model': 'auto',
        'tools': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'function',
            'function': <String, dynamic>{'name': 'write'},
          },
        ],
        'tool_choice': <String, dynamic>{
          'type': 'function',
          'function': <String, dynamic>{'name': 'write'},
        },
      };

      transformOpencodeBody(body, workingDirectory: '/w');

      final Map<String, dynamic> choice =
          (body['tool_choice'] as Map).cast<String, dynamic>();
      expect((choice['function'] as Map)['name'], 'write_pi');
    });
  });

  group('history repair', () {
    test('keeps a valid assistant/tool pair', () {
      final List<Map<String, dynamic>> out = sanitizeChatMessages(<dynamic>[
        <String, dynamic>{
          'role': 'assistant',
          'content': '',
          'tool_calls': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'c1', 'type': 'function'},
          ],
        },
        <String, dynamic>{'role': 'tool', 'tool_call_id': 'c1', 'content': 'ok'},
      ]);

      expect(out, hasLength(2));
      expect(out.first['tool_calls'], isNotNull);
    });

    test('strips orphaned tool_calls and their unanswered results', () {
      final List<Map<String, dynamic>> out = sanitizeChatMessages(<dynamic>[
        <String, dynamic>{
          'role': 'assistant',
          'content': 'thinking out loud',
          'tool_calls': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'c1', 'type': 'function'},
          ],
        },
        <String, dynamic>{'role': 'user', 'content': 'next'},
      ]);

      // Upstream rejects a tool_calls turn with no result, so the text survives
      // and the calls are dropped.
      expect(out.first['tool_calls'], isNull);
      expect(out.first['content'], 'thinking out loud');
      expect(out, hasLength(2));
    });

    test('drops a tool message that answers nothing', () {
      final List<Map<String, dynamic>> out = sanitizeChatMessages(<dynamic>[
        <String, dynamic>{'role': 'user', 'content': 'hi'},
        <String, dynamic>{'role': 'tool', 'tool_call_id': 'ghost', 'content': 'x'},
      ]);

      expect(out, hasLength(1));
      expect(out.single['role'], 'user');
    });
  });

  group('env fingerprint', () {
    test('is appended to the system prompt exactly once', () {
      final Map<String, dynamic> body = <String, dynamic>{
        'model': 'auto',
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{'role': 'system', 'content': 'You are Opencode.'},
        ],
      };

      transformOpencodeBody(body, workingDirectory: '/data/project');
      transformOpencodeBody(body, workingDirectory: '/data/project');

      final String content =
          ((body['messages'] as List<dynamic>).first as Map)['content'] as String;
      expect(content.startsWith('You are Opencode.'), isTrue);
      expect('<env>'.allMatches(content), hasLength(1));
      expect(content, contains('Working directory: /data/project'));
    });

    test('creates a system message when there is none', () {
      final Map<String, dynamic> body = <String, dynamic>{
        'model': 'auto',
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
      };

      transformOpencodeBody(body, workingDirectory: '/w');

      final Map<String, dynamic> first =
          (body['messages'] as List<dynamic>).first as Map<String, dynamic>;
      expect(first['role'], 'system');
      expect(first['content'], contains('<env>'));
    });
  });

  group('transform', () {
    test('forces streaming and never forwards the engine-only hint', () {
      final Map<String, dynamic> body = <String, dynamic>{
        'model': 'auto',
        'stream': false,
        'model_fallback': true,
        'messages': <Map<String, dynamic>>[
          <String, dynamic>{'role': 'user', 'content': 'hi'},
        ],
      };

      final OpencodeTransform transform =
          transformOpencodeBody(body, workingDirectory: '/w');

      expect(transform.body['stream'], isTrue);
      expect(transform.responsesPath, isFalse);
      expect(transform.aliases, isEmpty);
    });

    test('the UA is the shape upstream expects', () {
      expect(opencodeUaVersionRe.hasMatch(opencodeUserAgent), isTrue);
      expect(applyUserAgent('1.2.3'), isTrue);
      expect(opencodeUserAgent, 'opencode/1.2.3/opencode');
      expect(applyUserAgent('not a version'), isFalse);
    });

    test('every session header carries the same value', () {
      final Map<String, String> headers = opencodeHeaders();

      expect(headers['x-opencode-session'], headers['x-opencode-session-id']);
      expect(headers['x-opencode-session'], headers['x-session-affinity']);
      expect(headers['x-opencode-session'], headers['X-Session-Id']);
      expect(headers['Authorization'], 'Bearer public');
      expect(headers.containsKey('x-opencode-request'), isTrue);
      expect(headers['traceparent'], startsWith('00-'));
    });
  });
}
