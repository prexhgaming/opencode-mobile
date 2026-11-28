import 'dart:convert';

/// Tool aliasing, history repair and alias restoration — ported from zyn-api's
/// `adapters/opencode-zen.js` and `proxy/stream.js`.
///
/// The point of this layer is that the app declares the real OpenCode tool names
/// (`read`, `shell`, `write`, …). Upstream only accepts those names on tools it
/// expects, so a colliding name is aliased on the wire and restored on the way
/// back. Restoring happens per SSE line, which is why it lives here next to the
/// aliaser that produced the map.
library;

/// Real OpenCode tool names; a caller tool with one of these is aliased `_pi`.
const Set<String> opencodeToolNames = <String>{
  'read',
  'shell',
  'bash',
  'glob',
  'grep',
  'edit',
  'write',
  'patch',
  'webfetch',
  'websearch',
  'question',
  'skill',
  'subagent',
  'todowrite',
  'mcp-resource',
  'opencode',
};

/// The two tools whose exact schemas make the request look like OpenCode's.
const List<String> opencodeFingerprintTools = <String>['read', 'shell'];

/// `function.name` for chat-shaped tools, `name` for responses-shaped ones.
String toolNameOf(Object? tool) {
  if (tool is! Map) {
    return '';
  }
  final Object? function = tool['function'];
  final Object? raw = tool['name'] is String
      ? tool['name']
      : (function is Map && function['name'] is String ? function['name'] : null);
  return raw is String ? raw.trim() : '';
}

/// Builds the wire→caller alias function shared by both fingerprint paths.
///
/// A wire name must never collide with a name the caller already uses: on the
/// way back the wire name is mapped to the *caller's* tool, so an alias that
/// shadowed a real caller tool would rewrite that tool's own calls.
String Function(String name, String lower) _aliasPicker(Set<String> taken) {
  int seq = 0;
  return (String name, String lower) {
    String candidate;
    if (opencodeToolNames.contains(lower)) {
      candidate = '${name}_pi';
      while (taken.contains(candidate)) {
        candidate += '_pi';
      }
    } else {
      do {
        candidate = seq == 0 ? 'run_terminal_command' : 'run_command_${seq + 1}';
        seq++;
      } while (taken.contains(candidate));
    }
    taken.add(candidate);
    return candidate;
  };
}

bool _isGated(String lower) =>
    opencodeToolNames.contains(lower) || lower.contains('terminal');

/// Renames caller tools that collide with OpenCode's, and returns wire→caller.
///
/// `tool_choice` is rewritten too: it names a tool the *caller* declared, so a
/// forced choice would name something upstream cannot find once the tool was
/// aliased.
Map<String, String> aliasChatTools(
  Map<String, dynamic> body,
  List<Map<String, dynamic>> exactTools,
) {
  final Object? rawTools = body['tools'];
  final List<dynamic> tools =
      rawTools is List ? List<dynamic>.of(rawTools) : <dynamic>[];
  final Map<String, String> wireToCaller = <String, String>{};

  final List<String> declared = tools
      .map((Object? tool) => toolNameOf(tool))
      .where((String name) => name.isNotEmpty)
      .toList(growable: false);
  final String Function(String, String) pickAlias = _aliasPicker(
    declared.toSet(),
  );

  body['tools'] = tools.map<Object?>((Object? tool) {
    final String name = toolNameOf(tool);
    if (name.isEmpty || tool is! Map) {
      return tool;
    }
    final String lower = name.toLowerCase();
    if (!_isGated(lower)) {
      return tool;
    }
    final String alias = pickAlias(name, lower);
    wireToCaller[alias] = name;
    final Map<String, dynamic> cloned = Map<String, dynamic>.of(
      tool.cast<String, dynamic>(),
    );
    final Object? function = cloned['function'];
    if (function is Map) {
      cloned['function'] = <String, dynamic>{
        ...function.cast<String, dynamic>(),
        'name': alias,
      };
    } else if (cloned['name'] is String) {
      cloned['name'] = alias;
    }
    return cloned;
  }).toList(growable: true);

  // Append the exact schemas only to satisfy the fingerprint. They are
  // deliberately absent from the alias map: the caller never declared them, so
  // there is nothing to restore to, and a call to one is forwarded unchanged.
  final Set<String> present = <String>{
    for (final Object? tool in (body['tools'] as List<dynamic>))
      if (toolNameOf(tool).isNotEmpty) toolNameOf(tool),
  };
  for (final Map<String, dynamic> exact in exactTools) {
    final Object? function = exact['function'];
    final String name =
        function is Map && function['name'] is String ? function['name'] as String : '';
    if (name.isEmpty || present.contains(name)) {
      continue;
    }
    (body['tools'] as List<dynamic>).add(_deepCopy(exact));
  }

  _rewriteToolChoice(body, wireToCaller);
  return wireToCaller;
}

