import 'dart:io';

import 'package:opencode/data/local/json_store.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/ai_model.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/project_branch.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:path/path.dart' as p;

/// Raised whenever a caller tries to leave a project sandbox.
class SandboxViolation implements Exception {
  const SandboxViolation(this.message);

  final String message;

  @override
  String toString() => 'SandboxViolation: $message';
}

/// Owns exactly **one** project directory tree and is the only place allowed to
/// touch it:
///
/// ```
/// <workspaces>/<projectId>/
///   files/          workspace files (what the IDE edits)
///   chat/history.json
///   meta/project.json, meta/settings.json
/// ```
///
/// Isolation rules enforced here:
/// * every project gets its own root — nothing is shared between projects;
/// * [resolvePath] refuses absolute paths, `..` traversal or drive letters, and
///   double-checks with `p.isWithin` that the result stays inside `files/`;
/// * chat history and settings live inside the sandbox, never in a global file.
class ProjectSandbox {
  ProjectSandbox._(this.rootPath);

  /// Sandbox for an already validated absolute root.
  factory ProjectSandbox.at(String rootPath) =>
      ProjectSandbox._(p.normalize(rootPath));

  /// Sandbox for [projectId] inside [workspacesRoot].
  factory ProjectSandbox.forProject({
    required String workspacesRoot,
    required String projectId,
  }) =>
      ProjectSandbox.at(p.join(workspacesRoot, sanitizeSegment(projectId)));

  /// Absolute path of this sandbox root (also the project's stable id).
  final String rootPath;

  static const String filesDirName = 'files';
  static const String chatDirName = 'chat';
  static const String metaDirName = 'meta';
  static const String projectFileName = 'project.json';
  static const String settingsFileName = 'settings.json';
  static const String chatHistoryFileName = 'history.json';
  static const String agentTimelineFileName = 'agent_timeline.json';

  String get filesPath => p.join(rootPath, filesDirName);
  String get chatPath => p.join(rootPath, chatDirName);
  String get metaPath => p.join(rootPath, metaDirName);

  Directory get root => Directory(rootPath);
  Directory get filesDirectory => Directory(filesPath);
  Directory get chatDirectory => Directory(chatPath);
  Directory get metaDirectory => Directory(metaPath);

  File get projectFile => File(p.join(metaPath, projectFileName));
  File get settingsFile => File(p.join(metaPath, settingsFileName));
  File get chatHistoryFile => File(p.join(chatPath, chatHistoryFileName));
  File get agentTimelineFile => File(p.join(chatPath, agentTimelineFileName));

  /// Project id = sandbox folder name.
  String get projectId => p.basename(rootPath);

  /// A short, human readable form of [rootPath] for the UI.
  String get displayRootPath => rootPath;

  /// Creates the three sandbox sub-directories if needed.
  Future<void> ensure() async {
    await filesDirectory.create(recursive: true);
    await chatDirectory.create(recursive: true);
    await metaDirectory.create(recursive: true);
  }

  // --- Path safety ---------------------------------------------------------

  /// Sanitizes a single path segment (project id).
  static String sanitizeSegment(String value) {
    final String replaced =
        value.toLowerCase().replaceAll(RegExp('[^a-z0-9_-]+'), '-');
    final String trimmed = replaced.replaceAll(RegExp(r'^[-_]+|[-_]+$'), '');
    if (trimmed.isEmpty) {
      throw const SandboxViolation('Invalid project workspace identifier');
    }
    return trimmed;
  }

