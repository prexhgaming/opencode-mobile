import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/data/api/sse_decoder.dart';

void main() {
  group('SseDecoder', () {
    test('emits a payload only once its event is terminated', () {
      final SseDecoder decoder = SseDecoder();

      // A payload without the blank line is still an unfinished event: parsing
      // it early would fail on truncated JSON.
      expect(decoder.add('data: {"a":1}'), isEmpty);
      expect(decoder.add('\n\n'), <String>['{"a":1}']);
    });

    test('reassembles an event split across chunks', () {
      final SseDecoder decoder = SseDecoder();

      expect(decoder.add('data: {"choices":[{"del'), isEmpty);
      expect(decoder.add('ta":{"content":"hi"}}]}'), isEmpty);
      expect(
        decoder.add('\n\n'),
        <String>['{"choices":[{"delta":{"content":"hi"}}]}'],
      );
    });

    test('returns every event contained in one chunk', () {
      final SseDecoder decoder = SseDecoder();

      expect(
        decoder.add('data: one\n\ndata: two\n\n'),
        <String>['one', 'two'],
      );
    });

    test('tolerates CRLF line endings', () {
      final SseDecoder decoder = SseDecoder();

      expect(
        decoder.add('data: one\r\n\r\ndata: two\r\n\r\n'),
        <String>['one', 'two'],
      );
    });

    test('joins multi-line data with newlines', () {
      final SseDecoder decoder = SseDecoder();

      expect(decoder.add('data: line1\ndata: line2\n\n'), <String>['line1\nline2']);
    });

    test('ignores comments, event names and other fields', () {
      final SseDecoder decoder = SseDecoder();

      expect(decoder.add(': ping\n\nevent: message\nid: 7\n'), isEmpty);
      expect(decoder.add('data: [DONE]\n\n'), <String>['[DONE]']);
    });

    test('close flushes an unterminated final event', () {
      final SseDecoder decoder = SseDecoder();

      expect(decoder.add('data: {"final":true}'), isEmpty);
      expect(decoder.hasPendingEvent, isTrue);
      expect(decoder.close(), <String>['{"final":true}']);
      expect(decoder.close(), isEmpty);
    });

    test('an empty data line is not reported as a payload', () {
      final SseDecoder decoder = SseDecoder();

      expect(decoder.add('data:\n\n'), isEmpty);
    });
  });
}
