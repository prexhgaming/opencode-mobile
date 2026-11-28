/// Model ids the app shares between persistence, the engine and the UI.
///
/// This lives in `models/` rather than next to the engine so a persisted
/// [Project] never has to import `dart:io` just to know its default model.
library;

/// The model new projects start on.
///
/// `big-pickle` is the free flagship the upstream advertises. It carries no
/// `-free` suffix, so it cannot be recognised by name alone and has to be named
/// here explicitly. One constant means a project created on one screen and a
/// request forwarded by the engine can never disagree about the default.
const String defaultModelId = 'big-pickle';

/// Human-readable name for a model id, e.g. `big-pickle` → `Big Pickle`.
///
/// The catalog ships a proper `name`, but the UI also has to label an id it only
/// knows as a string (a saved project, a streamed `model` field), and both paths
/// must look the same.
String humanizeModelId(String id) {
  final String base = id.trim();
  if (base.isEmpty) {
    return 'Auto';
  }
  final String lower = base.toLowerCase();
  final String stripped =
      lower.endsWith('-free') ? base.substring(0, base.length - 5) : base;
  final List<String> words = stripped
      .split(RegExp(r'[-_\s]+'))
      .where((String word) => word.isNotEmpty)
      .map(
        (String word) => word.length == 1
            ? word.toUpperCase()
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .toList(growable: false);
  return words.isEmpty ? base : words.join(' ');
}

/// Normalises a persisted model id.
///
/// A blank id (a project written by an older build, or a damaged descriptor)
/// becomes [defaultModelId] instead of an empty string that would reach the
/// engine and be rejected.
String normalizeModelId(String? id) {
  final String trimmed = id?.trim() ?? '';
  return trimmed.isEmpty ? defaultModelId : trimmed;
}
