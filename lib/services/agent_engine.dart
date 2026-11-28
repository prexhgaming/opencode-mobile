import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:opencode/data/api/completion_types.dart';
import 'package:opencode/data/api/zyn_api_exception.dart';
import 'package:opencode/data/api/zyn_client.dart';
import 'package:opencode/data/api/zyn_models.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/tools/agent_tool.dart';
import 'package:opencode/tools/tool_registry.dart';

/// What one streamed assistant step produced.
class _StepOutcome {
  const _StepOutcome({
    required this.text,
    required this.toolCalls,
    required this.usage,
    required this.cancelled,
    this.assistantEventId,
  });

  final String text;
  final List<ToolCallRequest> toolCalls;
  final ZynUsage? usage;

  /// The assistant row the stream already created, so the turn can be completed
  /// instead of appended a second time.
  final String? assistantEventId;

  /// True when the user pressed Stop while this step was streaming.
  final bool cancelled;
}

/// A tool call the engine is holding open until the user decides.
class _PendingApproval {
  _PendingApproval({
    required this.eventId,
    required this.call,
    required this.decision,
  });

  final String eventId;
  final ToolCallRequest call;
  final Completer<bool> decision;
}

/// Drives one conversation against the zyn-api engine.
///
/// The loop is: stream a reply → execute whatever tools the model asked for
/// against this project's sandbox → send the results back → repeat until the
/// model stops asking. Every step appends to an [AgentEvent] timeline, so the
/// UI renders exactly the list that gets persisted, and a restored session
/// replays into the same widgets.
///
/// Tool naming, provider quirks and OpenCode compatibility all stay inside
/// zyn-api; this class only speaks plain OpenAI chat-completions.
class AgentEngine extends ChangeNotifier {
  AgentEngine({
    required this.sandbox,
    required this.clientFactory,
    this.projectName = '',
    this.persist,
    this.maxSteps = 24,
    List<AgentEvent>? restored,
  })  : _registry = ToolRegistry(sandbox: sandbox),
        _events = _restore(restored) {
    _totalTokens = _tokensFromTimeline();
  }

  /// Replays a saved transcript, marking past failures as history.
  ///
  /// An error a previous session already reported must not come back as a live
  /// alert the moment the chat is reopened, so it stays in the transcript but is
  /// flagged [AgentEvent.historical] and rendered quietly.
  static List<AgentEvent> _restore(List<AgentEvent>? restored) {
    if (restored == null || restored.isEmpty) {
      return <AgentEvent>[];
    }
    return restored
        .map(
          (AgentEvent event) => event.kind == AgentEventKind.error
              ? event.copyWith(historical: true)
              : event,
        )
        .toList();
  }

  /// The only directory the agent can touch.
  final ProjectSandbox sandbox;

  /// Built per request, so changing the base URL or key in Settings applies to
  /// the next turn without recreating the engine.
  final ZynClient Function() clientFactory;

  final String projectName;

  /// Called with the full timeline after each turn.
  final Future<void> Function(List<AgentEvent> events)? persist;

  /// Upper bound on tool round-trips in one turn: a model that keeps calling
  /// tools would otherwise loop forever on a phone.
  final int maxSteps;

  final ToolRegistry _registry;
  final List<AgentEvent> _events;

  bool _isRunning = false;
  bool _stopRequested = false;
  bool _disposed = false;

  int _stepCount = 0;
  int _currentStep = 0;
  int _totalTokens = 0;
  int _contextLimit = 0;

  String _modelId = 'auto';
  String? _lastError;

  DateTime? _turnStartedAt;
  ChatStreamHandle? _activeHandle;
  _PendingApproval? _pendingApproval;

  /// Timeline, oldest first.
  List<AgentEvent> get events => List<AgentEvent>.unmodifiable(_events);

  bool get isRunning => _isRunning;

  bool get isAwaitingApproval => _pendingApproval != null;

  bool get isEmpty => _events.isEmpty;

  /// Steps taken in the current turn; 0 while the agent is idle.
  int get stepCount => _stepCount;

