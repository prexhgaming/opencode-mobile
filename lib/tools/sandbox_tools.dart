import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:opencode/tools/agent_tool.dart';

/// The agent's toolkit, bound to exactly one project sandbox.
///
/// Every path argument goes through [ProjectSandbox.resolvePath], so the agent
/// can read and write only inside the selected project's `files/` directory.
/// A traversal attempt comes back as a normal tool error — the model is told
/// "outside the sandbox" and can correct itself, instead of the whole turn
/// failing.
///
/// Tool names are the real OpenCode ones (`read`, `write`, `edit`, `bash`,
/// `grep`, `glob`, `webfetch`), so nothing in the app translates a tool name.
/// zyn-api aliases a colliding name upstream and restores it on the way back.
class SandboxTools {
  SandboxTools({
    required this.sandbox,
    http.Client Function()? clientFactory,
    this.maxOutputChars = 12000,
  }) : _clientFactory = clientFactory ?? http.Client.new;

  final ProjectSandbox sandbox;

  /// Tools truncate their output so a huge file or command cannot blow up the
  /// context window (the model is told when truncation happened).
  final int maxOutputChars;

  final http.Client Function() _clientFactory;

  /// Default cap on lines returned by a single read.
  static const int readMaxLines = 2000;

  /// Default command deadline; a command may ask for more via `timeout_ms`.
  static const int defaultCommandTimeoutMs = 30000;

  /// The eight tools, in the order the model receives them.
  List<AgentTool> build() => <AgentTool>[
        _readTool(),
        _writeTool(),
        _editTool(),
        _globTool(),
        _grepTool(),
        _bashTool(),
        _webFetchTool(),
        _presentPlanTool(),
      ];

  // ── read ────────────────────────────────────────────────────────────

