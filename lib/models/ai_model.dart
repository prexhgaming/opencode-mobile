/// Catalogue of the AI models a project can be configured with.
///
/// The label is shown as a small rounded pill on every project card, so the
/// list stays deliberately short and vendor neutral. Wiring a real backend is
/// a later step — the catalogue only describes the *configuration*.
class AiModel {
  const AiModel({
    required this.id,
    required this.label,
    required this.description,
    required this.contextLabel,
  });

  /// Stable identifier persisted in `meta/project.json`.
  final String id;

  /// Human readable name, e.g. `Opencode Balanced`.
  final String label;

  /// One-line explanation shown in the settings picker.
  final String description;

  /// Rough context/speed hint shown as a secondary chip.
  final String contextLabel;

  static const AiModel fast = AiModel(
    id: 'opencode-fast',
    label: 'Opencode Fast',
    description: 'Snappy replies for quick edits and small files.',
    contextLabel: 'light',
  );

  static const AiModel balanced = AiModel(
    id: 'opencode-balanced',
    label: 'Opencode Balanced',
    description: 'Default choice for everyday project work.',
    contextLabel: 'standard',
  );

  static const AiModel reasoning = AiModel(
    id: 'opencode-reasoning',
    label: 'Opencode Reasoning',
    description: 'Slower, deeper analysis for refactors and debugging.',
    contextLabel: 'deep',
  );

  static const List<AiModel> catalog = <AiModel>[fast, balanced, reasoning];

  /// Default model for new projects and for the app settings.
  static const String fallbackId = 'opencode-balanced';

  /// Resolves an id (possibly unknown or `null`) to a catalogue entry.
  static AiModel resolve(String? id) {
    for (final AiModel model in catalog) {
      if (model.id == id) {
        return model;
      }
    }
    return catalog.firstWhere(
      (AiModel model) => model.id == fallbackId,
      orElse: () => catalog.first,
    );
  }

  /// Convenience for the project card pill.
  static String labelFor(String? id) => resolve(id).label;

  /// `Opencode Balanced` -> `Balanced` (used on narrow layouts).
  String get shortLabel {
    const String prefix = 'Opencode ';
    return label.startsWith(prefix) ? label.substring(prefix.length) : label;
  }

  @override
  String toString() => 'AiModel($id)';
}
