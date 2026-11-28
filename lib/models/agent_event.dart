import 'package:opencode/data/api/completion_types.dart';

/// The kind of activity a tool performs, used for icons and wording.
enum ToolKind { read, write, edit, list, search, terminal, network, plan, unknown }

/// What a timeline entry represents.
enum AgentEventKind {
  /// A prompt the user typed.
  user,

  /// Text produced by the assistant.
  assistant,

  /// A summary of the model's reasoning, collapsed by default.
  reasoning,

  /// A tool call, with its target, timing and outcome.
  tool,

  /// A plan awaiting the user's decision.
  plan,

  /// End-of-turn summary shown above the composer.
  completed,

  /// A failure worth reading: a connection problem, a quota, a bad key.
  error,
}

/// Lifecycle of a timeline entry that is not plain text.
enum AgentEventStatus { running, success, failed, waiting }

/// One entry in the agent timeline.
///
/// This is the transcript's single vocabulary: the engine appends entries while
/// it streams, the UI renders them, and the whole list is what gets persisted
/// per project. Keeping one type (rather than a hierarchy of subclasses) means
/// restoring a conversation needs no type registry.
class AgentEvent {
  const AgentEvent({
    required this.id,
    required this.kind,
    required this.createdAt,
    this.text = '',
    this.detail,
    this.reasoning = '',
    this.toolCalls = const <ToolCallRequest>[],
    this.toolName,
    this.toolCallId,
    this.toolTarget,
    this.toolVerb = '',
    this.toolKind = ToolKind.unknown,
    this.status = AgentEventStatus.success,
    this.elapsedMs = 0,
    this.addedLines = 0,
    this.removedLines = 0,
    this.planSteps = const <String>[],
    this.steps = 0,
    this.totalTokens = 0,
    this.contextTokens = 0,
    this.historical = false,
  });

  final String id;
  final AgentEventKind kind;
  final DateTime createdAt;

  /// Message body, plan title, or error text depending on [kind].
  final String text;

  /// Body revealed when a row is expanded (command output, diff, file preview).
  final String? detail;

  /// Reasoning summary text, for [AgentEventKind.reasoning].
  final String reasoning;

  /// The calls an [AgentEventKind.assistant] entry requested. Echoing these
  /// back to the engine is what pairs a `role: tool` message with its call.
  final List<ToolCallRequest> toolCalls;

  final String? toolName;
  final String? toolCallId;

  /// File path or command the row is about.
  final String? toolTarget;

  /// Present-tense verb for the row ("Edited", "Ran").
  final String toolVerb;

  final ToolKind toolKind;
  final AgentEventStatus status;

  /// Wall-clock duration of the tool call, or of the thinking block.
  final int elapsedMs;

  final int addedLines;
  final int removedLines;

  /// Steps of a proposed plan, for [AgentEventKind.plan].
  final List<String> planSteps;

  /// Number of agent steps taken, for [AgentEventKind.completed].
  final int steps;

  /// Tokens reported by the engine on the final chunk.
  final int totalTokens;

  /// Context window of the active model, for the "used / limit" readout.
  final int contextTokens;

  /// True when this entry came back from saved history instead of being produced
  /// by the running session. A failure from a previous session is history, not
  /// news: reopening a chat must not present it as if it had just happened.
  final bool historical;

  bool get isRunning => status == AgentEventStatus.running;

  /// `Edited src/main.dart` / `Ran npm test`.
  String get toolLabel {
    final String target = toolTarget ?? toolName ?? 'tool';
    return toolVerb.isEmpty ? target : '$toolVerb $target';
  }