  AgentTool _readTool() => AgentTool(
        name: 'read',
        description:
            'Read a text file from the project workspace. Returns the content with '
            'each line prefixed by its 1-based number as `<line>: <content>`; the '
            'prefix is for reference and is not part of the file. Use offset and '
            'limit to page through large files, and prefer one larger read over '
            'many small ones.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description': 'File path relative to the project workspace root.',
            },
            'offset': <String, dynamic>{
              'type': 'number',
              'description': 'Line to start from (1-based).',
            },
            'limit': <String, dynamic>{
              'type': 'number',
              'description': 'Maximum number of lines to return (default $readMaxLines).',
            },
          },
          'required': <String>['path'],
        },
        kind: ToolKind.read,
        presentParticiple: 'Reading',
        execute: (Map<String, dynamic> arguments) async {
          final String path = _requiredString(arguments, 'path');
          final int offset = (_optionalInt(arguments, 'offset') ?? 1).clamp(1, 1 << 30);
          final int limit = (_optionalInt(arguments, 'limit') ?? readMaxLines).clamp(1, readMaxLines);
          try {
            // OpenCode's `read` takes a directory as well as a file. Probe for
            // that here instead of catching the read failure: the probe goes
            // through the sandbox, which validates the path and throws on an
            // escape, and it cannot mistake a file that failed to read for a
            // directory.
            if (await sandbox.resolveDirectory(path).exists()) {
              return _readDirectory(path, offset, limit);
            }
            final String content = await sandbox.readFileContent(path);
            if (_looksBinary(content)) {
              return ToolExecutionResult.error(
                'Cannot read $path as text: it looks like a binary file.',
              );
            }
            final List<String> lines = content.split('\n');
            final int start = (offset - 1).clamp(0, lines.length);
            final int end = (start + limit).clamp(0, lines.length);
            final StringBuffer numbered = StringBuffer();
            for (int i = start; i < end; i++) {
              numbered.writeln('${i + 1}: ${lines[i]}');
            }
            final bool truncated = end < lines.length;
            final String body = _truncate(numbered.toString());
            return ToolExecutionResult.ok(
              '${body.isEmpty ? '(empty file)' : body}'
              '\n\n(Showing lines ${start + 1}-$end of ${lines.length}'
              '${truncated ? '; call read with offset ${end + 1} for the rest' : ''})',
              detail: body,
            );
          } on SandboxViolation catch (error) {
            return ToolExecutionResult.error(_sandboxMessage(path, error));
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not read $path: ${error.message}');
          }
        },
      );

  /// Directory branch of `read`.
  ///
  /// Entries are numbered like file lines so `offset`/`limit` page the same way
  /// whether the path is a file or a directory.
  Future<ToolExecutionResult> _readDirectory(
    String path,
    int offset,
    int limit,
  ) async {
    final String prefix = ProjectSandbox.sanitizeRelativePath(path);
    final List<WorkspaceFile> files = await sandbox.scanFiles();
    final List<WorkspaceFile> matching = files
        .where((WorkspaceFile file) =>
            file.relativePath == prefix ||
            file.relativePath.startsWith('$prefix/'))
        .toList(growable: false);
    if (matching.isEmpty) {
      return ToolExecutionResult.ok('No entries under $prefix.');
    }
    final int start = (offset - 1).clamp(0, matching.length);
    final int end = (start + limit).clamp(0, matching.length);
    final StringBuffer listing = StringBuffer();
    for (int i = start; i < end; i++) {
      listing.writeln('${i + 1}: ${matching[i].relativePath}  (${matching[i].sizeLabel})');
    }
    final String body = _truncate(listing.toString());
    return ToolExecutionResult.ok(
      '${matching.length} entr${matching.length == 1 ? 'y' : 'ies'} under $prefix:\n$body'
      '${end < matching.length ? '\n\n(Showing ${start + 1}-$end; call read with offset ${end + 1} for the rest)' : ''}',
      detail: body,
    );
  }

  // ── write ────────────────────────────────────────────────────────────────

  AgentTool _writeTool() => AgentTool(
        name: 'write',
        description:
            'Create a file, or replace a whole file with new content. Parent '
            'directories are created automatically. Prefer edit when only '
            'part of an existing file changes, since a full rewrite loses any '
            'content you did not reproduce.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description': 'File path relative to the project workspace root.',
            },
            'content': <String, dynamic>{
              'type': 'string',
              'description': 'Complete new content of the file.',
            },
          },
          'required': <String>['path', 'content'],
        },
        kind: ToolKind.write,
        presentParticiple: 'Writing',
        execute: (Map<String, dynamic> arguments) async {
          final String path = _requiredString(arguments, 'path');
          final Object? raw = arguments['content'];
          final String content = raw is String ? raw : '';
          try {
            final bool existed = await sandbox.resolveFile(path).exists();
            final int previousLines = existed
                ? _lineCount(await sandbox.readFileContent(path))
                : 0;
            await sandbox.writeFileContent(path, content);
            final int newLines = _lineCount(content);
            return ToolExecutionResult.ok(
              '${existed ? 'Rewrote' : 'Created'} $path ($newLines lines, '
              '${_bytesLabel(content.length)}).',
              detail: _truncate(content),
              addedLines: newLines,
              removedLines: previousLines,
            );
          } on SandboxViolation catch (error) {
            return ToolExecutionResult.error(_sandboxMessage(path, error));
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not write $path: ${error.message}');
          }
        },
      );

  // ── edit ────────────────────────────────────────────────────────────

  AgentTool _editTool() => AgentTool(
        name: 'edit',
        description:
            'Replace an exact piece of text in a file. `old_text` must match the '
            'file byte for byte, including indentation, and must be unique unless '
            'replace_all is true. Read the file first: an edit based on a guess is '
            'rejected.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description': 'File path relative to the project workspace root.',
            },
            'old_text': <String, dynamic>{
              'type': 'string',
              'description': 'Exact existing text to replace.',
            },
            'new_text': <String, dynamic>{
              'type': 'string',
              'description': 'Replacement text. Pass an empty string to delete.',
            },
            'replace_all': <String, dynamic>{
              'type': 'boolean',
              'description': 'Replace every occurrence instead of requiring a unique match.',
            },
          },
          'required': <String>['path', 'old_text', 'new_text'],
        },
        kind: ToolKind.edit,
        presentParticiple: 'Editing',
        execute: (Map<String, dynamic> arguments) async {
          final String path = _requiredString(arguments, 'path');
          final String oldText = _requiredString(arguments, 'old_text');
          final Object? rawNew = arguments['new_text'];
          final String newText = rawNew is String ? rawNew : '';
          final bool replaceAll = arguments['replace_all'] == true;
          try {
            final String original = await sandbox.readFileContent(path);
            final int occurrences = _countOccurrences(original, oldText);
            if (occurrences == 0) {
              return ToolExecutionResult.error(
                'The text to replace was not found in $path. Read the file and '
                'reproduce the existing text exactly, including indentation.',
              );
            }
            if (occurrences > 1 && !replaceAll) {
              return ToolExecutionResult.error(
                'That text appears $occurrences times in $path. Include more '
                'surrounding context to make it unique, or pass replace_all: true.',
              );
            }
            final int replaced = replaceAll ? occurrences : 1;
            final String updated = replaceAll
                ? original.replaceAll(oldText, newText)
                : original.replaceFirst(oldText, newText);
            await sandbox.writeFileContent(path, updated);
            return ToolExecutionResult.ok(
              'Replaced $replaced occurrence${replaced == 1 ? '' : 's'} in $path.',
              detail: _diffSnippet(original, updated, oldText),
              addedLines: _lineCount(newText) * replaced,
              removedLines: _lineCount(oldText) * replaced,
            );
          } on SandboxViolation catch (error) {
            return ToolExecutionResult.error(_sandboxMessage(path, error));
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not edit $path: ${error.message}');
          }
        },
      );

  // ── glob ─────────────────────────────────────────────────────────────────

  AgentTool _globTool() => AgentTool(
        name: 'glob',
        description:
            'Find files by path pattern, for example `**/*.dart` or `lib/**/*.md`, '
            'and return the matching workspace-relative paths. Use grep instead '
            'when you are looking for text inside files, and read to inspect a '
            'single directory.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'pattern': <String, dynamic>{
              'type': 'string',
              'description': 'Glob pattern matched against workspace-relative paths.',
            },
          },
          'required': <String>['pattern'],
        },
        kind: ToolKind.search,
        presentParticiple: 'Finding',
        execute: (Map<String, dynamic> arguments) async {
          final String pattern = _requiredString(arguments, 'pattern');
          try {
            final RegExp matcher = _globToRegExp(pattern);
            final List<WorkspaceFile> files = await sandbox.scanFiles();
            final List<String> matches = <String>[];
            for (final WorkspaceFile file in files) {
              if (!matcher.hasMatch(file.relativePath)) {
                continue;
              }
              matches.add(file.relativePath);
              if (matches.length >= 200) {
                break;
              }
            }
            if (matches.isEmpty) {
              return ToolExecutionResult.ok('No files match "$pattern".');
            }
            final String body = matches.join('\n');
            return ToolExecutionResult.ok(
              '${matches.length} file${matches.length == 1 ? '' : 's'} '
              'matching "$pattern":\n$body',
              detail: body,
            );
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error(
              'Could not scan the workspace: ${error.message}',
            );
          }
        },
      );

  /// `**` spans directories; `*` and `?` stay inside one path segment.
  static RegExp _globToRegExp(String pattern) {
    final StringBuffer buffer = StringBuffer('^');
    for (int i = 0; i < pattern.length; i++) {
      final String char = pattern[i];
      if (char == '*') {
        if (i + 1 < pattern.length && pattern[i + 1] == '*') {
          i++;
          if (i + 1 < pattern.length && pattern[i + 1] == '/') {
            i++;
            buffer.write('(?:.*/)?');
          } else {
            buffer.write('.*');
          }
        } else {
          buffer.write('[^/]*');
        }
      } else if (char == '?') {
        buffer.write('[^/]');
      } else {
        buffer.write(RegExp.escape(char));
      }
    }
    buffer.write(r'$');
    return RegExp(buffer.toString());
  }

  // ── grep ─────────────────────────────────────────────────────────

  AgentTool _grepTool() => AgentTool(
        name: 'grep',
        description:
            'Search the workspace files for a piece of text and return matching '
            'lines as `path:line: text`. Use this instead of reading whole files '
            'when you only need to locate something.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'query': <String, dynamic>{
              'type': 'string',
              'description': 'Text to search for.',
            },
            'path': <String, dynamic>{
              'type': 'string',
              'description': 'Optional directory to search, relative to the workspace root.',
            },
            'case_sensitive': <String, dynamic>{
              'type': 'boolean',
              'description': 'Match case exactly (default false).',
            },
          },
          'required': <String>['query'],
        },
        kind: ToolKind.search,
        presentParticiple: 'Searching',
        execute: (Map<String, dynamic> arguments) async {
          final String query = _requiredString(arguments, 'query');
          final Object? rawPath = arguments['path'];
          final String? directory = rawPath is String && rawPath.trim().isNotEmpty
              ? rawPath.trim()
              : null;
          final bool caseSensitive = arguments['case_sensitive'] == true;
          try {
            final String? prefix =
                directory == null ? null : ProjectSandbox.sanitizeRelativePath(directory);
            final String needle = caseSensitive ? query : query.toLowerCase();
            final List<WorkspaceFile> files = await sandbox.scanFiles();
            final StringBuffer matches = StringBuffer();
            int hitCount = 0;
            bool truncated = false;

            for (final WorkspaceFile file in files) {
              if (prefix != null &&
                  file.relativePath != prefix &&
                  !file.relativePath.startsWith('$prefix/')) {
                continue;
              }
              // Binary and oversized files are skipped: decoding them would waste
              // the context window and can throw.
              if (file.sizeInBytes > 512 * 1024) {
                continue;
              }
              String content;
              try {
                content = await sandbox.readFileContent(file.relativePath);
              } on FileSystemException {
                continue;
              } on SandboxViolation {
                continue;
              }
              if (_looksBinary(content)) {
                continue;
              }
              final List<String> lines = content.split('\n');
              for (int i = 0; i < lines.length; i++) {
                final String haystack = caseSensitive ? lines[i] : lines[i].toLowerCase();
                if (!haystack.contains(needle)) {
                  continue;
                }
                hitCount++;
                if (hitCount > 60) {
                  truncated = true;
                  break;
                }
                matches.writeln('${file.relativePath}:${i + 1}: ${lines[i].trim()}');
              }
              if (truncated) {
                break;
              }
            }

            if (hitCount == 0) {
              return ToolExecutionResult.ok('No matches for "$query".');
            }
            final String body = _truncate(matches.toString());
            return ToolExecutionResult.ok(
              '$hitCount match${hitCount == 1 ? '' : 'es'} for "$query":\n$body'
              '${truncated ? '\n… more matches not shown' : ''}',
              detail: body,
            );
          } on SandboxViolation catch (error) {
            return ToolExecutionResult.error(_sandboxMessage(directory ?? '', error));
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Search failed: ${error.message}');
          }
        },
      );

  // ── bash ─────────────────────────────────────────────────

  AgentTool _bashTool() => AgentTool(
        name: 'bash',
        description:
            'Placeholder: terminal execution is not wired into this build yet, so '
            'the command is NOT run and nothing in the workspace changes. The call '
            'returns a notice saying the terminal engine is still missing. Use '
            'read, write, edit, glob and grep to '
            'inspect and change the project instead.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'command': <String, dynamic>{
              'type': 'string',
              'description': 'Shell command to execute.',
            },
            'timeout_ms': <String, dynamic>{
              'type': 'number',
              'description':
                  'Timeout in milliseconds (default $defaultCommandTimeoutMs, max 600000).',
            },
          },
          'required': <String>['command'],
        },
        kind: ToolKind.terminal,
        presentParticiple: 'Running',
        execute: (Map<String, dynamic> arguments) async {
          final String command = _requiredString(arguments, 'command');
          return _terminalPlaceholder(command);
        },
      );

  /// The terminal has no execution backend yet. Reporting that explicitly (and
  /// not as a failure) keeps the model honest — it sees that nothing ran, so it
  /// cannot describe output that never happened — while the timeline still shows
  /// the requested command.
  ToolExecutionResult _terminalPlaceholder(String command) {
    return ToolExecutionResult.ok(
      'Not executed: this build has no terminal engine yet, so the command never '
      'ran and the workspace is unchanged.\n\n'
      'Requested command:\n$command\n\n'
      'Use read, write, edit, glob and grep to '
      'inspect and change the project, and tell the user the terminal is not '
      'available yet.',
      detail: 'Terminal engine not wired in yet.',
    );
  }

  // ── webfetch ────────────────────────────────────────────────────────────

  AgentTool _webFetchTool() => AgentTool(
        name: 'webfetch',
        description:
            'Fetch an http(s) URL and return its body as text, truncated when '
            'large. Useful for reading documentation while working.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'url': <String, dynamic>{
              'type': 'string',
              'description': 'Absolute http or https URL.',
            },
          },
          'required': <String>['url'],
        },
        kind: ToolKind.network,
        presentParticiple: 'Fetching',
        execute: (Map<String, dynamic> arguments) async {
          final String url = _requiredString(arguments, 'url');
          final Uri? uri = Uri.tryParse(url.trim());
          if (uri == null || !uri.hasScheme || !(uri.isScheme('http') || uri.isScheme('https'))) {
            return ToolExecutionResult.error(
              'Only absolute http(s) URLs can be fetched; got "$url".',
            );
          }
          final http.Client client = _clientFactory();
          try {
            final http.Response response =
                await client.get(uri).timeout(const Duration(seconds: 30));
            if (response.statusCode >= 400) {
              return ToolExecutionResult.error(
                'HTTP ${response.statusCode} from ${uri.host}.',
              );
            }
            final String body = _truncate(response.body);
            return ToolExecutionResult.ok(
              'HTTP ${response.statusCode} · ${_bytesLabel(response.bodyBytes.length)}\n\n$body',
              detail: body,
            );
          } on TimeoutException {
            return ToolExecutionResult.error('${uri.host} did not answer within 30s.');
          } on http.ClientException catch (error) {
            return ToolExecutionResult.error('Could not fetch ${uri.host}: ${error.message}');
          } on SocketException catch (error) {
            return ToolExecutionResult.error('Could not reach ${uri.host}: ${error.message}');
          } finally {
            client.close();
          }
        },
      );

  // ── present_plan ─────────────────────────────────────────────────────────

  AgentTool _presentPlanTool() => AgentTool(
        name: 'present_plan',
        description:
            'Ask the user to approve a plan before you carry it out. Use it when a '
            'task has several steps or the user asked to see a plan first. The '
            'agent pauses until the user approves or rejects it.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'title': <String, dynamic>{
              'type': 'string',
              'description': 'Short title of the plan.',
            },
            'steps': <String, dynamic>{
              'type': 'array',
              'items': <String, dynamic>{'type': 'string'},
              'description': 'Ordered steps you intend to take.',
            },
          },
          'required': <String>['title', 'steps'],
        },
        kind: ToolKind.plan,
        presentParticiple: 'Planning',
        execute: (Map<String, dynamic> arguments) async {
          final String title = arguments['title'] is String && (arguments['title'] as String).trim().isNotEmpty
              ? (arguments['title'] as String).trim()
              : 'Proposed plan';
          final List<String> steps = <String>[];
          final Object? rawSteps = arguments['steps'];
          if (rawSteps is List<dynamic>) {
            for (final Object? step in rawSteps) {
              if (step is String && step.trim().isNotEmpty) {
                steps.add(step.trim());
              }
            }
          }
          final String detail = steps.isEmpty
              ? title
              : '$title\n\n${steps.map((String s) => '• $s').join('\n')}';
          // The engine resolves this by asking the user; until then the loop is
          // suspended, so the row shows as waiting rather than finished.
          return ToolExecutionResult.approval(detail);
        },
      );

  // ── Helpers ──────────────────────────────────────────────────────────────

  static String _requiredString(Map<String, dynamic> arguments, String key) {
    final Object? value = arguments[key];
    if (value is String && value.trim().isNotEmpty) {
      return value;
    }
    throw ArgumentError('Missing required parameter "$key"');
  }

  static int? _optionalInt(Map<String, dynamic> arguments, String key) {
    final Object? value = arguments[key];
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

  static int _lineCount(String text) =>
      text.isEmpty ? 0 : '\n'.allMatches(text).length + 1;

  static int _countOccurrences(String haystack, String needle) {
    if (needle.isEmpty) {
      return 0;
    }
    int count = 0;
    int index = haystack.indexOf(needle);
    while (index != -1) {
      count++;
      index = haystack.indexOf(needle, index + needle.length);
    }
    return count;
  }

  /// A NUL byte in the first chunk is the cheapest reliable binary signal.
  static bool _looksBinary(String content) =>
      content.codeUnits.take(2048).contains(0);

  String _truncate(String text) {
    if (text.length <= maxOutputChars) {
      return text;
    }
    return '${text.substring(0, maxOutputChars)}\n… (truncated, '
        '${text.length - maxOutputChars} more characters)';
  }

  /// Shows the edited region with a little context, as the row's detail.
  static String _diffSnippet(String before, String after, String oldText) {
    final int start = before.indexOf(oldText);
    if (start == -1) {
      return after.length > 600 ? '${after.substring(0, 600)}…' : after;
    }
    final int lineStart = before.lastIndexOf('\n', start) + 1;
    final int blockStart = lineStart == 0 ? 0 : lineStart;
    final int lineEnd = before.indexOf('\n', start + oldText.length);
    final int blockEnd = lineEnd == -1 ? before.length : lineEnd;
    final String removed = before.substring(blockStart, blockEnd);
    final String added = _countOccurrences(after, oldText) >= 1
        ? after.substring(
            blockStart.clamp(0, after.length),
            (blockStart.clamp(0, after.length) + (blockEnd - blockStart))
                .clamp(0, after.length),
          )
        : '';
    final StringBuffer buffer = StringBuffer();
    for (final String line in removed.split('\n')) {
      buffer.writeln('- $line');
    }
    for (final String line in added.split('\n')) {
      buffer.writeln('+ $line');
    }
    return buffer.toString().trimRight();
  }

  static String _bytesLabel(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Explains a blocked path in a way the model can act on.
  static String _sandboxMessage(String path, Object error) =>
      'Blocked: "$path" is outside this project\'s workspace. '
      'Use a path relative to the workspace root. (${error is SandboxViolation ? error.message : error})';
}