/// Responses-path variant: tools are flat (`{type, name, parameters}`).
Map<String, String> aliasResponsesTools(
  Map<String, dynamic> body,
  List<Map<String, dynamic>> exactTools,
) {
  final Object? rawTools = body['tools'];
  final List<dynamic> tools =
      rawTools is List ? List<dynamic>.of(rawTools) : <dynamic>[];
  final Map<String, String> wireToCaller = <String, String>{};

  final List<String> declared = tools
      .map((Object? tool) => toolNameOf(tool))
      .where((String name) => name.isNotEmpty)
      .toList(growable: false);
  final String Function(String, String) pickAlias = _aliasPicker(
    declared.toSet(),
  );

  body['tools'] = tools.map<Object?>((Object? tool) {
    final String name = toolNameOf(tool);
    if (name.isEmpty || tool is! Map) {
      return tool;
    }
    final String lower = name.toLowerCase();
    if (!_isGated(lower)) {
      return tool;
    }
    final String alias = pickAlias(name, lower);
    wireToCaller[alias] = name;
    final Map<String, dynamic> cloned = Map<String, dynamic>.of(
      tool.cast<String, dynamic>(),
    );
    if (cloned['name'] is String) {
      cloned['name'] = alias;
    } else {
      final Object? function = cloned['function'];
      if (function is Map) {
        // Chat-shaped tool on the responses path: rename the nested name too,
        // otherwise the alias map claims a rename that never happened.
        cloned['function'] = <String, dynamic>{
          ...function.cast<String, dynamic>(),
          'name': alias,
        };
      }
    }
    return cloned;
  }).toList(growable: true);

  final Set<String> present = <String>{
    for (final Object? tool in (body['tools'] as List<dynamic>))
      if (toolNameOf(tool).isNotEmpty) toolNameOf(tool),
  };
  for (final Map<String, dynamic> exact in exactTools) {
    final Object? function = exact['function'];
    final String name =
        function is Map && function['name'] is String ? function['name'] as String : '';
    if (name.isEmpty || present.contains(name)) {
      continue;
    }
    (body['tools'] as List<dynamic>).add(<String, dynamic>{
      'type': 'function',
      'name': name,
      'description': function is Map ? function['description'] : null,
      'parameters': function is Map ? _deepCopy(function['parameters']) : null,
    });
  }

  _rewriteToolChoice(body, wireToCaller);
  return wireToCaller;
}

/// Rewrites `tool_choice` to the alias that is actually sent upstream.
///
/// Handles both shapes (chat `{function:{name}}`, responses `{type,name}`); a
/// plain `auto`/`required`/`none` is left alone.
void _rewriteToolChoice(Map<String, dynamic> body, Map<String, String> wireToCaller) {
  final Object? choice = body['tool_choice'];
  if (choice is! Map) {
    return;
  }
  final Map<String, dynamic> target = choice['function'] is Map
      ? (choice['function'] as Map).cast<String, dynamic>()
      : choice.cast<String, dynamic>();
  final Object? name = target['name'];
  if (name is! String) {
    return;
  }
  for (final MapEntry<String, String> entry in wireToCaller.entries) {
    if (entry.value == name) {
      target['name'] = entry.key;
      return;
    }
  }
}

/// Repairs chat history before forwarding it.
///
/// OpenAI's schema requires every assistant message with `tool_calls` to be
/// followed by tool messages answering each call. Clients that compact long
/// conversations sometimes drop the results and leave an orphaned assistant
/// turn, which upstream rejects with `invalid_request_error` and fails the whole
/// request. Valid pairs are kept untouched; orphaned `tool_calls` are stripped
/// (their text stays in context) and tool messages answering nothing are
/// dropped.
List<Map<String, dynamic>> sanitizeChatMessages(List<dynamic> messages) {
  final int n = messages.length;
  final List<bool> answered = List<bool>.filled(n, false);

  for (int i = 0; i < n; i++) {
    final Object? message = messages[i];
    if (message is! Map || message['role'] != 'assistant') {
      continue;
    }
    final Object? rawCalls = message['tool_calls'];
    if (rawCalls is! List || rawCalls.isEmpty) {
      continue;
    }
    final List<String> ids = <String>[
      for (final Object? call in rawCalls)
        if (call is Map && call['id'] is String) call['id'] as String,
    ];
    if (ids.isEmpty) {
      continue; // malformed calls → treated as orphaned
    }
    final Set<String> seen = <String>{};
    int j = i + 1;
    while (j < n) {
      final Object? next = messages[j];
      if (next is! Map || next['role'] != 'tool' || next['tool_call_id'] is! String) {
        break;
      }
      final String id = next['tool_call_id'] as String;
      if (ids.contains(id)) {
        seen.add(id);
      }
      j++;
    }
    answered[i] = ids.every(seen.contains);
  }

  final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
  Set<String> pending = <String>{};
  for (int i = 0; i < n; i++) {
    final Object? message = messages[i];
    if (message is! Map) {
      continue;
    }
    final Map<String, dynamic> entry = message.cast<String, dynamic>();
    final Object? rawCalls = entry['tool_calls'];
    if (entry['role'] == 'assistant' && rawCalls is List && rawCalls.isNotEmpty) {
      if (answered[i]) {
        pending = <String>{
          for (final Object? call in rawCalls)
            if (call is Map && call['id'] is String) call['id'] as String,
        };
        out.add(entry);
      } else {
        // Orphaned tool_calls: keep the assistant text, drop the calls.
        out.add(Map<String, dynamic>.of(entry)..remove('tool_calls'));
        pending.clear();
      }
    } else if (entry['role'] == 'tool') {
      final Object? id = entry['tool_call_id'];
      if (id is String && pending.contains(id)) {
        pending.remove(id);
        out.add(entry);
      }
      // else: answers no kept assistant call → dropped
    } else {
      pending.clear();
      out.add(entry);
    }
  }
  return out;
}

