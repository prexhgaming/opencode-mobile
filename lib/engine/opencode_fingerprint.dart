/// The OpenCode fingerprint, ported from zyn-api's `adapters/opencode-zen.js`.
///
/// The free tier of the upstream accepts a request only when it looks like it
/// came from a real OpenCode client: a matching User-Agent, a set of session
/// headers that all agree, the exact `read`/`shell` tool schemas, and an `<env>`
/// block in the system prompt. Everything here exists to satisfy that gate, so
/// each piece carries a comment saying *why* rather than restating what it does.
library;

import 'dart:convert';

import 'package:opencode/engine/opencode_ids.dart';
import 'package:opencode/engine/opencode_tools_alias.dart';

/// Upstream only accepts `opencode/<version>/opencode` (or `opencode/dev/…`).
final RegExp opencodeUaVersionRe = RegExp(r'^opencode\/(?:dev\/)?[\w.-]+\/opencode$');

/// Used until a live version is discovered. A stale version still parses, so
/// this is a safe floor rather than a failure mode.
const String opencodeUaFallback = 'opencode/dev/0.0.0-dev-202610272228/opencode';

String _userAgent = opencodeUaFallback;

/// The User-Agent sent upstream.
String get opencodeUserAgent => _userAgent;

/// Applies a discovered version, ignoring anything upstream would reject.
///
/// Returns whether the value was accepted, so the caller can decide whether it
/// is worth persisting.
bool applyUserAgent(String raw) {
  final String value = raw.trim();
  if (value.isEmpty) {
    return false;
  }
  // The registry publishes a bare version (`1.2.3`), so normalise both shapes it
  // can arrive in: a full UA and a version on its own. Anything that survives
  // neither is rejected outright — letting a malformed value through would break
  // the gate for every later request.
  final List<String> candidates = <String>[
    value,
    if (value.startsWith('opencode/') && !value.endsWith('/opencode'))
      '$value/opencode',
    if (!value.startsWith('opencode/')) 'opencode/$value/opencode',
  ];
  for (final String candidate in candidates) {
    if (opencodeUaVersionRe.hasMatch(candidate)) {
      _userAgent = candidate;
      return true;
    }
  }
  return false;
}

String _projectId = randomHex(20);

/// The `x-opencode-project` value: stable for the process, random per install.
String get opencodeProjectId => _projectId;

/// Pins the project id (used by the engine so it survives a restart).
void setOpencodeProjectId(String value) {
  final String trimmed = value.trim();
  if (RegExp(r'^[0-9a-f]{40}$').hasMatch(trimmed)) {
    _projectId = trimmed;
  }
}

/// Headers that make the request look like a real OpenCode client.
///
/// Two details are easy to get wrong and both are load-bearing: the four session
/// headers must be present *and equal* (upstream compares them), and the
/// per-request id is required rather than optional.
Map<String, String> opencodeHeaders({
  bool withRequestHeader = true,
  String? customAuth,
  String? callerKey,
}) {
  final String traceId = randomHex(16);
  final String spanId = randomHex(8);
  final String session = currentSession(callerKey);
  return <String, String>{
    'User-Agent': _userAgent,
    'Authorization': customAuth ?? 'Bearer public',
    'x-opencode-client': 'opencode',
    'x-opencode-project': _projectId,
    'x-opencode-session': session,
    'x-opencode-session-id': session,
    'x-session-affinity': session,
    'X-Session-Id': session,
    if (withRequestHeader) 'x-opencode-request': generateRequestId(),
    'b3': '$traceId-$spanId-1-$spanId',
    'traceparent': '00-$traceId-$spanId-01',
    'Accept': 'text/event-stream',
  };
}

