import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:opencode/tools/agent_tool.dart';
import 'package:opencode/tools/tool_registry.dart';

/// Covers the parts of the toolkit that keep the agent honest about the
/// filesystem: verified writes, a shell rooted in the same workspace, and the
/// diagnostic that proves (or disproves) that all of it works.
void main() {
  group('workspace tools', () {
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

    test('write verifies the file and reports its absolute path', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'write',
        <String, dynamic>{
          'path': 'notes/hello.txt',
          'content': 'hello world\n',
        },
      );

      expect(result.isError, isFalse, reason: result.output);
      final String absolute = sandbox.resolvePath('notes/hello.txt');
      expect(result.output, contains('path: $absolute'));
      expect(result.output, contains('exists: yes'));
      expect(result.output, contains('content: verified'));

      final File file = File(absolute);
      expect(await file.exists(), isTrue);
      expect(await file.readAsString(), 'hello world\n');
    });

    test('nested write creates the parent directories', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'a/b/c/deep.txt', 'content': 'deep'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(await File(sandbox.resolvePath('a/b/c/deep.txt')).exists(), isTrue);
    });

    test('edit re-reads the file and verifies the new content', () async {
      await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'main.dart', 'content': 'void main() {}\n'},
      );
      final ToolExecutionResult result = await registry.executeByName(
        'edit',
        <String, dynamic>{
          'path': 'main.dart',
          'old_text': 'void main() {}',
          'new_text': 'void main() { print("hi"); }',
        },
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('content: verified'));
      expect(
        await sandbox.readFileContent('main.dart'),
        'void main() { print("hi"); }\n',
      );
    });

    test('read reports the absolute path alongside the content', () async {
      await sandbox.writeFileContent('src/app.dart', 'line one\nline two\n');
      final ToolExecutionResult result = await registry.executeByName(
        'read',
        <String, dynamic>{'path': 'src/app.dart'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('path: ${sandbox.resolvePath('src/app.dart')}'));
      expect(result.output, contains('line one'));
    });

    test('bash runs in the workspace and its files are visible to file tools',
        () async {
      final ToolExecutionResult result = await registry.executeByName(
        'bash',
        <String, dynamic>{
          'command': 'mkdir -p from_shell && echo "made by shell" > from_shell/out.txt',
        },
      );

      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('cwd: ${sandbox.filesPath}'));
      expect(result.output, contains('exit: 0'));

      // The point of the test: the shell and the file tools address the same
      // directory, so no synchronisation step is needed.
      final List<String> paths = (await sandbox.scanFiles())
          .map((WorkspaceFile file) => file.relativePath)
          .toList();
      expect(paths, contains('from_shell/out.txt'));
      expect(await sandbox.readFileContent('from_shell/out.txt'), 'made by shell\n');
    });

    test('a failing command is reported as a failure with its exit code',
        () async {
      final ToolExecutionResult result = await registry.executeByName(
        'bash',
        <String, dynamic>{'command': 'exit 3'},
      );
      expect(result.isError, isTrue);
      expect(result.output, contains('exit code 3'));
    });

    test('diagnostics passes and cleans up its probe', () async {
      final ToolExecutionResult result =
          await registry.executeByName('workspace_diagnostics', <String, dynamic>{});

      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('root: ${sandbox.filesPath}'));
      expect(result.output, contains('nested dir create: ok'));
      expect(result.output, contains('read back: ok'));
      expect(result.output, contains('cleanup: ok'));
      expect(result.output, contains('verdict:'));

      // Nothing from the probe survives.
      expect(await sandbox.scanFiles(), isEmpty);
    });

    test('diagnostics resolves a requested path and reports its size', () async {
      await sandbox.writeFileContent('a/b.txt', 'content');
      final ToolExecutionResult result = await registry.executeByName(
        'workspace_diagnostics',
        <String, dynamic>{'path': 'a/b.txt'},
      );
      expect(result.output, contains(sandbox.resolvePath('a/b.txt')));
      expect(result.output, contains('exists: yes'));
      expect(result.output, contains('size: 7 bytes'));
    });

    test('diagnostics treats a blocked path as the sandbox working', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'workspace_diagnostics',
        <String, dynamic>{'path': '../outside.txt'},
      );
      expect(result.output, contains('blocked by the sandbox'));
      expect(
        result.output,
        contains('verdict: create, write, list and read all work'),
      );
    });

    test('diagnostics resolves "." to the workspace root', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'workspace_diagnostics',
        <String, dynamic>{'path': '.'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains('resolved ".": ${sandbox.filesPath}'));
      expect(result.output, isNot(contains('FAILED')));
    });

    test('diagnostics reports the shell cwd, not the app process cwd', () async {
      final ToolExecutionResult result =
          await registry.executeByName('workspace_diagnostics', <String, dynamic>{});
      expect(result.output, contains('shell cwd: ${sandbox.filesPath}'));
      expect(result.output, contains('app process cwd (not used by any tool):'));
      expect(result.output, contains('bash confinement: enforced'));
    });

    test('bash refuses to leave the workspace', () async {
      // Absolute path outside the workspace.
      final ToolExecutionResult absolute = await registry.executeByName(
        'bash',
        <String, dynamic>{'command': 'cat /etc/passwd'},
      );
      expect(absolute.isError, isTrue);
      expect(absolute.output, contains('outside the workspace'));
      expect(absolute.output, contains('Command not run'));

      // Relative traversal.
      final ToolExecutionResult traversal = await registry.executeByName(
        'bash',
        <String, dynamic>{'command': 'cd .. && ls'},
      );
      expect(traversal.isError, isTrue);
      expect(traversal.output, contains('outside the workspace'));

      // Reading app-private data above the workspace root.
      final ToolExecutionResult appData = await registry.executeByName(
        'bash',
        <String, dynamic>{'command': 'cat ${sandbox.rootPath}/../settings.json'},
      );
      expect(appData.isError, isTrue);
      expect(appData.output, contains('outside the workspace'));
    });

    test('bash still runs ordinary in-workspace commands', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'bash',
        <String, dynamic>{'command': 'pwd -P && echo hi'},
      );
      expect(result.isError, isFalse, reason: result.output);
      expect(result.output, contains(sandbox.filesPath));
    });

    test('the agent and the IDE address the same workspace', () async {
      // Two sandbox instances built the way the engine and the IDE build them.
      final ProjectSandbox agentView = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'demo',
      );
      final ProjectSandbox ideView = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'demo',
      );
      expect(agentView.filesPath, ideView.filesPath);

      // A file written through the agent's tools is readable through the IDE's
      // sandbox instance without any copy or sync step.
      await registry.executeByName(
        'write',
        <String, dynamic>{'path': 'shared/from_agent.txt', 'content': 'visible'},
      );
      expect(
        await ideView.readFileContent('shared/from_agent.txt'),
        'visible',
      );
      expect(
        (await ideView.scanFiles()).map((WorkspaceFile file) => file.relativePath),
        contains('shared/from_agent.txt'),
      );
    });

    test('path traversal is still blocked by the sandbox', () async {
      final ToolExecutionResult result = await registry.executeByName(
        'write',
        <String, dynamic>{'path': '../escape.txt', 'content': 'nope'},
      );
      expect(result.isError, isTrue);
      expect(result.output, contains('Blocked'));
      expect(await File('${sandbox.rootPath}/escape.txt').exists(), isFalse);
    });
  });
}