  AgentEvent copyWith({
    String? text,
    String? detail,
    String? reasoning,
    List<ToolCallRequest>? toolCalls,
    String? toolTarget,
    String? toolVerb,
    ToolKind? toolKind,
    AgentEventStatus? status,
    int? elapsedMs,
    int? addedLines,
    int? removedLines,
    List<String>? planSteps,
    int? steps,
    int? totalTokens,
    int? contextTokens,
    bool? historical,
  }) =>
      AgentEvent(
        id: id,
        kind: kind,
        createdAt: createdAt,
        text: text ?? this.text,
        detail: detail ?? this.detail,
        reasoning: reasoning ?? this.reasoning,
        toolCalls: toolCalls ?? this.toolCalls,
        toolName: toolName,
        toolCallId: toolCallId,
        toolTarget: toolTarget ?? this.toolTarget,
        toolVerb: toolVerb ?? this.toolVerb,
        toolKind: toolKind ?? this.toolKind,
        status: status ?? this.status,
        elapsedMs: elapsedMs ?? this.elapsedMs,
        addedLines: addedLines ?? this.addedLines,
        removedLines: removedLines ?? this.removedLines,
        planSteps: planSteps ?? this.planSteps,
        steps: steps ?? this.steps,
        totalTokens: totalTokens ?? this.totalTokens,
        contextTokens: contextTokens ?? this.contextTokens,
        historical: historical ?? this.historical,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.name,
        'createdAt': createdAt.toIso8601String(),
        'text': text,
        if (detail != null) 'detail': detail,
        if (reasoning.isNotEmpty) 'reasoning': reasoning,
        if (toolCalls.isNotEmpty)
          'toolCalls': toolCalls
              .map((ToolCallRequest call) => <String, dynamic>{
                    'id': call.id,
                    'name': call.name,
                    'arguments': call.rawArguments,
                  })
              .toList(growable: false),
        if (toolName != null) 'toolName': toolName,
        if (toolCallId != null) 'toolCallId': toolCallId,
        if (toolTarget != null) 'toolTarget': toolTarget,
        if (toolVerb.isNotEmpty) 'toolVerb': toolVerb,
        'toolKind': toolKind.name,
        'status': status.name,
        'elapsedMs': elapsedMs,
        'addedLines': addedLines,
        'removedLines': removedLines,
        if (planSteps.isNotEmpty) 'planSteps': planSteps,
        'steps': steps,
        'totalTokens': totalTokens,
        'contextTokens': contextTokens,
        if (historical) 'historical': true,
      };

  factory AgentEvent.fromJson(Map<String, dynamic> json) {
    final List<ToolCallRequest> calls = <ToolCallRequest>[];
    final Object? rawCalls = json['toolCalls'];
    if (rawCalls is List<dynamic>) {
      for (final Object? entry in rawCalls) {
        if (entry is! Map<String, dynamic>) {
          continue;
        }
        final ToolCallRequest? call = ToolCallRequest.parse(
          id: entry['id'] is String ? entry['id'] as String : '',
          name: entry['name'] is String ? entry['name'] as String : '',
          rawArguments: entry['arguments'] is String ? entry['arguments'] as String : '',
        );
        if (call != null) {
          calls.add(call);
        }
      }
    }

    final List<String> steps = <String>[];
    final Object? rawSteps = json['planSteps'];
    if (rawSteps is List<dynamic>) {
      for (final Object? step in rawSteps) {
        if (step is String && step.isNotEmpty) {
          steps.add(step);
        }
      }
    }

    return AgentEvent(
      id: json['id'] is String ? json['id'] as String : _newId(),
      kind: _enumByName(
        AgentEventKind.values,
        json['kind'],
        AgentEventKind.assistant,
      ),
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      text: json['text'] is String ? json['text'] as String : '',
      detail: json['detail'] is String ? json['detail'] as String : null,
      reasoning: json['reasoning'] is String ? json['reasoning'] as String : '',
      toolCalls: calls,
      toolName: json['toolName'] is String ? json['toolName'] as String : null,
      toolCallId: json['toolCallId'] is String ? json['toolCallId'] as String : null,
      toolTarget: json['toolTarget'] is String ? json['toolTarget'] as String : null,
      toolVerb: json['toolVerb'] is String ? json['toolVerb'] as String : '',
      toolKind: _enumByName(ToolKind.values, json['toolKind'], ToolKind.unknown),
      status: _enumByName(
        AgentEventStatus.values,
        json['status'],
        AgentEventStatus.success,
      ),
      elapsedMs: _intOf(json['elapsedMs']),
      addedLines: _intOf(json['addedLines']),
      removedLines: _intOf(json['removedLines']),
      planSteps: steps,
      steps: _intOf(json['steps']),
      totalTokens: _intOf(json['totalTokens']),
      contextTokens: _intOf(json['contextTokens']),
      historical: json['historical'] == true,
    );
  }

  /// A persisted entry keeps its id so restored lists stay stable and keys do
  /// not churn on rebuild.
  static String newId() => _newId();

  static String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';

  static int _sequence = 0;

  static int _intOf(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value) ?? 0;
    }
    return 0;
  }

  static T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
    if (name is! String) {
      return fallback;
    }
    for (final T value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return fallback;
  }
}
