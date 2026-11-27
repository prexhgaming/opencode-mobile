/// Incremental Server-Sent-Events decoder for the zyn-api completion stream.
///
/// The engine answers with SSE (`data: {...}` lines, each event terminated by a
/// blank line), but HTTP chunks do not respect line boundaries: a single JSON
/// object routinely arrives split across two reads, and two objects can share
/// one. This decoder therefore keeps a partial line and a partial data buffer
/// between calls, and only ever hands back payloads whose event has been
/// terminated — parsing a half-received object would fail at random.
///
/// It is deliberately free of I/O so it can be unit-tested with exact chunk
/// boundaries.
class SseDecoder {
  /// Bytes of the line currently being received (may be incomplete).
  final StringBuffer _pendingLine = StringBuffer();

  /// `data:` values of the event currently being received.
  final List<String> _dataLines = <String>[];

  /// True while data is buffered that [close] would still hand back: either an
  /// event that started but was never terminated, or a final line still waiting
  /// for its newline.
  bool get hasPendingEvent => _dataLines.isNotEmpty || _pendingLine.isNotEmpty;

  /// Feeds decoded text and returns every payload completed by it.
  ///
  /// Payloads are the event's data joined with `\n`, exactly as the SSE spec
  /// requires for multi-line data; `[DONE]` is returned as-is for the caller to
  /// interpret.
  List<String> add(String chunk) {
    if (chunk.isEmpty) {
      return const <String>[];
    }
    _pendingLine.write(chunk);
    final String text = _pendingLine.toString();
    final List<String> lines = text.split('\n');
    // Everything after the last newline is either an unfinished line or the
    // empty tail left by a trailing newline: either way it must wait.
    final String remainder = lines.removeLast();
    _pendingLine
      ..clear()
      ..write(remainder);

    final List<String> payloads = <String>[];
    for (final String line in lines) {
      _consumeLine(line, payloads);
    }
    return payloads;
  }

  /// Flushes a stream that ended without a final blank line.
  ///
  /// Providers are not consistent about terminating the last event, so the
  /// caller must still get it.
  List<String> close() {
    final List<String> payloads = <String>[];
    final String remainder = _pendingLine.toString();
    _pendingLine.clear();
    if (remainder.isNotEmpty) {
      _consumeLine(remainder, payloads);
    }
    _flush(payloads);
    return payloads;
  }

  void _consumeLine(String rawLine, List<String> payloads) {
    // Tolerate CRLF: the trailing \r is part of the line terminator, not data.
    final String line =
        rawLine.endsWith('\r') ? rawLine.substring(0, rawLine.length - 1) : rawLine;

    if (line.isEmpty) {
      _flush(payloads);
      return;
    }
    // A line starting with ':' is a comment (used as a keep-alive).
    if (line.startsWith(':')) {
      return;
    }
    final int colon = line.indexOf(':');
    final String field = colon == -1 ? line : line.substring(0, colon);
    if (field != 'data') {
      // `event:`, `id:`, `retry:` and anything unknown are not needed here.
      return;
    }
    String value = colon == -1 ? '' : line.substring(colon + 1);
    // A single leading space after the colon is part of the framing.
    if (value.startsWith(' ')) {
      value = value.substring(1);
    }
    _dataLines.add(value);
  }

  void _flush(List<String> payloads) {
    if (_dataLines.isEmpty) {
      return;
    }
    final String payload = _dataLines.length == 1 ? _dataLines.first : _dataLines.join('\n');
    _dataLines.clear();
    if (payload.isNotEmpty) {
      payloads.add(payload);
    }
  }
}
