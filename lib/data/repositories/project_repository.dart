import 'dart:io';

import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/model_id.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/project_branch.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:path/path.dart' as p;

/// The only component that talks to project sandboxes.
///
/// Responsibilities:
/// * create / list / rename / delete projects (one directory each);
/// * hand out a [ProjectSandbox] for a project id, so every screen works inside
///   its own project context;
/// * never expose another project's path — all lookups are id based.
class ProjectRepository {
  ProjectRepository({required this.workspacesRootPath});

  /// Rooted in the app documents directory (`<appDocs>/workspaces`).
  ProjectRepository.forDocumentsDirectory(Directory documentsDirectory)
      : workspacesRootPath = p.join(documentsDirectory.path, 'workspaces');

  final String workspacesRootPath;

  Directory get workspacesDirectory => Directory(workspacesRootPath);

  /// Sandbox for [projectId]; the path is sanitized, so a hostile id cannot
  /// point at a sibling project.
  ProjectSandbox sandboxFor(String projectId) => ProjectSandbox.forProject(
        workspacesRoot: workspacesRootPath,
        projectId: projectId,
      );

  Future<void> ensureInitialised() async {
    if (!await workspacesDirectory.exists()) {
      await workspacesDirectory.create(recursive: true);
    }
  }

  /// Scans `<appDocs>/workspaces` and rebuilds every project from disk.
  ///
  /// Scanning (instead of a central index file) is what guarantees that two
  /// projects can never mix: folder = project.
  Future<List<Project>> loadAll() async {
    await ensureInitialised();
    final List<Project> projects = <Project>[];
    await for (final FileSystemEntity entity
        in workspacesDirectory.list(followLinks: false)) {
      if (entity is! Directory) {
        continue;
      }
      final String id = p.basename(entity.path);
      if (id.startsWith('.')) {
        continue;
      }
      try {
        projects.add(await sandboxFor(id).readProject());
      } on SandboxViolation {
        continue;
      } on FileSystemException {
        continue;
      }
    }
    projects.sort(
      (Project a, Project b) => b.updatedAt.compareTo(a.updatedAt),
    );
    return projects;
  }

  /// Returns `null` when the project no longer exists.
  Future<Project?> findById(String projectId) async {
    try {
      final ProjectSandbox sandbox = sandboxFor(projectId);
      if (!await sandbox.root.exists()) {
        return null;
      }
      return await sandbox.readProject();
    } on SandboxViolation {
      return null;
    }
  }

  /// Creates a new, empty, fully isolated project.
  Future<Project> create({required String name, String? modelId}) async {
    await ensureInitialised();
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const SandboxViolation('Project name must not be empty');
    }
    final DateTime now = DateTime.now();
    final String id = await _uniqueIdFor(trimmed);
    final ProjectSandbox sandbox = sandboxFor(id);
    await sandbox.ensure();

    final Project project = Project(
      id: id,
      name: trimmed,
      createdAt: now,
      updatedAt: now,
      modelId: normalizeModelId(modelId),
      branches: <ProjectBranch>[ProjectBranch.primary(createdAt: now)],
      rootPath: sandbox.rootPath,
    );

