import 'dart:convert';
import 'dart:io';

/// Minimal, dependency-free JSON persistence with atomic writes.
///
/// All app storage is plain JSON inside each project's sandbox, so a partially
/// written file can never corrupt a workspace: data is written to a temporary
/// sibling file and then renamed (atomic on Android's file system).
class JsonStore {
  const JsonStore(this.file);

  final File file;

  /// Reads a JSON object, returning `null` for missing/invalid content.
  Future<Map<String, dynamic>?> readObject() async {
    final Object? decoded = await _decode();
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    return null;
  }

  /// Reads a JSON array of objects (e.g. chat history).
  Future<List<Map<String, dynamic>>> readList() async {
    final Object? decoded = await _decode();
    if (decoded is! List) {
      return <Map<String, dynamic>>[];
    }
    final List<Map<String, dynamic>> items = <Map<String, dynamic>>[];
    for (final Object? entry in decoded) {
      if (entry is Map) {
        items.add(Map<String, dynamic>.from(entry));
      }
    }
    return items;
  }

  Future<void> writeObject(Map<String, dynamic> data) =>
      _writeAtomic(const JsonEncoder.withIndent('  ').convert(data));

  Future<void> writeList(List<Map<String, dynamic>> items) =>
      _writeAtomic(const JsonEncoder.withIndent('  ').convert(items));

  Future<bool> delete() async {
    try {
      if (await file.exists()) {
        await file.delete();
        return true;
      }
    } on FileSystemException {
      return false;
    }
    return false;
  }

  Future<bool> exists() => file.exists();

  Future<Object?> _decode() async {
    try {
      if (!await file.exists()) {
        return null;
      }
      final String raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return null;
      }
      return jsonDecode(raw);
    } on FileSystemException {
      return null;
    } on FormatException {
      // Corrupted file: treat as absent instead of crashing the workspace.
      return null;
    }
  }

  Future<void> _writeAtomic(String payload) async {
    await file.parent.create(recursive: true);
    final File temp = File('${file.path}.tmp');
    await temp.writeAsString(payload, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
  }
}
