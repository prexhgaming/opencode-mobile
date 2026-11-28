import 'dart:io';

import 'package:opencode/data/local/json_store.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/model_id.dart';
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
  static const String opencodeDirName = '.opencode';
  static const String projectFileName = 'project.json';
  static const String settingsFileName = 'settings.json';
  static const String chatHistoryFileName = 'history.json';
  static const String agentTimelineFileName = 'agent_timeline.json';
  static const String opencodePlanFileName = 'plan.md';
  static const String opencodeBackupsDirName = 'backups';
  static const String opencodeToolStateFileName = 'tool_state.json';

  String get filesPath => p.join(rootPath, filesDirName);
  String get chatPath => p.join(rootPath, chatDirName);
  String get metaPath => p.join(rootPath, metaDirName);
  String get opencodePath => p.join(rootPath, opencodeDirName);
  String get opencodeBackupsPath => p.join(opencodePath, opencodeBackupsDirName);

  Directory get root => Directory(rootPath);
  Directory get filesDirectory => Directory(filesPath);
  Directory get chatDirectory => Directory(chatPath);
  Directory get metaDirectory => Directory(metaPath);
  Directory get opencodeDirectory => Directory(opencodePath);
  Directory get opencodeBackupsDirectory => Directory(opencodeBackupsPath);

  File get projectFile => File(p.join(metaPath, projectFileName));
  File get settingsFile => File(p.join(metaPath, settingsFileName));
  File get chatHistoryFile => File(p.join(chatPath, chatHistoryFileName));
  File get agentTimelineFile => File(p.join(chatPath, agentTimelineFileName));
  File get opencodePlanFile => File(p.join(opencodePath, opencodePlanFileName));
  File get opencodeToolStateFile =>
      File(p.join(opencodePath, opencodeToolStateFileName));

  /// Project id = sandbox folder name.
  String get projectId => p.basename(rootPath);

  /// A short, human readable form of [rootPath] for the UI.
  String get displayRootPath => rootPath;

  /// Creates the sandbox sub-directories if needed.
  Future<void> ensure() async {
    await filesDirectory.create(recursive: true);
    await chatDirectory.create(recursive: true);
    await metaDirectory.create(recursive: true);
    await opencodeDirectory.create(recursive: true);
    await opencodeBackupsDirectory.create(recursive: true);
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
            modelId: defaultModelId,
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

  // --- Agent workspace: .opencode ------------------------------------------

  /// Reads the agent's plan document for this project.
  ///
  /// Returns `null` when the agent has not written a plan yet.
  Future<String?> readOpencodePlan() async {
    final File file = opencodePlanFile;
    if (!await file.exists()) {
      return null;
    }
    return file.readAsString();
  }

  /// Persists the agent's plan document.
  ///
  /// The plan lives in `.opencode/plan.md` so it survives across turns and is
  /// the same file the agent reads back when it wants to continue from a prior
  /// plan.
  Future<void> writeOpencodePlan(String content) async {
    await opencodeDirectory.create(recursive: true);
    await opencodePlanFile.writeAsString(content, flush: true);
  }

  /// Reads the agent's tool state for this project.
  ///
  /// Tool state is arbitrary JSON the agent may use to remember per-project
  /// context across calls (for example, a working set of files or a prior
  /// decision). Returns `null` when nothing has been stored yet.
  Future<Map<String, dynamic>?> readOpencodeToolState() async {
    final File file = opencodeToolStateFile;
    if (!await file.exists()) {
      return null;
    }
    return JsonStore(file).readObject();
  }

  /// Persists the agent's tool state for this project.
  Future<void> writeOpencodeToolState(Map<String, dynamic> state) async {
    await opencodeDirectory.create(recursive: true);
    await JsonStore(opencodeToolStateFile).writeObject(state);
  }

  // --- File backups --------------------------------------------------------

  /// A snapshot of a file before it was last modified, used for restore.
  ///
  /// Backups live in `.opencode/backups/<name>.bak` and are never exposed to
  /// the IDE file list. They are intentionally namespaced under `.opencode/`
  /// so they are part of the project but invisible to normal file browsing.
  static const int maxBackupsPerFile = 5;

  /// Backs up the current on-disk content of [relativePath] before it is
  /// changed.
  ///
  /// Keeps at most [maxBackupsPerFile] snapshots per file, oldest first.
  Future<void> backupFileBeforeWrite(String relativePath) async {
    final File file = resolveFile(relativePath);
    if (!await file.exists()) {
      return;
    }
    final String content = await file.readAsString();
    await opencodeBackupsDirectory.create(recursive: true);
    // Numbered versions keep every snapshot distinct: `note.txt.1.bak`,
    // `note.txt.2.bak`, ... Sorting lexically is not enough past 9, so parse the
    // counter and take the highest number instead.
    final String baseName = sanitizeRelativePath(relativePath);
    final List<String> existing = await _listBackupNames(baseName);
    int nextNumber = 1;
    for (final String name in existing) {
      final int? number = _backupVersionOf(name, baseName);
      if (number != null && number >= nextNumber) {
        nextNumber = number + 1;
      }
    }
    final File backup = File(
      p.join(opencodeBackupsPath, '$baseName.$nextNumber.bak'),
    );
    await backup.writeAsString(content, flush: true);
    // Rotate: keep the newest [maxBackupsPerFile] snapshots.
    while (existing.length + 1 > maxBackupsPerFile) {
      final String oldest = existing.removeAt(0);
      final File oldestFile = File(p.join(opencodeBackupsPath, oldest));
      if (await oldestFile.exists()) {
        await oldestFile.delete();
      }
    }
  }

  /// Returns the numeric version of a backup file, or null when it has none.
  static int? _backupVersionOf(String name, String baseName) {
    if (!name.startsWith('$baseName.') || !name.endsWith('.bak')) {
      return null;
    }
    final int start = baseName.length + 1;
    final int end = name.length - '.bak'.length;
    // Guard against a stale `notes.md.bak` written by an older build: the
    // counter would be empty and substring() would throw.
    if (end <= start) {
      return null;
    }
    return int.tryParse(name.substring(start, end));
  }

  /// Names of existing backups for [backupName], oldest version first.
  Future<List<String>> _listBackupNames(String baseName) async {
    final List<String> names = <String>[];
    if (!await opencodeBackupsDirectory.exists()) {
      return names;
    }
    for (final FileSystemEntity entity
        in opencodeBackupsDirectory.list(followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final String name = p.basename(entity.path);
      if (_backupVersionOf(name, baseName) == null) {
        continue;
      }
      names.add(name);
    }
    names.sort((String a, String b) =>
        _backupVersionOf(a, baseName)!.compareTo(_backupVersionOf(b, baseName)!));
    return names;
  }

  /// Restores the newest backup of [relativePath] into `files/`.
  ///
  /// Returns the restored [WorkspaceFile], or `null` when there is no backup
  /// for that path. The restored file keeps its original relative path.
  Future<WorkspaceFile?> restoreFileFromBackup(String relativePath) async {
    final String baseName = sanitizeRelativePath(relativePath);
    final List<String> names = await _listBackupNames(baseName);
    if (names.isEmpty) {
      return null;
    }
    final String newest = names.last;
    final File backup = File(p.join(opencodeBackupsPath, newest));
    if (!await backup.exists()) {
      return null;
    }
    final File target = resolveFile(relativePath);
    await target.parent.create(recursive: true);
    await target.writeAsString(await backup.readAsString(), flush: true);
    final FileStat stat = await target.stat();
    return WorkspaceFile(
      relativePath: sanitizeRelativePath(relativePath),
      sizeInBytes: stat.size,
      updatedAt: stat.modified,
    );
  }

  /// Lists every path that currently has a backup available.
  ///
  /// Returns the base relative paths (without the `.bak` suffix), so the UI
  /// can show "restore README.md" instead of internal backup names.
  Future<List<String>> listRestorablePaths() async {
    if (!await opencodeBackupsDirectory.exists()) {
      return const <String>[];
    }
    final Set<String> bases = <String>{};
    for (final FileSystemEntity entity
        in opencodeBackupsDirectory.list(followLinks: false)) {
      if (entity is! File) {
        continue;
      }
      final String name = p.basename(entity.path);
      if (!name.endsWith('.bak')) {
        continue;
      }
      // `notes.md.2.bak` → `notes.md`. Strip `.bak`, then split off `.2`.
      final String withoutSuffix = name.substring(0, name.length - 4);
      final int versionDot = withoutSuffix.lastIndexOf('.');
      if (versionDot <= 0) {
        continue;
      }
      final String version = withoutSuffix.substring(versionDot + 1);
      if (int.tryParse(version) == null) {
        continue;
      }
      bases.add(withoutSuffix.substring(0, versionDot));
    }
    final List<String> result = bases.toList();
    result.sort((String a, String b) =>
        a.toLowerCase().compareTo(b.toLowerCase()));
    return result;
  }

  /// Removes all backups for [relativePath].
  Future<void> clearBackupsFor(String relativePath) async {
    final String baseName = sanitizeRelativePath(relativePath);
    final List<String> names = await _listBackupNames(baseName);
    for (final String name in names) {
      final File file = File(p.join(opencodeBackupsPath, name));
      if (await file.exists()) {
        await file.delete();
      }
    }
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

  // --- Bulk file operations -----------------------------------------------

  /// Writes [content] to [relativePath], backing up any existing on-disk
  /// content first.
  ///
  /// This is the sandbox's preferred write path for agent tools: the backup is
  /// taken from the file that already exists on disk, not from whatever the
  /// caller claims is the "previous" content, so a restore always reflects
  /// reality.
  Future<WorkspaceFile> writeFileContentWithBackup(
    String relativePath,
    String content,
  ) async {
    await backupFileBeforeWrite(relativePath);
    return writeFileContent(relativePath, content);
  }

  @override
  String toString() => 'ProjectSandbox($rootPath)';
}