  /// Step currently streaming, or 0 when idle.
  int get currentStep => _currentStep;

  int get totalTokens => _totalTokens;

  /// Context window of the selected model, or 0 when the engine did not report
  /// one; the status bar only shows the ratio when it is known.
  int get contextLimit => _contextLimit;

  String get modelId => _modelId;

  String? get lastError => _lastError;

  int get toolCount => _registry.length;

  /// Whether the engine knows enough to send a request.
  bool get isConfigured => sandbox.rootPath.isNotEmpty;

  /// Seconds the current turn has been running, for the status bar.
  int get turnElapsedSeconds {
    final DateTime? started = _turnStartedAt;
    if (started == null || !_isRunning) {
      return 0;
    }
    return DateTime.now().difference(started).inSeconds;
  }

  /// Selects the model for the next request and remembers its context window.
  void setModel(ZynModel model) {
    if (_modelId == model.id && _contextLimit == (model.contextWindow ?? 0)) {
      return;
    }
    _modelId = model.id;
    _contextLimit = model.contextWindow ?? 0;
    _notify();
  }

  /// Sends a prompt and drives the loop to completion.
  Future<void> send(String prompt) async {
    final String text = prompt.trim();
    if (text.isEmpty || _isRunning || _disposed) {
      return;
    }

    _events.add(
      AgentEvent(
        id: AgentEvent.newId(),
        kind: AgentEventKind.user,
        createdAt: DateTime.now(),
        text: text,
      ),
    );
    _isRunning = true;
    _stopRequested = false;
    _lastError = null;
    _stepCount = 0;
    _currentStep = 0;
    _totalTokens = 0;
    _turnStartedAt = DateTime.now();
    _notify();

    try {
      await _runLoop();
    } on ZynApiException catch (error) {
      _appendError(error.friendlyMessage, detail: error.toString());
    } on Object catch (error) {
      _appendError('Unexpected failure: $error');
    } finally {
      _isRunning = false;
      _currentStep = 0;
      // Reset with the turn: a leftover count would keep the live status strip
      // on screen for the rest of the session, including after a failure.
      _stepCount = 0;
      _activeHandle = null;
      _notify();
      await _persist();
    }
  }

  /// Aborts the in-flight request; the timeline keeps whatever streamed so far.
  Future<void> stop() async {
    if (!_isRunning) {
      return;
    }
    _stopRequested = true;
    final ChatStreamHandle? handle = _activeHandle;
    _activeHandle = null;
    await handle?.cancel();
    _notify();
  }

  /// Resolves a suspended [AgentEventKind.plan] row.
  Future<void> resolvePlan(bool approved) async {
    final _PendingApproval? pending = _pendingApproval;
    if (pending == null) {
      return;
    }
    _pendingApproval = null;
    final bool rejected = !approved;
    _replace(
      pending.eventId,
      (AgentEvent event) => event.copyWith(
        status: rejected ? AgentEventStatus.failed : AgentEventStatus.success,
        toolVerb: rejected ? 'Rejected' : 'Approved',
      ),
    );
    if (!pending.decision.isCompleted) {
      pending.decision.complete(approved);
    }
    _notify();
  }

  /// Clears the transcript (the caller decides when to persist the empty list).
  Future<void> clear() async {
    if (_isRunning) {
      await stop();
    }
    _events.clear();
    _totalTokens = 0;
    _stepCount = 0;
    _lastError = null;
    _notify();
    await _persist();
  }

  @override
  void dispose() {
    _disposed = true;
    final ChatStreamHandle? handle = _activeHandle;
    _activeHandle = null;
    // Cancelling is best-effort here: the widget tree is already going away.
    unawaited(handle?.cancel() ?? Future<void>.value());
    super.dispose();
  }

  // ── The loop ─────────────────────────────────────────────────────────────