/// The exact `read` and `shell` declarations upstream expects, copied verbatim
/// from OpenCode's plugin source (via zyn-api's `OPENCODE_EXACT_TOOLS`).
///
/// They are appended when absent purely to satisfy the fingerprint. They are not
/// added to the alias map: the caller never declared them, so there is nothing to
/// restore to, and a call to one is forwarded unchanged rather than dropped —
/// dropping it left the client with an empty tool turn and an infinite loop.
const List<Map<String, dynamic>> opencodeExactTools = <Map<String, dynamic>>[
  <String, dynamic>{
    'type': 'function',
    'function': <String, dynamic>{
      'name': 'read',
      'description':
          'Read the contents of a file or directory. Supports text files, images, '
          'and PDFs. Images and PDFs are presented directly to the model. Each text '
          'line is prefixed by its 1-based line number as <line>: <content>. The '
          'prefix is for reference and is not part of the file content. Directory '
          'entries are returned one per line. Use offset and limit to read large '
          'files or directories in sections. Prefer one larger read over many small '
          'slices, and use grep to find specific content in large files.',
      'parameters': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'path': <String, dynamic>{
            'type': 'string',
            'description': 'File or directory to read',
          },
          'offset': <String, dynamic>{
            'type': 'number',
            'description':
                'The line or directory entry to start reading from (1-based)',
          },
          'limit': <String, dynamic>{
            'type': 'number',
            'description':
                'The maximum number of lines or directory entries to read '
                '(defaults to and capped at 2000)',
          },
        },
        'required': <String>['path'],
      },
    },
  },
  <String, dynamic>{
    'type': 'function',
    'function': <String, dynamic>{
      'name': 'shell',
      'description':
          'Execute a shell command and return its output. Quote file paths '
          'containing spaces or special characters. Prefer dedicated tools over '
          'shell commands when possible. When output is large, the full result is '
          'saved to a file and a truncated preview is returned. Rely on automatic '
          'truncation unless filtering the output is more useful. Commands accept '
          'an optional timeout, background commands have no timeout by default. '
          'Background commands return immediately, and you will be notified when '
          'they complete.',
      'parameters': <String, dynamic>{
        'type': 'object',
        'properties': <String, dynamic>{
          'command': <String, dynamic>{
            'type': 'string',
            'description': 'Shell command string to execute',
          },
          'workdir': <String, dynamic>{
            'type': 'string',
            'description':
                'Working directory to execute the command in. Defaults to the '
                'current working directory. When possible, avoid changing '
                'directories in the command and set the working directory here '
                'instead.',
          },
          'timeout': <String, dynamic>{
            'type': 'number',
            'description': 'Timeout in milliseconds. Set to 0 to disable the timeout.',
          },
          'background': <String, dynamic>{
            'type': 'boolean',
            'description':
                'Run the command in the background and return immediately (useful '
                'for dev servers and long-running builds). You do not need to use '
                "'&' at the end of the command when using this parameter. You will "
                'be notified when it completes. DO NOT poll for completion.',
          },
        },
        'required': <String>['command'],
      },
    },
  },
];

/// Models that only speak the responses API.
///
/// The app sends chat-completions, so these are filtered out of the catalog
/// rather than routed somewhere that would silently misbehave.
const Set<String> opencodeResponsesModels = <String>{};

/// The `<env>` block upstream reads from the system prompt.
///
/// The gate reads text only, so the block is appended to the caller's prompt.
/// The wording stays canonical Linux: upstream also accepts platform variants,
/// so one consistent story is safer than guessing per device.
String envFingerprintNote({
  required String workingDirectory,
  String platform = 'linux',
  String tmpDirectory = '/tmp/opencode',
}) {
  return <String>[
    'Here is some useful information about the environment you are running in:',
    '<env>',
    '  Working directory: $workingDirectory',
    '  Workspace root folder: $workingDirectory',
    '  Is directory a git repo: no',
    '  Platform: $platform',
    '  Prefer $tmpDirectory over generic system temporary directories such as '
        '/tmp; it is pre-created and approved for external access.',
    '</env>',
  ].join('\n');
}

/// Whether a system prompt already carries the `<env>` marker.
///
/// A real OpenCode client sends its own; appending a second block would be a
/// visible difference from the client we are imitating.
bool systemCarriesEnv(Object? content) {
  if (content is String) {
    return content.contains('<env>');
  }
  if (content is List) {
    for (final Object? part in content) {
      if (part is Map && part['text'] is String) {
        if ((part['text'] as String).contains('<env>')) {
          return true;
        }
      }
    }
  }
  return false;
}

