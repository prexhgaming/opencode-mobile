/// Model catalog for the built-in engine, ported from zyn-api's
/// `catalog/discovery.js` and `proxy/model-failover.js`.
///
/// The list comes from the live catalog (`models.opencode.ai/api.json`) rather
/// than a hard-coded table, because upstream retires models regularly. A cached
/// copy keeps the app working offline, and the virtual `auto` model means a
/// client can always ask for "whatever has quota left" even with no catalog at
/// all — the router resolves it.
///
/// Model-id helpers live in `models/model_id.dart` and are re-exported here, so
/// engine callers need only one import.
library;

import 'dart:convert';
import 'dart:io';

import 'package:opencode/engine/opencode_fingerprint.dart';
import 'package:opencode/models/model_id.dart';

export 'package:opencode/models/model_id.dart'
    show defaultModelId, humanizeModelId, normalizeModelId;

/// Fetches the catalog document. Injected so tests need no network.
typedef CatalogFetcher = Future<String> Function(Uri uri);

/// The catalog document upstream publishes.
const String catalogUri = 'https://models.opencode.ai/api.json';

/// Ids that mean "pick whichever free model still has quota".
const Set<String> autoModelIds = <String>{'auto', 'free', 'auto-free', 'default'};

/// Models that are free but do **not** carry a `-free` suffix.
///
/// `big-pickle` is the one the upstream advertises as its free flagship. An
/// explicit list is unavoidable here: the id carries no hint, and guessing from
/// cost alone would have admitted every zero-cost preview model.
const Set<String> knownFreeModels = <String>{'big-pickle'};

/// Whether an id is a *candidate* free model.
///
/// This is only the naming half of the check. [EngineCatalog.parse] also
/// requires a zero cost, a non-deprecated status and tool support, because a
/// `-free` id alone is not proof: upstream has shipped deprecated free models
/// and paid models whose id ended in `-free`.
bool looksFreeModelId(String id) {
  final String lower = id.trim().toLowerCase();
  if (lower.isEmpty) {
    return false;
  }
  return knownFreeModels.contains(lower) || lower.endsWith('-free');
}

/// Advertised through `/v1/models`, appended last so a client that blindly picks
/// the first entry keeps its previous model.
const Map<String, dynamic> autoModelEntry = <String, dynamic>{
  'id': 'auto',
  'object': 'model',
  'created': 1700000000,
  'owned_by': 'opencode',
  'permission': <dynamic>[],
  'context_window': 200000,
  'max_tokens': 32000,
  'reasoning': false,
  'description':
      'Auto-selects any OpenCode free model whose quota is not exhausted; fails '
      'over to the next free model on a quota 429.',
};

bool isAutoModel(String modelId) =>
    autoModelIds.contains(modelId.trim().toLowerCase());

/// One usable free model.
class CatalogModel {
  const CatalogModel({
    required this.id,
    required this.name,
    required this.contextWindow,
    required this.maxTokens,
    required this.reasoning,
    this.family,
  });

  final String id;
  final String name;
  final int contextWindow;
  final int maxTokens;
  final bool reasoning;
  final String? family;

  /// The OpenAI-shaped entry `/v1/models` returns.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'object': 'model',
        'created': 1700000000,
        'owned_by': 'opencode',
        'permission': <dynamic>[],
        'context_window': contextWindow,
        'max_tokens': maxTokens,
        'reasoning': reasoning,
        'name': name,
      };
}

/// A parsed catalog: the free models plus the upstream chat endpoint it named.
class EngineCatalog {
  const EngineCatalog({
    required this.models,
    this.chatBaseUrl,
    this.fetchedAt,
  });

  const EngineCatalog.empty()
      : models = const <CatalogModel>[],
        chatBaseUrl = null,
        fetchedAt = null;

  final List<CatalogModel> models;

  /// `https://opencode.ai/zen/v1` from the catalog document, when trusted.
  final String? chatBaseUrl;

  final DateTime? fetchedAt;

  bool get isEmpty => models.isEmpty;

  List<String> get freeModelIds =>
      models.map((CatalogModel model) => model.id).toList(growable: false);

