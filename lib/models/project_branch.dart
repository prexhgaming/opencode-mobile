/// A branch (workspace lineage) belonging to a single project.
///
/// Every project starts with one primary branch, which is why a freshly
/// created project already reports `1 branch` while having zero files.
class ProjectBranch {
  const ProjectBranch({
    required this.id,
    required this.name,
    required this.createdAt,
    this.isPrimary = false,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final bool isPrimary;

  /// Name of the branch every project is created with.
  static const String primaryName = 'main';

  /// Creates the default branch for a new project.
  factory ProjectBranch.primary({DateTime? createdAt}) {
    final DateTime stamp = createdAt ?? DateTime.now();
    return ProjectBranch(
      id: 'br_${stamp.microsecondsSinceEpoch.toRadixString(36)}',
      name: primaryName,
      createdAt: stamp,
      isPrimary: true,
    );
  }

  ProjectBranch copyWith({String? name, bool? isPrimary}) => ProjectBranch(
        id: id,
        name: name ?? this.name,
        createdAt: createdAt,
        isPrimary: isPrimary ?? this.isPrimary,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'isPrimary': isPrimary,
      };

  factory ProjectBranch.fromJson(Map<String, dynamic> json) => ProjectBranch(
        id: json['id'] as String? ?? 'br_unknown',
        name: json['name'] as String? ?? primaryName,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        isPrimary: json['isPrimary'] as bool? ?? false,
      );

  @override
  String toString() => 'ProjectBranch($name${isPrimary ? ', primary' : ''})';
}