    await sandbox.writeProject(project);
    await sandbox.writeSettings(<String, dynamic>{
      'projectId': id,
      'modelId': project.modelId,
      'isolated': true,
      'createdAt': now.toIso8601String(),
      'filesRoot': sandbox.filesPath,
    });
    // Start with an empty history: no cross-project bleed, no sample data.
    await sandbox.writeChatHistory(const <ChatMessage>[]);
    return project;
  }

  Future<String> _uniqueIdFor(String name) async {
    final String slug = Formatters.slugify(name);
    for (int attempt = 0; attempt < 50; attempt++) {
      final String candidate = attempt == 0 ? slug : '$slug-${attempt + 1}';
      if (!await Directory(p.join(workspacesRootPath, candidate)).exists()) {
        return candidate;
      }
    }
    return '$slug-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
  }

  Future<Project> rename(String projectId, String name) async {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const SandboxViolation('Project name must not be empty');
    }
    final ProjectSandbox sandbox = sandboxFor(projectId);
    final Project project = await sandbox.readProject();
    final Project renamed = project.copyWith(
      name: trimmed,
      updatedAt: DateTime.now(),
    );
    await sandbox.writeProject(renamed);
    return renamed;
  }

  Future<Project> updateModel(String projectId, String modelId) async {
    final ProjectSandbox sandbox = sandboxFor(projectId);
    final Project project = await sandbox.readProject();
    final Project updated = project.copyWith(
      modelId: normalizeModelId(modelId),
      updatedAt: DateTime.now(),
    );
    await sandbox.writeProject(updated);
    final Map<String, dynamic> settings = await sandbox.readSettings();
    await sandbox.writeSettings(<String, dynamic>{
      ...settings,
      'modelId': updated.modelId,
    });
    return updated;
  }

  /// Re-reads a project and its file list from disk.
  Future<Project> refresh(String projectId) =>
      sandboxFor(projectId).readProject();

  /// Deletes the whole sandbox of [projectId] (and nothing else).
  Future<void> delete(String projectId) async {
    final ProjectSandbox sandbox = sandboxFor(projectId);
    if (!p.isWithin(workspacesRootPath, sandbox.rootPath)) {
      throw const SandboxViolation(
        'Refusing to delete a folder outside the workspaces root',
      );
    }
    await sandbox.deleteRecursively();
  }

  // --- Project scoped file access -----------------------------------------

  Future<List<WorkspaceFile>> scanFiles(String projectId) =>
      sandboxFor(projectId).scanFiles();

  Future<String> readFile(String projectId, String relativePath) =>
      sandboxFor(projectId).readFileContent(relativePath);

  Future<WorkspaceFile> writeFile(
    String projectId, {
    required String relativePath,
    String content = '',
  }) =>
      sandboxFor(projectId)
          .writeFileContent(relativePath, content);

  Future<void> deleteFile(String projectId, String relativePath) =>
      sandboxFor(projectId).deleteFile(relativePath);

  // --- Project scoped chat / settings -------------------------------------

  Future<List<ChatMessage>> loadChat(String projectId) =>
      sandboxFor(projectId).readChatHistory();

  Future<void> saveChat(String projectId, List<ChatMessage> messages) =>
      sandboxFor(projectId).writeChatHistory(messages);

  // --- Project scoped agent timeline --------------------------------------

  Future<List<AgentEvent>> loadAgentTimeline(String projectId) =>
      sandboxFor(projectId).readAgentTimeline();

  Future<void> saveAgentTimeline(String projectId, List<AgentEvent> events) =>
      sandboxFor(projectId).writeAgentTimeline(events);

  Future<Map<String, dynamic>> loadProjectSettings(String projectId) =>
      sandboxFor(projectId).readSettings();

  // --- Agent workspace (.opencode) ---------------------------------------

  Future<String?> readOpencodePlan(String projectId) =>
      sandboxFor(projectId).readOpencodePlan();

  Future<void> writeOpencodePlan(String projectId, String content) async =>
      sandboxFor(projectId).writeOpencodePlan(content);

  Future<Map<String, dynamic>?> readOpencodeToolState(String projectId) =>
      sandboxFor(projectId).readOpencodeToolState();

  Future<void> writeOpencodeToolState(
          String projectId, Map<String, dynamic> state) async =>
      sandboxFor(projectId).writeOpencodeToolState(state);

  Future<List<String>> listRestorablePaths(String projectId) =>
      sandboxFor(projectId).listRestorablePaths();

  Future<WorkspaceFile?> restoreFileFromBackup(
          String projectId, String relativePath) async =>
      sandboxFor(projectId).restoreFileFromBackup(relativePath);

  Future<void> clearBackupsFor(String projectId, String relativePath) async =>
      sandboxFor(projectId).clearBackupsFor(relativePath);

  // --- Backup-aware writes -----------------------------------------------

  Future<WorkspaceFile> writeFileWithBackup(
    String projectId, {
    required String relativePath,
    required String content,
  }) =>
      sandboxFor(projectId)
          .writeFileContentWithBackup(relativePath, content);

  @override
  String toString() => 'ProjectRepository($workspacesRootPath)';
}
