import 'package:flutter/foundation.dart';
import 'package:opencode/data/repositories/project_repository.dart';
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/chat_message.dart';
import 'package:opencode/models/project.dart';
import 'package:opencode/models/workspace_file.dart';

/// Which subset of the project list the dashboard shows.
enum ProjectFilter { all, empty }

/// Single source of truth for the project list.
///
/// Every mutation (create / delete / rename / model change / file change) goes
/// through the repository and then updates [_projects], so the counters in the
/// toolbar, the filter tabs and the cards are always consistent.
class ProjectProvider extends ChangeNotifier {
  ProjectProvider(this._repository);

  final ProjectRepository _repository;

  List<Project> _projects = <Project>[];
  ProjectFilter _filter = ProjectFilter.all;
  bool _isLoading = true;
  String? _errorMessage;
  bool _disposed = false;

  List<Project> get projects => List<Project>.unmodifiable(_projects);

  ProjectFilter get filter => _filter;

  bool get isLoading => _isLoading;

  String? get errorMessage => _errorMessage;

  /// Absolute root shared by all sandboxes (each project has a child folder).
  String get workspacesRootPath => _repository.workspacesRootPath;

  // --- Counters shown on the dashboard ------------------------------------
  int get totalCount => _projects.length;

  /// Projects without any file.
  int get emptyCount {
    int count = 0;
    for (final Project project in _projects) {
      if (project.isEmpty) {
        count++;
      }
    }
    return count;
  }

  int get populatedCount => totalCount - emptyCount;

  List<Project> get visibleProjects {
    if (_filter == ProjectFilter.empty) {
      return _projects
          .where((Project project) => project.isEmpty)
          .toList(growable: false);
    }
    return List<Project>.unmodifiable(_projects);
  }

  int countFor(ProjectFilter filter) =>
      filter == ProjectFilter.empty ? emptyCount : totalCount;

  Project? byId(String projectId) {
    for (final Project project in _projects) {
      if (project.id == projectId) {
        return project;
      }
    }
    return null;
  }

  // --- Loading / mutation --------------------------------------------------

  Future<void> load() async {
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();
    try {
      _projects = await _repository.loadAll();
    } catch (error) {
      _projects = <Project>[];
      _errorMessage = 'Could not read the workspace directory.\n$error';
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  void setFilter(ProjectFilter filter) {
    if (_filter == filter) {
      return;
    }
    _filter = filter;
    _safeNotify();
  }

  /// Re-reads the project list from disk without showing the loading state.
  ///
  /// Agent tools write through the sandbox, not through this provider, so the
  /// in-memory list — and with it the IDE file tree and the counters — is stale
  /// the moment a turn ends. Refreshing is what makes those writes visible
  /// without a second copy of the workspace anywhere.
  Future<void> refresh() async {
    try {
      _projects = await _repository.loadAll();
      _safeNotify();
    } on Object {
      // Keep the list we already have: a transient scan failure must not clear
      // the dashboard or the IDE tree.
    }
  }

  /// Creates an isolated project and returns it (already in the list).
  Future<Project> createProject({required String name, String? modelId}) async {
    final Project created = await _repository.create(
      name: name,
      modelId: modelId,
    );
    _projects = <Project>[created, ..._projects];
    _safeNotify();
    return created;
  }

  Future<void> deleteProject(String projectId) async {
    await _repository.delete(projectId);
    _projects = _projects
        .where((Project project) => project.id != projectId)
        .toList(growable: true);
    _safeNotify();
  }

  Future<void> renameProject(String projectId, String name) async {
    _replace(await _repository.rename(projectId, name));
  }

  Future<void> setProjectModel(String projectId, String modelId) async {
    _replace(await _repository.updateModel(projectId, modelId));
  }

  /// Re-reads a single project's metadata + file list from its sandbox.
  Future<void> refreshProject(String projectId) async {
    final Project? refreshed = await _repository.findById(projectId);
    if (refreshed == null) {
      _projects = _projects
          .where((Project project) => project.id != projectId)
          .toList(growable: true);
      _safeNotify();
      return;
    }
    _replace(refreshed);
  }

  // --- Project scoped chat -------------------------------------------------

  Future<List<ChatMessage>> loadChat(String projectId) =>
      _repository.loadChat(projectId);

  Future<void> saveChat(String projectId, List<ChatMessage> messages) =>
      _repository.saveChat(projectId, messages);

  // --- Project scoped agent timeline --------------------------------------

  Future<List<AgentEvent>> loadAgentTimeline(String projectId) =>
      _repository.loadAgentTimeline(projectId);

  Future<void> saveAgentTimeline(String projectId, List<AgentEvent> events) =>
      _repository.saveAgentTimeline(projectId, events);

  /// The sandbox the agent is allowed to work in. Handing out a sandbox (rather
  /// than a path) is what keeps tool access inside one project.
  ProjectSandbox sandboxFor(String projectId) =>
      _repository.sandboxFor(projectId);

  // --- Project scoped files ------------------------------------------------

  Future<String> readFile(String projectId, String relativePath) =>
      _repository.readFile(projectId, relativePath);

  Future<WorkspaceFile> createFile(
    String projectId, {
    required String relativePath,
    String content = '',
  }) async {
    final WorkspaceFile file = await _repository.writeFile(
      projectId,
      relativePath: relativePath,
      content: content,
    );
    await refreshProject(projectId);
    return file;
  }

  Future<void> deleteFile(String projectId, String relativePath) async {
    await _repository.deleteFile(projectId, relativePath);
    await refreshProject(projectId);
  }

  Future<Map<String, dynamic>> loadProjectSettings(String projectId) =>
      _repository.loadProjectSettings(projectId);

  // --- Agent workspace (.opencode) ---------------------------------------

  Future<String?> readOpencodePlan(String projectId) =>
      _repository.readOpencodePlan(projectId);

  Future<void> writeOpencodePlan(String projectId, String content) async =>
      _repository.writeOpencodePlan(projectId, content);

  Future<Map<String, dynamic>?> readOpencodeToolState(String projectId) =>
      _repository.readOpencodeToolState(projectId);

  Future<void> writeOpencodeToolState(
          String projectId, Map<String, dynamic> state) async =>
      _repository.writeOpencodeToolState(projectId, state);

  Future<List<String>> listRestorablePaths(String projectId) =>
      _repository.listRestorablePaths(projectId);

  Future<WorkspaceFile?> restoreFileFromBackup(
          String projectId, String relativePath) async =>
      _repository.restoreFileFromBackup(projectId, relativePath);

  Future<void> clearBackupsFor(String projectId, String relativePath) async =>
      _repository.clearBackupsFor(projectId, relativePath);

  // --- Backup-aware writes -----------------------------------------------

  Future<WorkspaceFile> createFileWithBackup(
    String projectId, {
    required String relativePath,
    required String content,
  }) async {
    final WorkspaceFile file = await _repository.writeFileWithBackup(
      projectId,
      relativePath: relativePath,
      content: content,
    );
    await refreshProject(projectId);
    return file;
  }

  void _replace(Project project) {
    final List<Project> next = <Project>[
      for (final Project existing in _projects)
        if (existing.id == project.id) project else existing,
    ];
    next.sort((Project a, Project b) => b.updatedAt.compareTo(a.updatedAt));
    _projects = next;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
