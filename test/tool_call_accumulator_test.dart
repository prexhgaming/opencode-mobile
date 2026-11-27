import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/data/api/completion_types.dart';

void main() {
  group('ToolCallAccumulator', () {
    test('merges a name and arguments fragmented across chunks', () {
      final ToolCallAccumulator accumulator = ToolCallAccumulator();

      accumulator.merge(<Object?>[
        <String, dynamic>{
          'index': 0,
          'id': 'call_1',
          'function': <String, dynamic>{'name': 'read_', 'arguments': '{"pa'},
        },
      ]);
      accumulator.merge(<Object?>[
        <String, dynamic>{
          'index': 0,
          'function': <String, dynamic>{'name': 'file', 'arguments': 'th":"a.dart"}'},
        },
      ]);

      final List<ToolCallRequest> calls = accumulator.build();
      expect(calls, hasLength(1));
      expect(calls.single.id, 'call_1');
      expect(calls.single.name, 'read_file');
      expect(calls.single.arguments['path'], 'a.dart');
    });

    test('keeps concurrent calls apart by index', () {
      final ToolCallAccumulator accumulator = ToolCallAccumulator();

      accumulator.merge(<Object?>[
        <String, dynamic>{
          'index': 1,
          'id': 'call_b',
          'function': <String, dynamic>{'name': 'list_files', 'arguments': '{}'},
        },
        <String, dynamic>{
          'index': 0,
          'id': 'call_a',
          'function': <String, dynamic>{'name': 'read_file', 'arguments': '{"path":"x"}'},
        },
      ]);

      final List<ToolCallRequest> calls = accumulator.build();
      expect(calls.map((ToolCallRequest call) => call.id), <String>['call_a', 'call_b']);
    });

    test('drops calls that never received a name', () {
      final ToolCallAccumulator accumulator = ToolCallAccumulator();

      accumulator.merge(<Object?>[
        <String, dynamic>{
          'index': 0,
          'function': <String, dynamic>{'arguments': '{}'},
        },
      ]);

      expect(accumulator.isEmpty, isFalse);
      expect(accumulator.build(), isEmpty);
    });

    test('malformed arguments keep the raw payload and empty arguments', () {
      final ToolCallAccumulator accumulator = ToolCallAccumulator();

      accumulator.merge(<Object?>[
        <String, dynamic>{
          'index': 0,
          'function': <String, dynamic>{'name': 'write_file', 'arguments': '{"path":'},
        },
      ]);

      final ToolCallRequest call = accumulator.build().single;
      expect(call.arguments, isEmpty);
      expect(call.rawArguments, '{"path":');
    });

    test('a call without an id still gets a usable one', () {
      final ToolCallAccumulator accumulator = ToolCallAccumulator();

      accumulator.merge(<Object?>[
        <String, dynamic>{
          'index': 0,
          'function': <String, dynamic>{'name': 'list_files', 'arguments': '{}'},
        },
      ]);

      expect(accumulator.build().single.id, isNotEmpty);
    });
  });

  group('ChatCompletion', () {
    test('reads content, tool calls and usage from a non-streamed reply', () {
      final Map<String, dynamic> message = <String, dynamic>{
        'role': 'assistant',
        'content': 'Reading the file.',
        'tool_calls': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'c1',
            'type': 'function',
            'function': <String, dynamic>{
              'name': 'read_file',
              'arguments': '{"path":"lib/main.dart"}',
            },
          },
        ],
      };
      final Map<String, dynamic> json = <String, dynamic>{
        'id': 'chatcmpl-1',
        'model': 'auto',
        'choices': <Map<String, dynamic>>[
          <String, dynamic>{'message': message, 'finish_reason': 'stop'},
        ],
        'usage': <String, dynamic>{
          'prompt_tokens': 10,
          'completion_tokens': 5,
          'total_tokens': 15,
        },
      };

      final ChatCompletion completion = ChatCompletion.fromJson(json);
      expect(completion.content, 'Reading the file.');
      expect(completion.wantsTools, isTrue);
      expect(completion.toolCalls.single.name, 'read_file');
      // A reply that carries tool calls is a tool turn whatever the provider
      // labelled it.
      expect(completion.finishReason, 'tool_calls');
      expect(completion.usage?.totalTokens, 15);
    });

    test('survives a malformed body without throwing', () {
      final ChatCompletion completion = ChatCompletion.fromJson(<String, dynamic>{});
      expect(completion.content, isEmpty);
      expect(completion.toolCalls, isEmpty);
      expect(completion.finishReason, 'stop');
    });
  });
}
