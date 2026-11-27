import 'package:opencode/data/api/completion_types.dart';
import 'package:opencode/models/agent_event.dart';

/// What executing a tool produced.
///
/// [output] is what goes back to the model; [detail] is the longer body the UI
/// reveals when an activity row is expanded (command output, diff, preview), so
/// the transcript stays compact while nothing is actually hidden.
class ToolExecutionResult {
  const ToolExecutionResult({
    required this.output,
    this.isError = false,
    this.detail,
    this.addedLines = 0,
    this.removedLines = 0,
    this.awaitingApproval = false,
  });

  final String output;
  final bool isError;
  final String? detail;
  final int addedLines;
  final int removedLines;

  /// True when the tool needs a user decision before it can finish, which
  /// suspends the agent loop (used by `present_plan`).
  final bool awaitingApproval;

  factory ToolExecutionResult.ok(
    String output, {
    String? detail,
    int addedLines = 0,
    int removedLines = 0,
  }) =>
      ToolExecutionResult(
        output: output,
        detail: detail,
        addedLines: addedLines,
        removedLines: removedLines,
      );

  factory ToolExecutionResult.error(String message, {String? detail}) =>
      ToolExecutionResult(output: message, detail: detail ?? message, isError: true);

  factory ToolExecutionResult.approval(String output) =>
      ToolExecutionResult(output: output, awaitingApproval: true);
}

/// Executes one tool with already-parsed arguments.
typedef ToolExecutor = Future<ToolExecutionResult> Function(
  Map<String, dynamic> arguments,
);

/// One capability the agent can use, bound to a single project sandbox.
class AgentTool {
  const AgentTool({
    required this.name,
    required this.description,
    required this.parameters,
    required this.kind,
    required this.execute,
    this.presentParticiple,
  });

  /// Wire name. Kept out of zyn-api's reserved OpenCode names on purpose: the
  /// router aliases caller tools on the way upstream (`<name>_pi` when the name
  /// collides with a real OpenCode tool, otherwise `run_command[_n]`) and
  /// restores this exact name on every streamed line, so the app never has to
  /// translate tool names itself.
  final String name;

  final String description;

  /// JSON Schema for the arguments, sent verbatim to the engine.
  final Map<String, dynamic> parameters;

  final ToolKind kind;

  /// Verb shown while a row is running ("Editing"), falling back to [kind].
  final String? presentParticiple;

  final ToolExecutor execute;

  /// OpenAI-compatible tool declaration.
  Map<String, dynamic> toSchema() => <String, dynamic>{
        'type': 'function',
        'function': <String, dynamic>{
          'name': name,
          'description': description,
          'parameters': parameters,
        },
      };

  /// `read_file` → `Read file`, for error messages about unknown tools.
  static String humanize(String toolName) {
    if (toolName.isEmpty) {
      return 'Unknown tool';
    }
    final String spaced = toolName.replaceAll('_', ' ').trim();
    return spaced.isEmpty
        ? toolName
        : spaced[0].toUpperCase() + spaced.substring(1);
  }
}

/// Tool names zyn-api treats specially (`adapters/opencode-zen.js`).
///
/// Declaring one of these would make the router alias *this* app's tool with a
/// `_pi` suffix, which is legal but makes logs and traces confusing, so the
/// registry asserts that no [AgentTool] uses them.
const Set<String> zynReservedToolNames = <String>{
  'read',
  'shell',
  'bash',
  'glob',
  'grep',
  'edit',
  'write',
  'patch',
  'webfetch',
  'websearch',
  'question',
  'skill',
  'subagent',
  'todowrite',
  'mcp-resource',
  'opencode',
};

/// Rebuilds the `messages[].tool_calls` entry for a request we send back.
///
/// The engine expects the assistant turn that requested a tool to be echoed
/// with the same call id, otherwise the tool result cannot be matched to its
/// call.
Map<String, dynamic> assistantToolCallMessage({
  required String content,
  required List<ToolCallRequest> calls,
}) {
  final List<Map<String, dynamic>> toolCalls = calls
      .map((ToolCallRequest call) => <String, dynamic>{
            'id': call.id,
            'type': 'function',
            'function': <String, dynamic>{
              'name': call.name,
              'arguments': call.rawArguments.isEmpty ? '{}' : call.rawArguments,
            },
          })
      .toList(growable: false);

  return <String, dynamic>{
    'role': 'assistant',
    'content': content,
    // Reasoning is deliberately not echoed back: providers such as DeepSeek
    // reject a conversation that re-sends `reasoning_content` with a 400, so
    // the transcript keeps it for the timeline only.
    if (toolCalls.isNotEmpty) 'tool_calls': toolCalls,
  };
}