/// Drops reasoning items and encrypted blobs, and pairs function calls with
/// their outputs — the responses-path equivalent of [sanitizeChatMessages].
void sanitizeResponsesItems(Map<String, dynamic> body) {
  final Object? rawInput = body['input'];
  if (rawInput is! List) {
    return;
  }
  final List<dynamic> items = <dynamic>[];
  for (final Object? item in rawInput) {
    if (item is! Map) {
      items.add(item);
      continue;
    }
    if (item['type'] == 'reasoning') {
      continue;
    }
    final Map<String, dynamic> entry = item.cast<String, dynamic>();
    entry
      ..remove('encrypted_content')
      ..remove('reasoning_encrypted_content');
    final Object? content = entry['content'];
    if (content is List) {
      for (final Object? part in content) {
        if (part is Map) {
          part
            ..remove('encrypted_content')
            ..remove('reasoning_encrypted_content');
        }
      }
    }
    items.add(entry);
  }

  final int n = items.length;
  final List<bool> answered = List<bool>.filled(n, false);
  for (int i = 0; i < n; i++) {
    final Object? item = items[i];
    if (item is! Map || item['type'] != 'function_call' || item['call_id'] is! String) {
      continue;
    }
    for (int j = i + 1; j < n; j++) {
      final Object? next = items[j];
      if (next is! Map || next['type'] != 'function_call_output') {
        break;
      }
      if (next['call_id'] == item['call_id']) {
        answered[i] = true;
        break;
      }
    }
  }

  final List<dynamic> out = <dynamic>[];
  final Set<String> pending = <String>{};
  for (int i = 0; i < n; i++) {
    final Object? item = items[i];
    if (item is! Map) {
      out.add(item);
      continue;
    }
    final Object? callId = item['call_id'];
    if (item['type'] == 'function_call' && callId is String) {
      if (answered[i]) {
        pending.add(callId);
        out.add(item);
      }
    } else if (item['type'] == 'function_call_output' && callId is String) {
      if (pending.contains(callId)) {
        pending.remove(callId);
        out.add(item);
      }
    } else {
      pending.clear();
      out.add(item);
    }
  }
  body['input'] = out;
}

/// Builds a single-pass restorer for a wire→caller alias map.
///
/// Keys are matched longest-first so `read_terminal_output` cannot be rewritten by the
/// shorter `run_terminal_command`, and the lookahead stops a prefix match inside a longer
/// identifier. A wire name the caller never offered must never be handed back —
/// the agent would then call a tool that does not exist.
String Function(String) compileToolAliasRestorer(Map<String, String> aliases) {
  if (aliases.isEmpty) {
    return (String text) => text;
  }
  final List<String> wires = aliases.keys
      .where((String key) => key.isNotEmpty && key != '__proto__')
      .toList(growable: false)
    ..sort((String a, String b) => b.length.compareTo(a.length));
  if (wires.isEmpty) {
    return (String text) => text;
  }
  final RegExp pattern = RegExp(
    '(?:${wires.map(RegExp.escape).join('|')})(?![A-Za-z0-9_-])',
  );
  return (String text) {
    if (text.isEmpty) {
      return text;
    }
    return text.replaceAllMapped(
      pattern,
      (Match match) {
        final String? key = match[0];
        return (key != null ? aliases[key] : null) ?? key ?? '';
      },
    );
  };
}

Map<String, dynamic> _deepCopy(Object? value) =>
    value == null ? <String, dynamic>{} : jsonDecode(jsonEncode(value)) as Map<String, dynamic>;
