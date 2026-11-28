import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/tools/agent_tool.dart';
import 'package:opencode/tools/tool_registry.dart';

void main() {
  late Directory root;
  late ProjectSandbox sandbox;
  late ToolRegistry registry;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('opencode_tools_test');
    sandbox = ProjectSandbox.forProject(
      workspacesRoot: root.path,
      projectId: 'demo',
    );
    await sandbox.ensure();
    registry = ToolRegistry(sandbox: sandbox);
  });

  tearDown(() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  });

  group('catalogue', () {
    test('declares every tool as an OpenAI function schema', () {
      expect(registry.length, 17);
      for (final Map<String, dynamic> schema in registry.schemas) {
        expect(schema['type'], 'function');
        final Map<String, dynamic> function =
            schema['function'] as Map<String, dynamic>;
        expect(function['name'], isA<String>());
        expect(function['description'], isA<String>());
        final Map<String, dynamic> parameters =
            function['parameters'] as Map<String, dynamic>;
        expect(parameters['type'], 'object');
        expect(parameters['properties'], isA<Map<String, dynamic>>());
      }
    });

    test('declares the real OpenCode tool names', () {
      // zyn-api aliases these names on the wire and restores them on the way
      // back, so the app must send the canonical names rather than inventing
      // its own — that is what removes tool-name translation from this app.
      const Set<String> expected = <String>{
        'read',
        'write',
        'edit',
        'glob',
        'grep',
        'bash',
        'workspace_diagnostics',
        'webfetch',
        'present_plan',
        'read_plan',
        'write_plan',
        'read_tool_state',
        'write_tool_state',
        'list_backups',
        'restore_file',
        'clear_backups',
      };
      expect(
        registry.tools.map((AgentTool tool) => tool.name).toSet(),
        expected,
      );
    });

    test('every declared name is dispatchable', () {
      for (final AgentTool tool in registry.tools) {
        expect(registry.byName(tool.name), isNotNull);
      }
      expect(registry.byName('does_not_exist'), isNull);
    });
  });

  group('execution', () {
    test('an unknown tool is a readable error, not a crash', () async {
      final ToolExecutionResult result =
          await registry.executeByName('does_not_exist', <String, dynamic>{});
      expect(result.isError, isTrue);
      expect(result.output, contains('Unknown tool'));
      expect(result.output, contains('read'));
    });

    test('writes, reads and edits a file inside the sandbox', () async {
      final ToolExecutionResult write = await registry.executeByName(
        'write',
        <String, dynamic>{
          'path': 'lib/main.dart',
          'content': 'void main() {}\n',
        },
      );
      expect(write.isError, isFalse);
      expect(await File('${sandbox.filesPath}/lib/main.dart').exists(), isTrue);

      final ToolExecutionResult read = await registry.executeByName(
        'read',
        <String, dynamic>{'path': 'lib/main.dart'},
      );
      expect(read.isError, isFalse);
      expect(read.output, contains('1: void main() {}'));

      final ToolExecutionResult edit = await registry.executeByName(
        'edit',
        <String, dynamic>{
          'path': 'lib/main.dart',
          'old_text': 'main()',
          'new_text': 'run()',
        },
      );
      expect(edit.isError, isFalse);
      expect(
        await File('${sandbox.filesPath}/lib/main.dart').readAsString(),
        contains('run()'),
      );
    });

    test('refuses a path that tries to leave the workspace', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'read',
        <String, dynamic>{'path': '../../etc/passwd'},
      );
      expect(result.isError, isTrue);
      expect(result.output.toLowerCase(), contains('outside'));
    });

    test('an ambiguous edit is rejected until replace_all is set', () async {
      await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'a.txt', 'content': 'x\nx\n'},
      );

      final ToolExecutionResult blocked = await registry.executeByName(
        'edit',
        <String, dynamic>{'path': 'a.txt', 'old_text': 'x', 'new_text': 'y'},
      );
      expect(blocked.isError, isTrue);
      expect(blocked.output, contains('appears 2 times'));

      final ToolExecutionResult allowed = await registry.executeByName(
        'edit',
        <String, dynamic>{
          'path': 'a.txt',
          'old_text': 'x',
          'new_text': 'y',
          'replace_all': true,
        },
      );
      expect(allowed.isError, isFalse);
      expect(
        await File('${sandbox.filesPath}/a.txt').readAsString(),
        'y\ny\n',
      );
    });

    test('searches the workspace and reports the matching lines', () async {
      await registry.executeByName(
        'write',
        <String, dynamic>{
          'path': 'notes.md',
          'content': '# Title\nneedle here\n',
        },
      );
      final ToolExecutionResult result = await registry.executeByName(
        'grep',
        <String, dynamic>{'query': 'needle'},
      );
      expect(result.isError, isFalse);
      expect(result.output, contains('notes.md'));
      expect(result.output, contains('needle here'));
    });

    test('glob finds files by pattern', () async {
      await registry.executeByName(
        'write',
        <String, dynamic>{
          'path': 'src/app.dart',
          'content': 'void main() {}\n',
        },
      );
      await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'notes.md', 'content': '# Notes\n'},
      );
      final ToolExecutionResult result = await registry.executeByName(
        'glob',
        <String, dynamic>{'pattern': '**/*.dart'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('src/app.dart'));
      expect(result.output, isNot(contains('notes.md')));
    });

    test('read lists a directory when given one', () async {
      await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'lib/main.dart', 'content': 'void main() {}\n'},
      );
      final ToolExecutionResult result = await registry.executeByName(
        'read',
        <String, dynamic>{'path': 'lib'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('lib/main.dart'));
    });

    test('bash runs commands in the workspace root', () async {
      await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'hello.txt', 'content': 'hi'},
      );
      final ToolExecutionResult result = await registry.executeByName(
        'bash',
        <String, dynamic>{'command': 'cat hello.txt'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('cwd:'));
      expect(result.output, contains('exit: 0'));
      expect(result.output, contains('hi'));
    });

    test('present_plan suspends for approval instead of finishing', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'present_plan',
        <String, dynamic>{
          'title': 'Refactor the parser',
          'steps': <String>['Read the file', 'Split the function'],
        },
      );
      expect(result.awaitingApproval, isTrue);
      expect(result.output, contains('Refactor the parser'));
      expect(result.output, contains('Read the file'));
    });
  });
}
