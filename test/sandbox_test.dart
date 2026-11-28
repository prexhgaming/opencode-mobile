import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:path/path.dart' as p;

void main() {
  group('sandbox path guard', () {
    test('sanitizeSegment produces a filesystem-safe id', () {
      expect(ProjectSandbox.sanitizeSegment('My Project!!'), 'my-project');
      expect(ProjectSandbox.sanitizeSegment('  Weird__Name  '), 'weird__name');
      expect(
        () => ProjectSandbox.sanitizeSegment('///'),
        throwsA(isA<SandboxViolation>()),
      );
    });

    test('sanitizeRelativePath normalises and rejects escapes', () {
      expect(
        ProjectSandbox.sanitizeRelativePath('./src/main.dart'),
        'src/main.dart',
      );
      expect(ProjectSandbox.sanitizeRelativePath('a//b/c.txt'), 'a/b/c.txt');
      expect(
        () => ProjectSandbox.sanitizeRelativePath('../secret.txt'),
        throwsA(isA<SandboxViolation>()),
      );
      expect(
        () => ProjectSandbox.sanitizeRelativePath('/etc/passwd'),
        throwsA(isA<SandboxViolation>()),
      );
      expect(
        () => ProjectSandbox.sanitizeRelativePath('C:/Windows/system32'),
        throwsA(isA<SandboxViolation>()),
      );
      expect(
        () => ProjectSandbox.sanitizeRelativePath('   '),
        throwsA(isA<SandboxViolation>()),
      );
    });
  });

  group('isolation', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('opencode_sandbox_test');
    });

    tearDown(() async {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });

    test('each project owns its own folder tree', () async {
      final ProjectSandbox sandbox = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'Demo App',
      );
      await sandbox.ensure();

      expect(sandbox.projectId, 'demo-app');
      expect(p.basename(sandbox.rootPath), 'demo-app');
      expect(await Directory(sandbox.filesPath).exists(), isTrue);
      expect(await Directory(sandbox.chatPath).exists(), isTrue);
      expect(await Directory(sandbox.metaPath).exists(), isTrue);
      expect(await Directory(sandbox.opencodePath).exists(), isTrue);
      expect(await Directory(sandbox.opencodeBackupsPath).exists(), isTrue);

      final ProjectSandbox other = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'Other App',
      );
      expect(other.rootPath, isNot(sandbox.rootPath));
    });

    test('project config, settings and chat stay inside the sandbox', () async {
      final ProjectSandbox sandbox = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'demo',
      );
      await sandbox.ensure();

      final Project project = Project(
        id: 'demo',
        name: 'Demo',
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 1),
        modelId: 'opencode-fast',
      );
      await sandbox.writeProject(project);
      final Project loaded = await sandbox.readProject();
      expect(loaded.id, project.id);
      expect(loaded.name, project.name);
      expect(loaded.rootPath, sandbox.rootPath);

      await sandbox.writeSettings(<String, dynamic>{'modelId': 'opencode-fast'});
      expect((await sandbox.readSettings())['modelId'], 'opencode-fast');

      await sandbox.writeChatHistory(<ChatMessage>[ChatMessage.user('hello')]);
      final List<ChatMessage> history = await sandbox.readChatHistory();
      expect(history, hasLength(1));
      expect(history.single.content, 'hello');

      expect(await sandbox.scanFiles(), isEmpty);

      await sandbox.deleteRecursively();
      expect(await Directory(sandbox.rootPath).exists(), isFalse);
    });

    test('.opencode stores the plan and tool state across reads', () async {
      final ProjectSandbox sandbox = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'demo',
      );
      await sandbox.ensure();

      expect(await sandbox.readOpencodePlan(), isNull);
      await sandbox.writeOpencodePlan('# Plan\n\n1. Read\n2. Write\n');
      expect(await sandbox.readOpencodePlan(), contains('# Plan'));
      // The plan is not part of the IDE's file list.
      expect(await sandbox.scanFiles(), isEmpty);

      expect(await sandbox.readOpencodeToolState(), isNull);
      await sandbox.writeOpencodeToolState(<String, dynamic>{'step': 2});
      expect((await sandbox.readOpencodeToolState())?['step'], 2);
    });

    test('writes back up the previous content and restore brings it back',
        () async {
      final ProjectSandbox sandbox = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'demo',
      );
      await sandbox.ensure();

      await sandbox.writeFileContent('notes.md', 'original');
      await sandbox.writeFileContentWithBackup('notes.md', 'changed');
      expect(await sandbox.readFileContent('notes.md'), 'changed');
      expect(await sandbox.listRestorablePaths(), <String>['notes.md']);

      final WorkspaceFile? restored =
          await sandbox.restoreFileFromBackup('notes.md');
      expect(restored, isNotNull);
      expect(await sandbox.readFileContent('notes.md'), 'original');

      await sandbox.clearBackupsFor('notes.md');
      expect(await sandbox.listRestorablePaths(), isEmpty);
      expect(
        await sandbox.restoreFileFromBackup('notes.md'),
        isNull,
      );
    });

    test('backup rotation keeps the newest versions only', () async {
      final ProjectSandbox sandbox = ProjectSandbox.forProject(
        workspacesRoot: root.path,
        projectId: 'demo',
      );
      await sandbox.ensure();
      await sandbox.writeFileContent('a.txt', 'v0');
      for (int i = 1; i <= 8; i++) {
        await sandbox.writeFileContentWithBackup('a.txt', 'v$i');
      }
      // Max five snapshots survive; the newest is v7 (the content before v8).
      final List<FileSystemEntity> backups = await sandbox
          .opencodeBackupsDirectory
          .list()
          .toList();
      expect(backups, hasLength(ProjectSandbox.maxBackupsPerFile));
      expect(
        await sandbox.restoreFileFromBackup('a.txt').then(
              (WorkspaceFile? _) => sandbox.readFileContent('a.txt'),
            ),
        'v7',
      );
    });
  });
}
