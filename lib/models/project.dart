import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/models/model_id.dart';
import 'package:opencode/models/project_branch.dart';
import 'package:opencode/models/workspace_file.dart';

/// A single, fully isolated project workspace.
///
/// The project is an *aggregate*: identity and configuration come from the
/// project's own `meta/project.json`, while [files] are always derived from the
/// project's `files/` directory by the repository. Nothing here is shared
/// between projects — each instance owns exactly one sandbox root ([rootPath]).
class Project {
  const Project({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    required this.modelId,
    this.branches = const <ProjectBranch>[],
    this.files = const <WorkspaceFile>[],
    this.rootPath = '',
  });

  /// Stable, file-system safe identifier. Also the sandbox folder name.
  final String id;

  final String name;

  final DateTime createdAt;

  final DateTime updatedAt;

  /// Id of the model this project talks to, e.g. `big-pickle` or `auto`.
  final String modelId;

  final List<ProjectBranch> branches;

  /// Files inside this project's `files/` directory (never another project's).
  final List<WorkspaceFile> files;

  /// Absolute path of this project's sandbox root.
  ///
  /// Runtime-only: rebuilt on every launch from the app documents directory, so
  /// a restored backup can never point at a stale location.
  final String rootPath;

  // --- Derived values used by the dashboard --------------------------------
  int get fileCount => files.length;

  int get branchCount => branches.length;

  int get sizeInBytes {
    int total = 0;
    for (final WorkspaceFile file in files) {
      total += file.sizeInBytes;
    }
    return total;
  }

  String get sizeLabel => Formatters.bytes(sizeInBytes);

  String get fileSummary => Formatters.fileCount(fileCount);

  String get branchSummary => Formatters.branchCount(branchCount);

  String get updatedLabel => Formatters.relativeTime(updatedAt);

  /// A project with no files counts as *empty* (dashboard `Empty` tab).
  bool get isEmpty => files.isEmpty;

  /// Display name for [modelId], derived from the id itself.
  String get modelLabel => humanizeModelId(modelId);

  ProjectBranch? get primaryBranch {
    for (final ProjectBranch branch in branches) {
      if (branch.isPrimary) {
        return branch;
      }
    }
    return branches.isEmpty ? null : branches.first;
  }

  /// Single letter used in compact avatars.
  String get initial {
    final String trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
  }

  List<WorkspaceFile> get sortedFiles {
    final List<WorkspaceFile> sorted = List<WorkspaceFile>.of(files);
    sorted.sort(
      (WorkspaceFile a, WorkspaceFile b) =>
          a.relativePath.toLowerCase().compareTo(b.relativePath.toLowerCase()),
    );
    return sorted;
  }

  Project copyWith({
    String? name,
    DateTime? updatedAt,
    String? modelId,
    List<ProjectBranch>? branches,
    List<WorkspaceFile>? files,
    String? rootPath,
  }) =>
      Project(
        id: id,
        name: name ?? this.name,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        modelId: modelId ?? this.modelId,
        branches: branches ?? this.branches,
        files: files ?? this.files,
        rootPath: rootPath ?? this.rootPath,
      );

  /// Persisted representation. [files] and [rootPath] are intentionally absent.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'modelId': modelId,
        'branches': branches.map((ProjectBranch b) => b.toJson()).toList(),
      };

  factory Project.fromJson(Map<String, dynamic> json) {
    final List<ProjectBranch> branches = <ProjectBranch>[];
    final Object? rawBranches = json['branches'];
    if (rawBranches is List) {
      for (final Object? entry in rawBranches) {
        if (entry is Map) {
          branches.add(
            ProjectBranch.fromJson(Map<String, dynamic>.from(entry)),
          );
        }
      }
    }
    final DateTime createdAt =
        DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now();
    return Project(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled project',
      createdAt: createdAt,
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? createdAt,
      modelId: normalizeModelId(json['modelId'] as String?),
      branches: branches,
    );
  }

  @override
  String toString() => 'Project($id, $name, $fileSummary, $sizeLabel)';
}
