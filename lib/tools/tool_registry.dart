import 'package:http/http.dart' as http;
import 'package:opencode/data/api/completion_types.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/tools/agent_tool.dart';
import 'package:opencode/tools/sandbox_tools.dart';

/// The tool catalogue for one project sandbox.
///
/// One registry exists per agent session, built from the sandbox it may touch,
/// so a tool can never reach another project: the sandbox *is* the boundary.
class ToolRegistry {
  ToolRegistry({
    required ProjectSandbox sandbox,
    http.Client Function()? clientFactory,
  }) : _tools = SandboxTools(
          sandbox: sandbox,
          clientFactory: clientFactory,
        ).build();

  final List<AgentTool> _tools;

  List<AgentTool> get tools => List<AgentTool>.unmodifiable(_tools);

  int get length => _tools.length;

  /// Declarations sent with every completion request.
  List<Map<String, dynamic>> get schemas =>
      _tools.map((AgentTool tool) => tool.toSchema()).toList(growable: false);

  String get availableNames => _tools.map((AgentTool tool) => tool.name).join(', ');

  /// Names that collide with the OpenCode names zyn-api aliases on the wire.
  ///
  /// Kept empty by construction; the test suite asserts it, so a future tool
  /// named `read` or `shell` fails loudly instead of quietly changing how the
  /// engine routes it.
  List<String> get reservedNameCollisions => _tools
      .where((AgentTool tool) => zynReservedToolNames.contains(tool.name))
      .map((AgentTool tool) => tool.name)
      .toList(growable: false);

  AgentTool? byName(String name) {
    for (final AgentTool tool in _tools) {
      if (tool.name == name) {
        return tool;
      }
    }
    return null;
  }

  /// Runs one call.
  ///
  /// A failure is returned as a failed result rather than thrown: the model
  /// needs to read what went wrong and correct itself, and the timeline needs a
  /// row for it instead of an aborted turn.
  Future<ToolExecutionResult> execute(ToolCallRequest call) =>
      executeByName(call.name, call.arguments);

  Future<ToolExecutionResult> executeByName(
    String name,
    Map<String, dynamic> arguments,
  ) async {
    final AgentTool? tool = byName(name);
    if (tool == null) {
      return ToolExecutionResult.error(
        'Unknown tool "$name". Available tools: $availableNames.',
      );
    }
    try {
      return await tool.execute(arguments);
    } on ArgumentError catch (error) {
      return ToolExecutionResult.error(
        'Invalid arguments for $name: ${error.message ?? 'unreadable arguments'}.',
      );
    } on SandboxViolation catch (error) {
      return ToolExecutionResult.error('Blocked: ${error.message}');
    } on Object catch (error) {
      return ToolExecutionResult.error('$name failed: $error');
    }
  }
}