  /// Validates a caller supplied relative path.
  ///
  /// Returns the cleaned `/`-separated relative path or throws
  /// [SandboxViolation] when the path could escape the sandbox.
  static String sanitizeRelativePath(String input) {
    final String normalized = input.trim().replaceAll(r'\', '/');
    if (normalized.isEmpty) {
      throw const SandboxViolation('Path must not be empty');
    }
    if (normalized.startsWith('/')) {
      throw const SandboxViolation(
        'Absolute paths are not allowed inside a project sandbox',
      );
    }
    if (normalized.contains(':')) {
      throw const SandboxViolation(
        'Drive letters are not allowed inside a project sandbox',
      );
    }
    final List<String> segments = <String>[];
    for (final String raw in normalized.split('/')) {
      final String segment = raw.trim();
      if (segment.isEmpty || segment == '.') {
        continue;
      }
      if (segment == '..') {
        throw const SandboxViolation(
          'Path traversal is blocked: a project cannot reach outside its own files',
        );
      }
      segments.add(segment);
    }
    if (segments.isEmpty) {
      throw const SandboxViolation('Path must not be empty');
    }
    return segments.join('/');
  }

  /// Absolute path of [relativePath] inside this project's `files/` directory.
  String resolvePath(String relativePath) {
    final String safe = sanitizeRelativePath(relativePath);
    final String candidate = p.normalize(p.join(filesPath, safe));
    if (!p.isWithin(filesPath, candidate)) {
      throw const SandboxViolation(
        'Resolved path left the project sandbox and was blocked',
      );
    }
    return candidate;
  }

  File resolveFile(String relativePath) => File(resolvePath(relativePath));

  Directory resolveDirectory(String relativePath) =>
      Directory(resolvePath(relativePath));

  // --- Project metadata ----------------------------------------------------

  /// Reads `meta/project.json` and re-scans `files/`.
  ///
  /// A missing or damaged descriptor self-heals into a minimal empty project
  /// instead of destroying a workspace that still contains user files.
  Future<Project> readProject() async {
    final String id = projectId;
    final Map<String, dynamic>? json =
        await JsonStore(projectFile).readObject();
    final Project base = json == null
        ? Project(
            id: id,
            name: id,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            modelId: AiModel.fallbackId,
          )
        : Project.fromJson(<String, dynamic>{
            ...json,
            'id': (json['id'] as String?) ?? id,
          });
    final List<ProjectBranch> branches = base.branches.isEmpty
        ? <ProjectBranch>[ProjectBranch.primary(createdAt: base.createdAt)]
        : base.branches;
    return base.copyWith(
      rootPath: rootPath,
      branches: branches,
      files: await scanFiles(),
    );
  }

  /// Persists identity/config only — file metadata is always re-derived.
  Future<void> writeProject(Project project) async {
    await metaDirectory.create(recursive: true);
    await JsonStore(projectFile).writeObject(project.toJson());
  }

  /// Project-scoped settings (isolated from every other project).
  Future<Map<String, dynamic>> readSettings() async =>
      await JsonStore(settingsFile).readObject() ?? <String, dynamic>{};

  Future<void> writeSettings(Map<String, dynamic> settings) async {
    await metaDirectory.create(recursive: true);
    await JsonStore(settingsFile).writeObject(settings);
  }

  // --- Files ---------------------------------------------------------------

  /// Recursively lists every file below `files/`.
  Future<List<WorkspaceFile>> scanFiles() async {
    final Directory directory = filesDirectory;
    if (!await directory.exists()) {
      return const <WorkspaceFile>[];
    }
    final List<WorkspaceFile> result = <WorkspaceFile>[];
    await for (final FileSystemEntity entity
        in directory.list(recursive: true, followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final String relative =
          p.relative(entity.path, from: filesPath).replaceAll(r'\', '/');
      if (relative.endsWith('.tmp')) {
        continue;
      }
      int size = 0;
      DateTime updatedAt = DateTime.now();
      try {
        final FileStat stat = await entity.stat();
        size = stat.size;
        updatedAt = stat.modified;
      } on FileSystemException {
        size = 0;
      }
      result.add(
        WorkspaceFile(
          relativePath: relative,
          sizeInBytes: size,
          updatedAt: updatedAt,
        ),
      );
    }
    result.sort(
      (WorkspaceFile a, WorkspaceFile b) =>
          a.relativePath.toLowerCase().compareTo(b.relativePath.toLowerCase()),
    );
    return List<WorkspaceFile>.unmodifiable(result);
  }

  Future<String> readFileContent(String relativePath) async {
    final File file = resolveFile(relativePath);
    if (!await file.exists()) {
      throw SandboxViolation('File not found: $relativePath');
    }
    return file.readAsString();
  }

  Future<WorkspaceFile> writeFileContent(
    String relativePath,
    String content,
  ) async {
    final File file = resolveFile(relativePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
    final FileStat stat = await file.stat();
    return WorkspaceFile(
      relativePath: sanitizeRelativePath(relativePath),
      sizeInBytes: stat.size,
      updatedAt: stat.modified,
    );
  }

  Future<void> deleteFile(String relativePath) async {
    final File file = resolveFile(relativePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  // --- Chat history --------------------------------------------------------

  Future<List<ChatMessage>> readChatHistory() async {
    final List<Map<String, dynamic>> raw =
        await JsonStore(chatHistoryFile).readList();
    return raw.map(ChatMessage.fromJson).toList(growable: false);
  }

  Future<void> writeChatHistory(List<ChatMessage> messages) async {
    await chatDirectory.create(recursive: true);
    await JsonStore(chatHistoryFile)
        .writeList(messages.map((ChatMessage m) => m.toJson()).toList());
  }

  // --- Agent timeline ------------------------------------------------------

  /// The persisted agent conversation for this project.
  ///
  /// Kept separate from [chatHistoryFile] on purpose: the project chat screen
  /// and the agent are independent transcripts, so a damaged agent session
  /// cannot take the chat screen's history with it.
  Future<List<AgentEvent>> readAgentTimeline() async {
    final List<Map<String, dynamic>> raw =
        await JsonStore(agentTimelineFile).readList();
    return raw.map(AgentEvent.fromJson).toList(growable: false);
  }

  Future<void> writeAgentTimeline(List<AgentEvent> events) async {
    await chatDirectory.create(recursive: true);
    await JsonStore(agentTimelineFile)
        .writeList(events.map((AgentEvent event) => event.toJson()).toList());
  }

  // --- Lifecycle -----------------------------------------------------------

  /// Removes this project and everything it owns. Other sandboxes are untouched.
  Future<void> deleteRecursively() async {
    if (await root.exists()) {
      await root.delete(recursive: true);
    }
  }

  @override
  String toString() => 'ProjectSandbox($rootPath)';
}
