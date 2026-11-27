import 'package:opencode/core/utils/formatters.dart';

/// A single file inside a project sandbox.
///
/// Instances are always *derived* from the project's own `files/` directory
/// (see `ProjectRepository.scanFiles`), never persisted separately — the file
/// system stays the single source of truth for counts and sizes.
class WorkspaceFile {
  const WorkspaceFile({
    required this.relativePath,
    required this.sizeInBytes,
    required this.updatedAt,
  });

  /// Path relative to the project's `files/` root, using `/` separators.
  final String relativePath;

  final int sizeInBytes;

  final DateTime updatedAt;

  /// File name including extension.
  String get name {
    final int index = relativePath.lastIndexOf('/');
    return index == -1 ? relativePath : relativePath.substring(index + 1);
  }

  /// Parent folder (`''` for files at the project root).
  String get directory {
    final int index = relativePath.lastIndexOf('/');
    return index == -1 ? '' : relativePath.substring(0, index);
  }

  /// Lowercase extension without the dot, or `null` when there is none.
  String? get extension {
    final String fileName = name;
    final int dot = fileName.lastIndexOf('.');
    if (dot <= 0 || dot == fileName.length - 1) {
      return null;
    }
    return fileName.substring(dot + 1).toLowerCase();
  }

  /// Whether the IDE can show this file with syntax-ish highlighting.
  bool get isCode {
    const Set<String> codeExtensions = <String>{
      'dart',
      'kt',
      'kts',
      'java',
      'js',
      'ts',
      'tsx',
      'jsx',
      'py',
      'go',
      'rs',
      'rb',
      'c',
      'cc',
      'cpp',
      'h',
      'cs',
      'swift',
      'sh',
      'yaml',
      'yml',
      'json',
      'toml',
      'xml',
      'html',
      'css',
      'scss',
      'md',
      'sql',
    };
    final String? ext = extension;
    return ext != null && codeExtensions.contains(ext);
  }

  String get sizeLabel => Formatters.bytes(sizeInBytes);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'path': relativePath,
        'size': sizeInBytes,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory WorkspaceFile.fromJson(Map<String, dynamic> json) => WorkspaceFile(
        relativePath: (json['path'] as String? ?? '').trim(),
        sizeInBytes: (json['size'] as num?)?.toInt() ?? 0,
        updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
            DateTime.now(),
      );

  @override
  String toString() => 'WorkspaceFile($relativePath, $sizeLabel)';
}
