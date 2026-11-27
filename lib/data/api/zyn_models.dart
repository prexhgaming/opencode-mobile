/// Model, health and usage payloads of the zyn-api engine.
///
/// Field names follow zyn-api's OpenAI-compatible responses exactly (see
/// `src/router.js`): `/v1/models` returns `id`, `owned_by`, `context_window`,
/// `max_tokens` and `reasoning`; `/health` returns `status`, `version`,
/// `runtime` and `models`.
library;

/// Coerces JSON numbers, and numeric strings, to `int?` without throwing.
int? _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value.trim());
  }
  return null;
}

String? _asString(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// A model advertised by `GET /v1/models`.
class ZynModel {
  const ZynModel({
    required this.id,
    this.ownedBy = 'opencode',
    this.contextWindow,
    this.maxTokens,
    this.reasoning = false,
  });

  /// Identifier sent back as the request's `model` field.
  final String id;

  /// `opencode`, `kilocode` — zyn-api's `owned_by`.
  final String ownedBy;

  /// Context window in tokens, when the engine reports one.
  final int? contextWindow;

  /// Maximum output tokens, when the engine reports one.
  final int? maxTokens;

  /// Whether the model emits reasoning/thinking deltas.
  final bool reasoning;

  factory ZynModel.fromJson(Map<String, dynamic> json) => ZynModel(
        id: _asString(json['id']) ?? '',
        ownedBy: _asString(json['owned_by']) ?? 'opencode',
        contextWindow: _asInt(json['context_window']),
        maxTokens: _asInt(json['max_tokens']),
        reasoning: json['reasoning'] == true,
      );

  /// zyn-api appends an `auto` entry that delegates model choice to the router.
  bool get isAuto => id == 'auto';

  String get providerLabel => ownedBy == 'kilocode' ? 'KiloCode' : 'OpenCode';

  /// `Opencode · 262K ctx · reasoning` — used as the picker's secondary line.
  String get detailLabel {
    final List<String> parts = <String>[providerLabel];
    final int? ctx = contextWindow;
    if (ctx != null && ctx > 0) {
      parts.add(ctx >= 1000 ? '${(ctx / 1000).round()}K ctx' : '$ctx ctx');
    }
    if (reasoning) {
      parts.add('reasoning');
    }
    return parts.join(' · ');
  }

  /// `deepseek-v4.1-flash` — the id without its provider suffix, for chips.
  String get shortLabel {
    String value = id;
    const List<String> suffixes = <String>[':free', '-free'];
    for (final String suffix in suffixes) {
      if (value.endsWith(suffix)) {
        value = value.substring(0, value.length - suffix.length);
      }
    }
    final int slash = value.lastIndexOf('/');
    if (slash != -1 && slash < value.length - 1) {
      value = value.substring(slash + 1);
    }
    return value;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'owned_by': ownedBy,
        if (contextWindow != null) 'context_window': contextWindow,
        if (maxTokens != null) 'max_tokens': maxTokens,
        'reasoning': reasoning,
      };
}

/// Response of the public `GET /health` probe.
class ZynHealth {
  const ZynHealth({
    this.status = 'ok',
    this.version = '',
    this.runtime = '',
    this.modelCount = 0,
  });

  final String status;
  final String version;
  final String runtime;
  final int modelCount;

  factory ZynHealth.fromJson(Map<String, dynamic> json) => ZynHealth(
        status: _asString(json['status']) ?? 'unknown',
        version: _asString(json['version']) ?? '',
        runtime: _asString(json['runtime']) ?? '',
        // zyn-api reports the count twice under both of these names.
        modelCount: _asInt(json['modelsCount']) ?? _asInt(json['models']) ?? 0,
      );

  bool get isOk => status.toLowerCase() == 'ok';

  /// `zyn-api 1.6.0 · node/v20.11.0 · 19 models`
  String get summary {
    final List<String> parts = <String>[
      if (version.isNotEmpty) 'zyn-api $version',
      if (runtime.isNotEmpty) runtime,
      '$modelCount model${modelCount == 1 ? '' : 's'}',
    ];
    return parts.join(' · ');
  }
}

/// Token accounting reported on the final streamed chunk.
class ZynUsage {
  const ZynUsage({
    required this.promptTokens,
    required this.completionTokens,
    required this.totalTokens,
  });

  final int promptTokens;
  final int completionTokens;
  final int totalTokens;

  static ZynUsage? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      return null;
    }
    return ZynUsage(
      promptTokens: _asInt(value['prompt_tokens']) ?? 0,
      completionTokens: _asInt(value['completion_tokens']) ?? 0,
      totalTokens: _asInt(value['total_tokens']) ?? 0,
    );
  }
}
