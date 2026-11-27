import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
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
  });
}
