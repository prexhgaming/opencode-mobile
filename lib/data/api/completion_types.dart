import 'dart:convert';

import 'package:opencode/data/api/zyn_models.dart';

/// A tool call the model asked for, with its arguments reassembled.
class ToolCallRequest {
  const ToolCallRequest({
    required this.id,
    required this.name,
    required this.arguments,
    required this.rawArguments,
  });

  /// Provider-supplied call id, echoed back with the tool result.
  final String id;

  /// Tool name. zyn-api restores the name this app declared, even though the
  /// name is aliased while the request sits upstream.
  final String name;

  final Map<String, dynamic> arguments;

  /// The unparsed argument string, kept so a malformed payload can be reported
  /// back to the model instead of being silently dropped.
  final String rawArguments;

  static ToolCallRequest? parse({
    required String id,
    required String name,
    required String rawArguments,
  }) {
    if (name.isEmpty) {
      return null;
    }
    Map<String, dynamic> arguments = const <String, dynamic>{};
    if (rawArguments.trim().isNotEmpty) {
      try {
        final Object? decoded = jsonDecode(rawArguments);
        if (decoded is Map<String, dynamic>) {
          arguments = decoded;
        }
      } on FormatException {
        // Leave the arguments empty; `rawArguments` still carries the payload so
        // the executor can tell the model its arguments were unreadable.
      }
    }
    return ToolCallRequest(
      id: id.isEmpty ? 'call_${DateTime.now().microsecondsSinceEpoch}' : id,
      name: name,
      arguments: arguments,
      rawArguments: rawArguments,
    );
  }
}

/// Reassembles `delta.tool_calls` fragments into complete calls.
///
/// The stream sends each call as an index plus *fragments* of its name and
/// arguments, so a call is only usable once the stream ends. zyn-api forwards
/// those deltas untouched (it only rewrites names), which is why the assembly
/// has to happen on this side.
class ToolCallAccumulator {
  final Map<int, _PartialCall> _partials = <int, _PartialCall>{};

  bool get isEmpty => _partials.isEmpty;

  /// Merges one `delta.tool_calls` array.
  void merge(Object? deltas) {
    if (deltas is! List<dynamic>) {
      return;
    }
    for (final Object? entry in deltas) {
      if (entry is! Map<String, dynamic>) {
        continue;
      }
      // Concurrent calls are distinguished by index; a provider that omits it
      // (only one call in flight) falls back to position 0.
      final Object? rawIndex = entry['index'];
      final int index = rawIndex is int ? rawIndex : 0;
      final _PartialCall partial = _partials.putIfAbsent(index, _PartialCall.new);

      final Object? id = entry['id'];
      if (id is String && id.isNotEmpty) {
        partial.id = id;
      }
      final Object? function = entry['function'];
      if (function is Map<String, dynamic>) {
        final Object? name = function['name'];
        if (name is String && name.isNotEmpty) {
          partial.name.write(name);
        }
        final Object? arguments = function['arguments'];
        if (arguments is String && arguments.isNotEmpty) {
          partial.arguments.write(arguments);
        }
      }
    }
  }

  /// Returns the complete calls, dropping any that never received a name.
  List<ToolCallRequest> build() {
    final List<int> indexes = _partials.keys.toList()..sort();
    final List<ToolCallRequest> calls = <ToolCallRequest>[];
    for (final int index in indexes) {
      final _PartialCall partial = _partials[index]!;
      final ToolCallRequest? call = ToolCallRequest.parse(
        id: partial.id,
        name: partial.name.toString().trim(),
        rawArguments: partial.arguments.toString(),
      );
      if (call != null) {
        calls.add(call);
      }
    }
    return calls;
  }

  void clear() => _partials.clear();
}

class _PartialCall {
  String id = '';
  final StringBuffer name = StringBuffer();
  final StringBuffer arguments = StringBuffer();
}

/// One streamed piece of an assistant turn.
///
/// Text and reasoning arrive as many chunks; [toolCalls] is only filled on the
/// terminal chunk, because a call is unusable until its fragments are complete.
class ChatChunk {
  const ChatChunk({
    this.content,
    this.reasoning,
    this.toolCalls = const <ToolCallRequest>[],
    this.finishReason,
    this.usage,
    this.done = false,
  });

  final String? content;
  final String? reasoning;
  final List<ToolCallRequest> toolCalls;
  final String? finishReason;
  final ZynUsage? usage;

  /// True for the synthetic final chunk a stream ends with.
  final bool done;

  bool get hasText => (content?.isNotEmpty ?? false) || (reasoning?.isNotEmpty ?? false);
}

/// A complete, non-streamed assistant turn.
class ChatCompletion {
  const ChatCompletion({
    this.id = '',
    this.model = '',
    this.content = '',
    this.reasoning = '',
    this.toolCalls = const <ToolCallRequest>[],
    this.finishReason = 'stop',
    this.usage,
  });

  final String id;
  final String model;
  final String content;
  final String reasoning;
  final List<ToolCallRequest> toolCalls;
  final String finishReason;
  final ZynUsage? usage;

  bool get wantsTools => toolCalls.isNotEmpty;

  factory ChatCompletion.fromJson(Map<String, dynamic> json) {
    final List<dynamic> choices =
        json['choices'] is List<dynamic> ? json['choices'] as List<dynamic> : const <dynamic>[];
    String content = '';
    String reasoning = '';
    String finishReason = 'stop';
    final List<ToolCallRequest> calls = <ToolCallRequest>[];

    if (choices.isNotEmpty && choices.first is Map<String, dynamic>) {
      final Map<String, dynamic> choice = choices.first as Map<String, dynamic>;
      finishReason = choice['finish_reason'] is String
          ? choice['finish_reason'] as String
          : 'stop';
      final Object? message = choice['message'];
      if (message is Map<String, dynamic>) {
        if (message['content'] is String) {
          content = message['content'] as String;
        }
        final Object? reasoningValue =
            message['reasoning_content'] ?? message['reasoning'];
        if (reasoningValue is String) {
          reasoning = reasoningValue;
        }
        final Object? rawCalls = message['tool_calls'];
        if (rawCalls is List<dynamic>) {
          for (final Object? entry in rawCalls) {
            if (entry is! Map<String, dynamic>) {
              continue;
            }
            final Object? function = entry['function'];
            final Map<String, dynamic> fn =
                function is Map<String, dynamic> ? function : const <String, dynamic>{};
            final ToolCallRequest? call = ToolCallRequest.parse(
              id: entry['id'] is String ? entry['id'] as String : '',
              name: fn['name'] is String ? fn['name'] as String : '',
              rawArguments: fn['arguments'] is String ? fn['arguments'] as String : '',
            );
            if (call != null) {
              calls.add(call);
            }
          }
        }
      }
    }

    return ChatCompletion(
      id: json['id'] is String ? json['id'] as String : '',
      model: json['model'] is String ? json['model'] as String : '',
      content: content,
      reasoning: reasoning,
      toolCalls: calls,
      finishReason: calls.isNotEmpty && finishReason == 'stop' ? 'tool_calls' : finishReason,
      usage: ZynUsage.fromJson(json['usage']),
    );
  }
}