  /// `/v1/models` payload: the real models, then `auto`.
  List<Map<String, dynamic>> get modelEntries => <Map<String, dynamic>>[
        for (final CatalogModel model in models) model.toJson(),
        Map<String, dynamic>.of(autoModelEntry),
      ];

  CatalogModel? byId(String id) {
    for (final CatalogModel model in models) {
      if (model.id == id) {
        return model;
      }
    }
    return null;
  }

  /// Parses the upstream document.
  ///
  /// A model is usable when it costs nothing, is not deprecated and still
  /// supports tool calls — the same three conditions zyn-api applies, because a
  /// model that cannot call tools is useless to an agent.
  static EngineCatalog parse(Object? json) {
    if (json is! Map) {
      return const EngineCatalog.empty();
    }
    final Object? opencode = json['opencode'];
    if (opencode is! Map) {
      return const EngineCatalog.empty();
    }

    String? chatBase;
    final Object? rawApi = opencode['api'];
    if (rawApi is String) {
      final String api = rawApi.replaceAll(RegExp(r'/+$'), '');
      // Only trust an opencode.ai endpoint: the base URL arrives from the
      // network, and pointing the engine at an arbitrary host would send the
      // user's prompts somewhere they never agreed to.
      if (RegExp(r'^https://([a-z0-9-]+\.)*opencode\.ai(/|$)', caseSensitive: false)
          .hasMatch(api)) {
        chatBase = api;
      }
    }

    final Object? rawModels = opencode['models'];
    if (rawModels is! Map) {
      return EngineCatalog(models: const <CatalogModel>[], chatBaseUrl: chatBase);
    }

    final List<CatalogModel> models = <CatalogModel>[];
    for (final MapEntry<Object?, Object?> entry in rawModels.entries) {
      final String id = '${entry.key}';
      final Object? raw = entry.value;
      if (raw is! Map) {
        continue;
      }
      final Object? cost = raw['cost'];
      final bool zeroCost = cost is Map &&
          _number(cost['input']) == 0 &&
          _number(cost['output']) == 0;
      final bool deprecated = raw['status'] == 'deprecated';
      final bool usable = raw['tool_call'] != false;
      // Four independent gates. The id gate is what keeps paid models out
      // (`claude-*`, `gpt-*`, `gemini-*` are all zero-priced in some fields of
      // the document but bill per token); the cost gate is what keeps a paid
      // model out even if its id happens to end in `-free`.
      if (!looksFreeModelId(id) || !zeroCost || deprecated || !usable) {
        continue;
      }
      // Responses-only models are excluded: the app speaks chat-completions, and
      // silently routing one down the responses path would break it.
      if (opencodeResponsesModels.contains(id) || id.contains('muse-spark')) {
        continue;
      }
      final Object? limit = raw['limit'];
      final int context = limit is Map ? _number(limit['context']) : 0;
      final int output = limit is Map ? _number(limit['output']) : 0;
      final Object? name = raw['name'];
      final Object? family = raw['family'];
      models.add(
        CatalogModel(
          id: id,
          name: name is String && name.trim().isNotEmpty ? name.trim() : id,
          contextWindow: context > 0 ? context : 128000,
          maxTokens: output > 0 ? output : 32000,
          reasoning: raw['reasoning'] == true,
          family: family is String && family.trim().isNotEmpty ? family.trim() : null,
        ),
      );
    }

    models.sort((CatalogModel a, CatalogModel b) => a.id.compareTo(b.id));
    return EngineCatalog(
      models: models,
      chatBaseUrl: chatBase,
      fetchedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toCacheJson() => <String, dynamic>{
        'fetchedAt': (fetchedAt ?? DateTime.now()).toIso8601String(),
        'chatBaseUrl': chatBaseUrl,
        'models': <Map<String, dynamic>>[
          for (final CatalogModel model in models)
            <String, dynamic>{
              'id': model.id,
              'name': model.name,
              'contextWindow': model.contextWindow,
              'maxTokens': model.maxTokens,
              'reasoning': model.reasoning,
              'family': model.family,
            },
        ],
      };

  static EngineCatalog fromCacheJson(Object? json) {
    if (json is! Map) {
      return const EngineCatalog.empty();
    }
    final Object? rawModels = json['models'];
    final List<CatalogModel> models = <CatalogModel>[];
    if (rawModels is List) {
      for (final Object? raw in rawModels) {
        if (raw is! Map) {
          continue;
        }
        final Object? id = raw['id'];
        if (id is! String || id.isEmpty) {
          continue;
        }
        // Re-validate on the way in from disk. A cache written by an older build
        // (or hand-edited) is not trustworthy, and this is exactly how paid
        // Claude models used to reappear in the free list: `parse` filtered them,
        // `fromCacheJson` did not.
        if (!looksFreeModelId(id)) {
          continue;
        }
        final Object? name = raw['name'];
        models.add(
          CatalogModel(
            id: id,
            name: name is String ? name : id,
            contextWindow: _number(raw['contextWindow']),
            maxTokens: _number(raw['maxTokens']),
            reasoning: raw['reasoning'] == true,
            family: raw['family'] is String ? raw['family'] as String : null,
          ),
        );
      }
    }
    final Object? fetchedAt = json['fetchedAt'];
    final Object? chatBase = json['chatBaseUrl'];
    return EngineCatalog(
      models: models,
      chatBaseUrl: chatBase is String ? chatBase : null,
      fetchedAt: fetchedAt is String ? DateTime.tryParse(fetchedAt) : null,
    );
  }

  /// Cached copy if it is still fresh, otherwise a fresh fetch.
  ///
  /// A network failure falls back to the stale cache rather than an empty list,
  /// and an empty result is survivable: `auto` still resolves server-side.
  static Future<EngineCatalog> load({
    required File cacheFile,
    required CatalogFetcher fetch,
    Duration ttl = const Duration(hours: 6),
  }) async {
    EngineCatalog cached = const EngineCatalog.empty();
    try {
      if (cacheFile.existsSync()) {
        cached = fromCacheJson(jsonDecode(await cacheFile.readAsString()));
      }
    } on Object {
      cached = const EngineCatalog.empty();
    }

    final DateTime? fetchedAt = cached.fetchedAt;
    if (cached.models.isNotEmpty &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < ttl) {
      return cached;
    }

    try {
      final String body = await fetch(Uri.parse(catalogUri));
      final EngineCatalog fresh = parse(jsonDecode(body));
      if (fresh.models.isEmpty) {
        return cached;
      }
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsString(jsonEncode(fresh.toCacheJson()));
      return fresh;
    } on Object {
      return cached;
    }
  }
}

/// Round-robin cursor, so concurrent requests spread across free models instead
/// of all hammering the first one into a quota wall.
int _rotation = 0;

/// Ordered models to try for one request.
///
/// `auto` walks the free models that are not in cooldown; a named model is tried
/// first and then falls back to the others, because a quota refusal is metered
/// per model and says nothing about the rest.
List<String> planModelAttempts(
  String requestedModel, {
  required List<String> freeModels,
  required int max,
  required bool Function(String modelId) inCooldown,
}) {
  final int cap = max < 1 ? 1 : max;
  final List<String> healthy = freeModels
      .where((String id) => !inCooldown(id))
      .toList(growable: false);

  if (isAutoModel(requestedModel)) {
    if (healthy.isEmpty) {
      return const <String>[];
    }
    _rotation = _rotation % healthy.length;
    final List<String> ordered = <String>[
      ...healthy.sublist(_rotation),
      ...healthy.sublist(0, _rotation),
    ];
    _rotation = (_rotation + 1) % healthy.length;
    return ordered.take(cap).toList(growable: false);
  }

  final List<String> ordered = <String>[
    requestedModel,
    ...healthy.where((String id) => id != requestedModel),
  ];
  return ordered.take(cap).toList(growable: false);
}

/// Test hook: reset the rotation cursor.
void resetRotationForTest() => _rotation = 0;

int _number(Object? value) {
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value.trim()) ?? 0;
  }
  return 0;
}