  Future<void> _runLoop() async {
    for (int step = 1; step <= maxSteps; step++) {
      _currentStep = step;
      _stepCount = step;
      _notify();

      final ChatStreamHandle handle = clientFactory().streamChat(
        model: _modelId,
        messages: _buildMessages(),
        tools: _registry.schemas,
      );
      _activeHandle = handle;

      final _StepOutcome outcome = await _consume(handle);
      _activeHandle = null;

      if (outcome.usage != null) {
        _totalTokens += outcome.usage!.totalTokens;
      }
      _totalTokens += _estimateTokens(outcome.text);

      if (outcome.cancelled) {
        _appendCompletion(stopLabel: 'Stopped');
        return;
      }

      final List<ToolCallRequest> calls = outcome.toolCalls;

      // Record the assistant turn first: the tool results that follow reference
      // its call ids, so the transcript has to contain the calls themselves.
      _appendAssistantTurn(
        text: outcome.text,
        calls: calls,
        liveEventId: outcome.assistantEventId,
      );

      if (calls.isEmpty) {
        _appendCompletion();
        return;
      }

      for (final ToolCallRequest call in calls) {
        await _executeTool(call);
      }
    }

    _appendCompletion(exhausted: true);
  }

  /// Streams one step, updating the timeline live.
  Future<_StepOutcome> _consume(ChatStreamHandle handle) async {
    final StringBuffer text = StringBuffer();
    final StringBuffer reasoning = StringBuffer();
    final Stopwatch thinking = Stopwatch();
    ZynUsage? usage;
    List<ToolCallRequest> calls = const <ToolCallRequest>[];
    String? assistantId;
    String? reasoningId;

    void finishThinking() {
      if (reasoningId == null || !thinking.isRunning) {
        return;
      }
      thinking.stop();
      _replace(
        reasoningId!,
        (AgentEvent event) => event.copyWith(
          status: AgentEventStatus.success,
          elapsedMs: thinking.elapsedMilliseconds,
        ),
      );
    }

    final Completer<void> done = Completer<void>();
    final StreamSubscription<ChatChunk> subscription =
        handle.chunks.listen(
      (ChatChunk chunk) {
        if (chunk.reasoning != null && chunk.reasoning!.isNotEmpty) {
          if (reasoningId == null) {
            thinking.start();
            reasoningId = _append(
              AgentEvent(
                id: AgentEvent.newId(),
                kind: AgentEventKind.reasoning,
                createdAt: DateTime.now(),
                status: AgentEventStatus.running,
              ),
            );
          }
          reasoning.write(chunk.reasoning);
          _replace(
            reasoningId!,
            (AgentEvent event) => event.copyWith(reasoning: reasoning.toString()),
          );
        }

        if (chunk.content != null && chunk.content!.isNotEmpty) {
          // Text starting means thinking is over for this step.
          finishThinking();
          if (assistantId == null) {
            assistantId = _append(
              AgentEvent(
                id: AgentEvent.newId(),
                kind: AgentEventKind.assistant,
                createdAt: DateTime.now(),
                status: AgentEventStatus.running,
              ),
            );
          }
          text.write(chunk.content);
          _replace(
            assistantId!,
            (AgentEvent event) => event.copyWith(text: text.toString()),
          );
        }

        // Tool calls arrive as fragments and are only complete on the terminal
        // chunk, which the client assembles.
        if (chunk.toolCalls.isNotEmpty) {
          calls = chunk.toolCalls;
        }
        if (chunk.usage != null) {
          usage = chunk.usage;
        }
        _notify();
      },
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) {
          done.completeError(error, stack);
        }
      },
      onDone: () {
        if (!done.isCompleted) {
          done.complete();
        }
      },
      cancelOnError: true,
    );

    try {
      await done.future;
    } finally {
      finishThinking();
      await subscription.cancel();
      if (assistantId != null) {
        _replace(
          assistantId!,
          (AgentEvent event) => event.copyWith(status: AgentEventStatus.success),
        );
      }
      _notify();
    }

    return _StepOutcome(
      text: text.toString(),
      toolCalls: calls,
      usage: usage,
      cancelled: _stopRequested,
      assistantEventId: assistantId,
    );
  }

  /// Runs one tool and records it, pausing for approval when the tool asks.
  Future<void> _executeTool(ToolCallRequest call) async {
    final AgentTool? tool = _registry.byName(call.name);
    final ToolKind kind = tool?.kind ?? ToolKind.unknown;
    final String eventId = _append(
      AgentEvent(
        id: AgentEvent.newId(),
        kind: call.name == 'present_plan' ? AgentEventKind.plan : AgentEventKind.tool,
        createdAt: DateTime.now(),
        toolName: call.name,
        toolCallId: call.id,
        toolTarget: _targetOf(call),
        toolVerb: tool?.presentParticiple ?? AgentTool.humanize(call.name),
        toolKind: kind,
        status: AgentEventStatus.running,
        planSteps: _planStepsOf(call),
      ),
    );
    _notify();

    final Stopwatch watch = Stopwatch()..start();
    ToolExecutionResult result;
    try {
      result = await _registry.execute(call);
    } on Object catch (error) {
      result = ToolExecutionResult.error('$call.name failed: $error');
    }
    watch.stop();

    if (result.awaitingApproval) {
      // The model asked for a decision: hold the loop open until the user
      // answers, then feed the verdict back as this call's result.
      final _PendingApproval pending = _PendingApproval(
        eventId: eventId,
        call: call,
        decision: Completer<bool>(),
      );
      _pendingApproval = pending;
      _replace(
        eventId,
        (AgentEvent event) => event.copyWith(
          status: AgentEventStatus.waiting,
          detail: result.output,
          elapsedMs: watch.elapsedMilliseconds,
        ),
      );
      _notify();

      final bool approved = await pending.decision.future;
      // The verdict is recorded even when the user stopped the run: the
      // transcript has to stay replayable as messages, and a tool call without
      // its result makes providers reject the next request.
      _replace(
        eventId,
        (AgentEvent event) => event.copyWith(
          text: approved
              ? 'The user approved the plan; continue with the steps.'
              : 'The user rejected the plan; ask what to change instead of proceeding.',
          status: approved ? AgentEventStatus.success : AgentEventStatus.failed,
          toolVerb: approved ? 'Approved' : 'Rejected',
        ),
      );
      return;
    }

    _replace(
      eventId,
      (AgentEvent event) => event.copyWith(
        text: result.output,
        detail: result.detail ?? result.output,
        status: result.isError ? AgentEventStatus.failed : AgentEventStatus.success,
        elapsedMs: watch.elapsedMilliseconds,
        addedLines: result.addedLines,
        removedLines: result.removedLines,
        toolVerb: _pastVerb(kind),
      ),
    );
    _notify();
  }

  // ── Message building ─────────────────────────────────────────────────────

  /// Rebuilds the request from the timeline.
  ///
  /// The transcript *is* the conversation: no separate message log exists, so a
  /// restored session continues exactly where it stopped.
  List<Map<String, dynamic>> _buildMessages() {
    final List<Map<String, dynamic>> messages = <Map<String, dynamic>>[
      <String, dynamic>{'role': 'system', 'content': _systemPrompt()},
    ];

    for (final AgentEvent event in _events) {
      switch (event.kind) {
        case AgentEventKind.user:
          messages.add(<String, dynamic>{'role': 'user', 'content': event.text});
        case AgentEventKind.assistant:
          messages.add(
            assistantToolCallMessage(content: event.text, calls: event.toolCalls),
          );
        case AgentEventKind.tool:
        case AgentEventKind.plan:
          final String? callId = event.toolCallId;
          if (callId != null) {
            messages.add(<String, dynamic>{
              'role': 'tool',
              'tool_call_id': callId,
              'content': event.text.isEmpty ? '(no output)' : event.text,
            });
          }
        case AgentEventKind.reasoning:
        case AgentEventKind.completed:
        case AgentEventKind.error:
          // Presentation only: never replayed to the model.
          break;
      }
    }

    return _withoutUnansweredToolCalls(messages);
  }

  /// Drops assistant turns whose tool calls never received a result.
  ///
  /// A run can stop (or the app can be killed) between a tool call and its
  /// result. Replaying such a turn makes providers reject the entire request
  /// ("tool_calls must be followed by tool messages"), so the transcript is
  /// trimmed down to what is replayable.
  static List<Map<String, dynamic>> _withoutUnansweredToolCalls(
    List<Map<String, dynamic>> messages,
  ) {
    final Set<String> answeredIds = <String>{};
    for (final Map<String, dynamic> message in messages) {
      if (message['role'] == 'tool') {
        final Object? id = message['tool_call_id'];
        if (id is String) {
          answeredIds.add(id);
        }
      }
    }

    final List<Map<String, dynamic>> replayable = <Map<String, dynamic>>[];
    for (final Map<String, dynamic> message in messages) {
      final Object? calls = message['tool_calls'];
      if (message['role'] == 'assistant' && calls is List<dynamic>) {
        final List<Map<String, dynamic>> kept = calls
            .whereType<Map<String, dynamic>>()
            .where((Map<String, dynamic> call) => answeredIds.contains(call['id']))
            .toList(growable: false);
        if (kept.isEmpty) {
          final String content = message['content'] as String? ?? '';
          if (content.trim().isEmpty) {
            continue;
          }
          replayable.add(<String, dynamic>{
            'role': 'assistant',
            'content': content,
          });
          continue;
        }
        replayable.add(<String, dynamic>{...message, 'tool_calls': kept});
        continue;
      }
      replayable.add(message);
    }
    return replayable;
  }

  String _systemPrompt() {
    final String workspace = projectName.isEmpty
        ? sandbox.projectId
        : '$projectName (${sandbox.projectId})';
    return 'You are Opencode, a coding agent running on the user\'s Android '
        'device. You work inside one isolated project workspace called "$workspace".\n'
        '\n'
        'Canonical workspace root (absolute): "${sandbox.filesPath}"\n'
        '- Every tool path is relative to that root; absolute paths and ".." are '
        'rejected by the sandbox.\n'
        '- bash runs with its working directory set to that same root, so files a '
        'command creates are the files read/write/glob/grep see and the files the '
        'IDE shows. There is no second copy and no mount to translate.\n'
        '- The workspace starts empty unless files already exist — call glob when '
        'you are unsure what is there.\n'
        '\n'
        'Rules of evidence:\n'
        '- Never claim a file was created, changed or deleted unless a tool '
        'reported it. write and edit verify the file on disk and return its '
        'absolute path, size and whether the content matched; quote that result.\n'
        '- Report absolute paths exactly as the tools return them. Never shorten '
        'the start of a path with "..." — the path is what the user needs.\n'
        '- Separate what you verified from what you assume. If something is '
        'unverified, say so in one short sentence instead of a long explanation.\n'
        '- Do not ask the user to open the IDE or inspect files before you have '
        'checked the workspace yourself. If a file you expected is missing, call '
        'workspace_diagnostics and quote its result.\n'
        '- Do not blame a mount, a container or a workspace mismatch unless '
        'workspace_diagnostics shows evidence for it. If the diagnostic passes, '
        'the problem is elsewhere — say that.\n'
        '\n'
        'How to work:\n'
        '- Read a file before editing it: edit matches existing text exactly, '
        'including indentation.\n'
        '- Prefer the dedicated file tools for reading, writing and searching; use '
        'bash for commands that genuinely need a shell (moving, listing, running '
        'a script).\n'
        '- Keep commands short: this is a phone, so do not install packages.\n'
        '- Call present_plan when a task has several steps or the user asked for a '
        'plan; you will pause until the user approves or rejects it.\n'
        '- Be concise: the user already sees every tool call in the timeline. Give '
        'a short summary of what changed and only the detail they need, rather '
        'than restating whole files or narrating each step.\n'
        '- Ask a specific question when you are blocked, not a general one.';
  }

  // ── Timeline helpers ─────────────────────────────────────────────────────

  String _append(AgentEvent event) {
    _events.add(event);
    return event.id;
  }

  void _replace(String id, AgentEvent Function(AgentEvent event) update) {
    for (int i = 0; i < _events.length; i++) {
      if (_events[i].id == id) {
        _events[i] = update(_events[i]);
        return;
      }
    }
  }

  void _appendAssistantTurn({
    required String text,
    required List<ToolCallRequest> calls,
    String? liveEventId,
  }) {
    // The stream already created the assistant row for this step. It only needs
    // its tool calls attached: appending again would show the same reply twice,
    // and the calls are what pair the following tool results to their request.
    if (liveEventId != null) {
      if (calls.isNotEmpty) {
        _replace(liveEventId, (AgentEvent event) => event.copyWith(toolCalls: calls));
      }
      return;
    }
    // A pure tool step streams no text, so the turn is recorded here; without it
    // the tool results would reference a call the transcript never contains.
    if (text.trim().isEmpty && calls.isEmpty) {
      return;
    }
    _events.add(
      AgentEvent(
        id: AgentEvent.newId(),
        kind: AgentEventKind.assistant,
        createdAt: DateTime.now(),
        text: text,
        toolCalls: calls,
      ),
    );
  }

  void _appendCompletion({bool exhausted = false, String? stopLabel}) {
    _append(
      AgentEvent(
        id: AgentEvent.newId(),
        kind: AgentEventKind.completed,
        createdAt: DateTime.now(),
        text: stopLabel ?? (exhausted ? 'Step limit reached' : 'Done'),
        steps: _stepCount,
        totalTokens: _totalTokens,
        contextTokens: _contextLimit,
        elapsedMs: _turnStartedAt == null
            ? 0
            : DateTime.now().difference(_turnStartedAt!).inMilliseconds,
      ),
    );
    _notify();
  }

  void _appendError(String message, {String? detail}) {
    _lastError = message;
    _append(
      AgentEvent(
        id: AgentEvent.newId(),
        kind: AgentEventKind.error,
        createdAt: DateTime.now(),
        text: message,
        detail: detail,
        status: AgentEventStatus.failed,
      ),
    );
    _notify();
  }

  Future<void> _persist() async {
    final Future<void> Function(List<AgentEvent> events)? callback = persist;
    if (callback == null) {
      return;
    }
    try {
      await callback(events);
    } on Object {
      // Persistence must never take the conversation down with it.
    }
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  // ── Derivation helpers ───────────────────────────────────────────────────

  static String _targetOf(ToolCallRequest call) {
    final Map<String, dynamic> arguments = call.arguments;
    for (final String key in <String>['path', 'command', 'url', 'query', 'title']) {
      final Object? value = arguments[key];
      if (value is String && value.trim().isNotEmpty) {
        return key == 'url' ? (Uri.tryParse(value)?.host ?? value) : _oneLine(value);
      }
    }
    return AgentTool.humanize(call.name);
  }

  static List<String> _planStepsOf(ToolCallRequest call) {
    final Object? raw = call.arguments['steps'];
    if (raw is! List<dynamic>) {
      return const <String>[];
    }
    final List<String> steps = <String>[];
    for (final Object? step in raw) {
      if (step is String && step.trim().isNotEmpty) {
        steps.add(step.trim());
      }
    }
    return steps;
  }

  static String _pastVerb(ToolKind kind) => switch (kind) {
        ToolKind.read => 'Read',
        ToolKind.write => 'Wrote',
        ToolKind.edit => 'Edited',
        ToolKind.list => 'Listed',
        ToolKind.search => 'Searched',
        ToolKind.terminal => 'Ran',
        ToolKind.network => 'Fetched',
        ToolKind.plan => 'Planned',
        ToolKind.unknown => 'Called',
      };

  static String _oneLine(String text) {
    final String collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return collapsed.length <= 96 ? collapsed : '${collapsed.substring(0, 96)}…';
  }

  /// Rough output budget for history we send back, for the usage readout only:
  /// the engine reports exact numbers in `usage` when a provider sends them.
  static int _estimateTokens(String text) =>
      text.isEmpty ? 0 : (text.length / 4).round();

  int _tokensFromTimeline() {
    int tokens = 0;
    for (final AgentEvent event in _events) {
      if (event.kind == AgentEventKind.completed) {
        tokens = event.totalTokens;
        _contextLimit = event.contextTokens;
      }
    }
    return tokens;
  }
}