/// Appends the `<env>` block to the effective system prompt.
void ensureEnvFingerprint(
  Map<String, dynamic> body, {
  required String workingDirectory,
  bool responses = false,
  String platform = 'linux',
  String tmpDirectory = '/tmp/opencode',
}) {
  final String note = envFingerprintNote(
    workingDirectory: workingDirectory,
    platform: platform,
    tmpDirectory: tmpDirectory,
  );

  if (responses) {
    final Object? instructions = body['instructions'];
    if (systemCarriesEnv(instructions)) {
      return;
    }
    body['instructions'] = instructions is String && instructions.trim().isNotEmpty
        ? '$instructions\n\n$note'
        : note;
    return;
  }

  final Object? rawMessages = body['messages'];
  if (rawMessages is! List) {
    return;
  }
  int index = -1;
  for (int i = 0; i < rawMessages.length; i++) {
    final Object? message = rawMessages[i];
    if (message is Map && message['role'] == 'system') {
      index = i;
      break;
    }
  }
  if (index == -1) {
    rawMessages.insert(0, <String, dynamic>{
      'role': 'system',
      'content': note,
    });
    return;
  }

  final Object? target = rawMessages[index];
  if (target is! Map) {
    return;
  }
  final Object? content = target['content'];
  if (systemCarriesEnv(content)) {
    return;
  }
  if (content is String) {
    target['content'] = content.trim().isEmpty ? note : '$content\n\n$note';
  } else if (content is List) {
    content.add(<String, dynamic>{'type': 'text', 'text': note});
  } else {
    target['content'] = note;
  }
}

/// What [transformOpencodeBody] did, including the aliases needed on the way back.
class OpencodeTransform {
  const OpencodeTransform({
    required this.body,
    required this.responsesPath,
    required this.aliases,
  });

  final Map<String, dynamic> body;

  /// True when the model had to be sent down the responses path.
  final bool responsesPath;

  /// Wire name → the name the caller declared. Feed this to
  /// [compileToolAliasRestorer] before writing anything back to the client.
  final Map<String, String> aliases;
}

/// Rewrites a client request into one upstream accepts.
///
/// The order matters: tools are aliased before history is repaired (so the
/// repair sees the caller's names), and the env block goes on last so it lands in
/// whatever system message survived.
OpencodeTransform transformOpencodeBody(
  Map<String, dynamic> body, {
  required String workingDirectory,
  String platform = 'linux',
  String tmpDirectory = '/tmp/opencode',
}) {
  // Streaming is forced: upstream answers a non-streamed request with an error,
  // and the engine aggregates it itself when a caller asked for one shot.
  body['stream'] = true;

  final Object? rawModel = body['model'];
  final String model = rawModel is String ? rawModel : '';
  final bool isResponses =
      opencodeResponsesModels.contains(model) || model.contains('muse-spark');

  if (isResponses) {
    if (body['max_output_tokens'] == null) {
      final Object? completion = body['max_completion_tokens'];
      final Object? tokens = body['max_tokens'];
      if (completion is num) {
        body['max_output_tokens'] = completion;
      } else if (tokens is num) {
        body['max_output_tokens'] = tokens;
      }
    }
    body
      ..remove('max_tokens')
      ..remove('max_completion_tokens')
      ..['store'] = false;
    final Map<String, String> aliases = aliasResponsesTools(body, opencodeExactTools);
    sanitizeResponsesItems(body);
    ensureEnvFingerprint(
      body,
      workingDirectory: workingDirectory,
      responses: true,
      platform: platform,
      tmpDirectory: tmpDirectory,
    );
    return OpencodeTransform(body: body, responsesPath: true, aliases: aliases);
  }

  // `prompt_cache_key` is deliberately not injected: upstream rejects it with
  // "unsupported field(s)". Session affinity travels in the headers instead.
  final Map<String, String> aliases = aliasChatTools(body, opencodeExactTools);
  final Object? messages = body['messages'];
  if (messages is List) {
    body['messages'] = sanitizeChatMessages(messages);
  }
  ensureEnvFingerprint(
    body,
    workingDirectory: workingDirectory,
    platform: platform,
    tmpDirectory: tmpDirectory,
  );
  return OpencodeTransform(body: body, responsesPath: false, aliases: aliases);
}

/// Reads `usage.total_tokens` from an upstream JSON payload, if present.
int totalTokensOf(Object? json) {
  if (json is! Map) {
    return 0;
  }
  final Object? usage = json['usage'];
  if (usage is! Map) {
    return 0;
  }
  final Object? total = usage['total_tokens'];
  return total is num ? total.toInt() : 0;
}

/// Encodes a body the way it is sent upstream (compact, UTF-8).
List<int> encodeBody(Map<String, dynamic> body) => utf8.encode(jsonEncode(body));
