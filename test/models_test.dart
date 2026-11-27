import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/models/ai_model.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/project_branch.dart';
import 'package:opencode/models/workspace_file.dart';

Project buildProject({
  List<WorkspaceFile> files = const <WorkspaceFile>[],
  List<ProjectBranch> branches = const <ProjectBranch>[],
  String name = 'Demo',
}) {
  return Project(
    id: 'demo',
    name: name,
    createdAt: DateTime(2024, 1, 1),
    updatedAt: DateTime(2024, 1, 2),
    modelId: AiModel.catalog.first.id,
    branches: branches,
    files: files,
  );
}

WorkspaceFile buildFile(String path, int size) {
  return WorkspaceFile(
    relativePath: path,
    sizeInBytes: size,
    updatedAt: DateTime(2024, 1, 2),
  );
}

void main() {
  group('AiModel', () {
    test('catalog ids are unique and expose a fallback', () {
      final List<String> ids =
          AiModel.catalog.map((AiModel model) => model.id).toList();
      expect(ids, isNotEmpty);
      expect(ids.toSet().length, ids.length);
      expect(ids, contains(AiModel.fallbackId));
    });

    test('resolve keeps known ids and falls back for unknown input', () {
      final AiModel known = AiModel.catalog.last;
      expect(AiModel.resolve(known.id).id, known.id);
      expect(AiModel.resolve(null).id, AiModel.resolve('nope').id);
      expect(
        AiModel.catalog.any((AiModel model) => model.id == AiModel.resolve('nope').id),
        isTrue,
      );
    });

    test('labelFor mirrors resolve', () {
      expect(AiModel.labelFor(AiModel.catalog.first.id), AiModel.catalog.first.label);
      expect(AiModel.labelFor('nope'), AiModel.resolve('nope').label);
    });
  });

  group('WorkspaceFile', () {
    test('derives name, directory and extension', () {
      final WorkspaceFile file = buildFile('lib/src/main.dart', 12);
      expect(file.name, 'main.dart');
      expect(file.directory, 'lib/src');
      expect(file.extension, 'dart');
      expect(file.isCode, isTrue);
      expect(buildFile('NOTES', 3).extension, isNull);
      expect(buildFile('NOTES', 3).isCode, isFalse);
    });

    test('round-trips through JSON', () {
      final WorkspaceFile file = buildFile('a/b.txt', 42);
      final WorkspaceFile restored = WorkspaceFile.fromJson(file.toJson());
      expect(restored.relativePath, 'a/b.txt');
      expect(restored.sizeInBytes, 42);
    });
  });

  group('Project', () {
    test('derives counts and summaries from its own files', () {
      final Project project = buildProject(
        files: <WorkspaceFile>[
          buildFile('a.dart', 1024),
          buildFile('docs/readme.md', 1024 * 1024),
        ],
        branches: <ProjectBranch>[ProjectBranch.primary()],
      );
      expect(project.fileCount, 2);
      expect(project.fileSummary, '2 files');
      expect(project.branchCount, 1);
      expect(project.sizeInBytes, 1024 * 1024 + 1024);
      expect(project.sizeLabel, isNotEmpty);
      expect(project.isEmpty, isFalse);
      expect(buildProject().isEmpty, isTrue);
      expect(project.primaryBranch?.isPrimary, isTrue);
      expect(buildProject().primaryBranch, isNull);
    });

    test('toJson persists configuration, not derived file data', () {
      final Project project = buildProject(files: <WorkspaceFile>[buildFile('a.dart', 1)]);
      final Map<String, dynamic> json = project.toJson();
      expect(json['id'], 'demo');
      expect(json['name'], 'Demo');
      expect(json['modelId'], AiModel.catalog.first.id);
      expect(json['createdAt'], isA<String>());
      expect(json.containsKey('files'), isFalse);
      expect(json.containsKey('rootPath'), isFalse);
    });

    test('fromJson restores identity while files are re-derived from disk', () {
      final Project project = buildProject(branches: <ProjectBranch>[ProjectBranch.primary()]);
      final Project restored = Project.fromJson(project.toJson());
      expect(restored.id, project.id);
      expect(restored.name, project.name);
      expect(restored.modelId, project.modelId);
      expect(restored.branches, hasLength(project.branches.length));
      expect(restored.files, isEmpty);
    });

    test('copyWith keeps the identity stable', () {
      final Project project = buildProject();
      final Project renamed = project.copyWith(name: 'Renamed');
      expect(renamed.id, project.id);
      expect(renamed.name, 'Renamed');
      expect(renamed.createdAt, project.createdAt);
    });
  });

  group('ChatMessage', () {
    test('factories set the role', () {
      expect(ChatMessage.user('hi').role, ChatRole.user);
      expect(ChatMessage.user('hi').isUser, isTrue);
      expect(ChatMessage.assistant('hi').isAssistant, isTrue);
    });

    test('role parsing is tolerant', () {
      final ChatMessage broken =
          ChatMessage.fromJson(<String, dynamic>{'role': 'wizard', 'content': 'x'});
      expect(broken.isUser, isFalse);
      expect(broken.content, 'x');
    });

    test('round-trips through JSON', () {
      final ChatMessage message = ChatMessage.user('hello');
      final ChatMessage restored = ChatMessage.fromJson(message.toJson());
      expect(restored.id, message.id);
      expect(restored.content, 'hello');
      expect(restored.role, ChatRole.user);
    });
  });
}
