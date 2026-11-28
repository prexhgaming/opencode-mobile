import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:opencode/data/sandbox/project_sandbox.dart';
import 'package:opencode/models/agent_event.dart';
import 'package:opencode/models/workspace_file.dart';
import 'package:opencode/tools/agent_tool.dart';
import 'package:path/path.dart' as p;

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

  /// The tools, in the order the model receives them.
  List<AgentTool> build() => <AgentTool>[
        _readTool(),
        _writeTool(),
        _editTool(),
        _globTool(),
        _grepTool(),
        _bashTool(),
        _diagnosticsTool(),
        _webFetchTool(),
        _presentPlanTool(),
        _readPlanTool(),
        _writePlanTool(),
        _readToolStateTool(),
        _writeToolStateTool(),
        _listBackupsTool(),
        _restoreFileTool(),
        _clearBackupsTool(),
      ];

  /// Absolute path of this session's canonical workspace root.
  ///
  /// Everything resolves against this one directory: file tools, the shell's
  /// working directory and the IDE. It is derived from the sandbox, which is in
  /// turn derived from the app's documents directory — never hardcoded and never
  /// inferred from the process' current directory.
  String get workspaceRoot => sandbox.filesPath;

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
            // The absolute path is part of every file result: the model must be
            // able to quote a real location instead of guessing one, and the
            // path it sees is the path the IDE and the shell use.
            final String absolute = sandbox.resolveFile(path).path;
            return ToolExecutionResult.ok(
              'path: $absolute\n'
              '${body.isEmpty ? '(empty file)' : body}'
              '\n\n(Showing lines ${start + 1}-$end of ${lines.length}'
              '${truncated ? '; call read with offset ${end + 1} for the rest' : ''})',
              detail: 'path: $absolute\n$body',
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
            await sandbox.writeFileContentWithBackup(path, content);
            // Never report a write because the call returned: re-read the file
            // from disk and compare it with what we meant to write.
            return _verifyWrite(
              path: path,
              expected: content,
              existed: existed,
              previousLines: previousLines,
              verb: existed ? 'Rewrote' : 'Created',
              extra: existed ? 'backup saved in .opencode/backups' : null,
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
            await sandbox.writeFileContentWithBackup(path, updated);
            return _verifyWrite(
              path: path,
              expected: updated,
              existed: true,
              previousLines: _lineCount(original),
              verb: 'Edited',
              extra: 'Replaced $replaced occurrence${replaced == 1 ? '' : 's'}'
                  '${replaceAll ? '' : ' (first match)'}; '
                  'backup saved in .opencode/backups',
              detail: _diffSnippet(original, updated, oldText),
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
            'Run a shell command. The command runs with its working directory set '
            'to the project workspace root, so a file it creates is the same file '
            'read/write/edit/glob/grep see, and the same file the IDE shows. Use '
            'relative paths: absolute paths outside the workspace and any ".." '
            'segment are refused, and the command is not run. Output and the exit '
            'code are returned; a non-zero exit is reported as a failure. Keep '
            'commands short — this runs on a phone.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'command': <String, dynamic>{
              'type': 'string',
              'description': 'Shell command to execute in the workspace root.',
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
          final int timeoutMs = (_optionalInt(arguments, 'timeout_ms') ??
                  defaultCommandTimeoutMs)
              .clamp(1000, 600000);
          return _runCommand(command, timeoutMs);
        },
      );

  /// Executes [command] with the workspace as the working directory.
  ///
  /// This is the piece that keeps the shell and the file tools honest: both
  /// address the same absolute directory, so there is no mount to translate and
  /// no second copy to synchronise. `PWD` and `HOME` are pinned to the workspace
  /// so a command that leans on them still writes where the IDE looks.
  Future<ToolExecutionResult> _runCommand(String command, int timeoutMs) async {
    final String root = workspaceRoot;
    try {
      await sandbox.filesDirectory.create(recursive: true);
    } on FileSystemException catch (error) {
      return ToolExecutionResult.error(
        'The workspace directory could not be created: $root\n${error.message}',
      );
    }

    final String? shell = _shellExecutable();
    if (shell == null) {
      return ToolExecutionResult.error(
        'No POSIX shell is available on this device, so the command was not run. '
        'Use read, write, edit, glob and grep instead.',
      );
    }

    // Refuse the command before spawning anything: a path that leaves the
    // workspace is the one escape a cwd alone cannot prevent.
    final String? outside = _outsideWorkspacePath(command, root);
    if (outside != null) {
      return ToolExecutionResult.error(
        'Command not run: "$outside" is outside the workspace.\n\n'
        'bash is confined to $root. Use a path relative to the workspace root '
        '(for example `cat notes.txt`), or use the read tool. Absolute paths '
        'outside the workspace and any ".." segment are refused.',
      );
    }

    Process? process;
    try {
      process = await Process.start(
        shell,
        <String>['-c', command],
        workingDirectory: root,
        // A fixed environment instead of the app's own: inherited variables can
        // point outside the workspace, and none of them are needed here.
        environment: _shellEnvironment(root),
        includeParentEnvironment: false,
      );

      final StringBuffer stdout = StringBuffer();
      final StringBuffer stderr = StringBuffer();
      final Future<void> outDone =
          process.stdout.transform(utf8.decoder).forEach(stdout.write);
      final Future<void> errDone =
          process.stderr.transform(utf8.decoder).forEach(stderr.write);

      int exitCode;
      try {
        exitCode = await process.exitCode.timeout(
          Duration(milliseconds: timeoutMs),
        );
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
        await process.exitCode;
        return ToolExecutionResult.error(
          'Command timed out after ${(timeoutMs / 1000).round()}s and was '
          'killed.\n\ncwd: $root\n\$ $command',
        );
      }
      // Drain both pipes even after exit, otherwise trailing output is lost.
      await Future.wait<void>(<Future<void>>[outDone, errDone]);

      final String out = _truncate(stdout.toString().trimRight());
      final String err = _truncate(stderr.toString().trimRight());
      final String body = <String>[
        'cwd: $root',
        'exit: $exitCode',
        if (out.isNotEmpty) 'stdout:\n$out',
        if (err.isNotEmpty) 'stderr:\n$err',
        if (out.isEmpty && err.isEmpty) '(no output)',
      ].join('\n');

      if (exitCode != 0) {
        return ToolExecutionResult.error(
          'Command failed with exit code $exitCode.\n$body',
        );
      }
      return ToolExecutionResult.ok(body);
    } on ProcessException catch (error) {
      return ToolExecutionResult.error(
        'Could not start the shell: ${error.message}\n\ncwd: $root',
      );
    } finally {
      try {
        await process?.stdin.close();
      } on Object {
        // The process is already gone; there is nothing left to flush.
      }
    }
  }

  /// Android ships `sh` in `/system/bin`; CI and desktop use `/bin/sh`.
  static String? _shellExecutable() {
    for (final String candidate in <String>[
      '/system/bin/sh',
      '/bin/sh',
      '/usr/bin/sh',
    ]) {
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return null;
  }

  /// The fixed environment a spawned shell gets.
  ///
  /// Deliberately minimal: inherited variables can name locations outside the
  /// workspace, and nothing outside it is meant to be reachable. `PWD`, `HOME`
  /// and `TMPDIR` are pinned inside the workspace so anything that leans on
  /// them writes where the IDE looks.
  static Map<String, String> _shellEnvironment(String root) => <String, String>{
        'PATH': '/system/bin:/system/xbin:/sbin:/bin:/usr/bin:/usr/local/bin',
        'PWD': root,
        'HOME': root,
        'TMPDIR': root,
        'TERM': 'dumb',
        'LANG': 'C',
      };

  /// System locations a command may read: the shell itself and the devices a
  /// normal command needs. Nothing under the app's data directory is allowed.
  static const List<String> _allowedSystemPaths = <String>[
    '/system',
    '/vendor',
    '/apex',
    '/sbin',
    '/bin',
    '/usr',
    '/dev/null',
    '/dev/stdin',
    '/dev/stdout',
    '/dev/stderr',
    '/dev/urandom',
    '/dev/random',
    '/proc/self',
  ];

  /// The first token in [command] that addresses something outside [root].
  ///
  /// A guardrail, not a kernel boundary: it inspects literal paths in the
  /// command, so a path the shell assembles at runtime is invisible to it. It
  /// stops the realistic cases — `cd ..`, `cat /data/.../settings.json`,
  /// `cat ../..` — and the offending token is returned so the model can correct
  /// itself. Returns null when nothing obviously escapes.
  static String? _outsideWorkspacePath(String command, String root) {
    final String normalizedRoot = p.normalize(root);
    // Split on whitespace and shell metacharacters, then strip surrounding
    // quotes. A token is checked when it starts with '/', or when it contains a
    // '..' path segment.
    final Iterable<String> tokens = command
        .split(RegExp(r'''[\s;|&<>()=]+'''))
        .map(
          (String token) => token.replaceAll('"', '').replaceAll("'", ''),
        )
        .where((String token) => token.isNotEmpty);
    final RegExp traversal = RegExp(r'(^|/)\.\.(/|$)');
    for (final String token in tokens) {
      final String candidate;
      if (token.startsWith('/')) {
        candidate = p.normalize(token);
      } else if (traversal.hasMatch(token)) {
        return token;
      } else {
        continue;
      }
      if (candidate == normalizedRoot) {
        continue;
      }
      if (p.isWithin(normalizedRoot, candidate)) {
        continue;
      }
      final bool allowed = _allowedSystemPaths.any(
        (String prefix) =>
            candidate == prefix || candidate.startsWith('$prefix/'),
      );
      if (!allowed) {
        return candidate;
      }
    }
    return null;
  }

  /// The working directory the shell actually starts in, measured rather than
  /// assumed: `Directory.current` of the app process is unrelated to it.
  static Future<String> _shellCwd(String root) async {
    final String? shell = _shellExecutable();
    if (shell == null) {
      return 'unavailable (no POSIX shell)';
    }
    try {
      final ProcessResult result = await Process.run(
        shell,
        <String>['-c', 'pwd -P'],
        workingDirectory: root,
        environment: _shellEnvironment(root),
        includeParentEnvironment: false,
      ).timeout(const Duration(seconds: 5));
      final String out = '${result.stdout}'.trim();
      return out.isEmpty ? 'unavailable (exit ${result.exitCode})' : out;
    } on Object catch (error) {
      return 'unavailable ($error)';
    }
  }

  // ── diagnostics ───────────────────────────────────────────

  AgentTool _diagnosticsTool() => AgentTool(
        name: 'workspace_diagnostics',
        description:
            'Check the workspace itself: the absolute root, the resolved paths, '
            'and whether files can be created, written, listed and read back. '
            'Run this when a file you expect is missing, when paths look wrong, '
            'or before blaming the environment. Uses a temporary probe file and '
            'removes it afterwards.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description':
                  'Optional workspace-relative path to resolve and inspect.',
            },
          },
        },
        kind: ToolKind.list,
        presentParticiple: 'Checking',
        execute: (Map<String, dynamic> arguments) async {
          final Object? raw = arguments['path'];
          final String? probePath =
              raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
          return _diagnose(probePath);
        },
      );

  /// Builds the diagnostic report.
  ///
  /// Deliberately excludes environment variables and anything outside the app's
  /// own workspace: the report is about paths and permissions, not about the
  /// user's device.
  Future<ToolExecutionResult> _diagnose(String? probePath) async {
    final String root = workspaceRoot;
    final Directory rootDir = Directory(root);
    final List<String> report = <String>[
      'Workspace diagnostics',
      'root: $root',
      'shell cwd: ${await _shellCwd(root)}',
      'app process cwd (not used by any tool): ${Directory.current.path}',
    ];
    bool failed = false;

    String failure(String step, Object error) {
      failed = true;
      final String message = error is FileSystemException
          ? '${error.message} (${error.osError?.message ?? 'no OS message'})'
          : '$error';
      return '$step: FAILED — $message';
    }

    report.add('sandbox: ${sandbox.rootPath}');
    final bool rootExists = await rootDir.exists();
    final String mount = await _mountOf(root);
    report.add('exists: ${rootExists ? 'yes' : 'no'}');
    report.add('mount: $mount');

    if (probePath != null) {
      if (probePath == '.' || probePath == './') {
        report.add('resolved ".": $root (the workspace root itself)');
        report.add('  exists: ${rootExists ? 'yes' : 'no'}');
      } else {
        try {
          final String resolved = sandbox.resolvePath(probePath);
          final File file = File(resolved);
          final bool exists = await file.exists();
          report.add('resolved "$probePath": $resolved');
          report.add('  exists: ${exists ? 'yes' : 'no'}');
          if (exists) {
            final FileStat stat = await file.stat();
            report.add('  size: ${stat.size} bytes');
          } else if (await Directory(resolved).exists()) {
            report.add('  (it is a directory)');
          }
        } on SandboxViolation catch (error) {
          // A path outside the sandbox is expected to be refused: that is the
          // sandbox working, not a workspace problem.
          report.add(
            'resolve "$probePath": blocked by the sandbox '
            '(${error.message})',
          );
        } on FileSystemException catch (error) {
          report.add(failure('stat "$probePath"', error));
        }
      }
    }

    // A probe inside a nested directory: one check covers directory creation,
    // nested writes, listing and read-back in a single pass.
    final String stamp = DateTime.now().microsecondsSinceEpoch.toString();
    final String probeRelative = '.opencode-probe-$stamp/nested/probe.txt';
    final String payload = 'opencode workspace probe $stamp';
    String? absoluteProbe;
    try {
      absoluteProbe = sandbox.resolvePath(probeRelative);
      await sandbox.filesDirectory.create(recursive: true);
      report.add('nested dir create: ok');

      await sandbox.writeFileContent(probeRelative, payload);
      final File probe = File(absoluteProbe);
      final bool exists = await probe.exists();
      final int size = exists ? await probe.length() : 0;
      report.add('write: ok ($absoluteProbe)');
      report.add('exists after write: ${exists ? 'yes' : 'no'}');
      report.add('size: $size bytes');
      if (!exists || size == 0) {
        failed = true;
        report.add('exists after write: FAILED — the file is missing or empty');
      }

      final List<WorkspaceFile> listed = await sandbox.scanFiles();
      final bool visible = listed
          .any((WorkspaceFile file) => file.relativePath == probeRelative);
      report.add('list: ${visible ? 'ok (file is visible)' : 'FAILED (file not listed)'}');
      failed = failed || !visible;

      final String readBack = await sandbox.readFileContent(probeRelative);
      final bool matches = readBack == payload;
      report.add('read back: ${matches ? 'ok (content matches)' : 'FAILED (content differs)'}');
      failed = failed || !matches;
    } on SandboxViolation catch (error) {
      report.add(failure('probe', error));
    } on FileSystemException catch (error) {
      report.add(failure('probe', error));
    } finally {
      try {
        await sandbox.deleteFile(probeRelative);
        final String? probe = absoluteProbe;
        if (probe != null) {
          final Directory probeDir = File(probe).parent.parent;
          // Only ever remove the probe directory itself, and only when its name
          // is the one generated above — never a parent that could be the
          // workspace root.
          if (probeDir.path.contains('.opencode-probe-') &&
              await probeDir.exists()) {
            await probeDir.delete(recursive: true);
          }
        }
        report.add('cleanup: ok');
      } on FileSystemException catch (error) {
        report.add(failure('cleanup', error));
      }
    }

    // Self-check the shell guardrail: if an escape command is no longer
    // refused, the workspace is genuinely open and that must show as a failure.
    final String? escape = _outsideWorkspacePath(
      'cat $root/../settings.json',
      root,
    );
    report
      ..add(
        escape == null
            ? 'bash confinement: FAILED — commands can leave the workspace'
            : 'bash confinement: enforced (outside paths and ".." are refused)',
      );
    if (escape == null) {
      failed = true;
    }

    report
      ..add('')
      ..add(
        failed
            ? 'verdict: the workspace has a real problem — see the FAILED lines above.'
            : 'verdict: create, write, list and read all work inside this workspace.',
      )
      ..add(
        'IDE: reads the same root through ProjectSandbox, so agent writes appear '
        'after the file list refreshes.',
      );

    final String text = report.join('\n');
    return failed
        ? ToolExecutionResult.error(text, detail: text)
        : ToolExecutionResult.ok(text, detail: text);
  }

  /// The mount point that contains [path], when the platform exposes it.
  static Future<String> _mountOf(String path) async {
    try {
      final File mounts = File('/proc/mounts');
      if (!await mounts.exists()) {
        return 'unknown (no /proc/mounts)';
      }
      String best = '';
      String bestLine = '';
      for (final String line in await mounts.readAsLines()) {
        final List<String> parts = line.split(' ');
        if (parts.length < 2) {
          continue;
        }
        final String mountPoint = parts[1];
        if ((path == mountPoint || path.startsWith('$mountPoint/')) &&
            mountPoint.length > best.length) {
          best = mountPoint;
          bestLine = '${parts[1]} (${parts.length > 2 ? parts[2] : 'unknown'})';
        }
      }
      return bestLine.isEmpty ? 'unknown (not listed)' : bestLine;
    } on FileSystemException {
      return 'unknown (unreadable)';
    }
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

  // ── .opencode: plan, tool state and backups ─────────────────────────────

  /// Reads the project's `plan.md` from `.opencode/`.
  AgentTool _readPlanTool() => AgentTool(
        name: 'read_plan',
        description:
            'Read the plan document for this project, stored in '
            '.opencode/plan.md. Use it to continue from a plan written in an '
            'earlier turn instead of starting from scratch.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        kind: ToolKind.read,
        presentParticiple: 'Reading plan',
        execute: (Map<String, dynamic> arguments) async {
          try {
            final String? plan = await sandbox.readOpencodePlan();
            if (plan == null || plan.trim().isEmpty) {
              return ToolExecutionResult.ok(
                'No plan has been written for this project yet.',
              );
            }
            return ToolExecutionResult.ok(
              '.opencode/plan.md:\n${_truncate(plan)}',
              detail: plan,
            );
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not read the plan: ${error.message}');
          }
        },
      );

  /// Writes the project's `plan.md` into `.opencode/`.
  AgentTool _writePlanTool() => AgentTool(
        name: 'write_plan',
        description:
            'Write or replace the plan document for this project in '
            '.opencode/plan.md. Use markdown with short titled steps. The plan '
            'persists across turns and is not part of the workspace file list.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'content': <String, dynamic>{
              'type': 'string',
              'description': 'Full markdown content of the plan.',
            },
          },
          'required': <String>['content'],
        },
        kind: ToolKind.plan,
        presentParticiple: 'Writing plan',
        execute: (Map<String, dynamic> arguments) async {
          final Object? raw = arguments['content'];
          final String content = raw is String ? raw : '';
          if (content.trim().isEmpty) {
            return ToolExecutionResult.error('Plan content must not be empty.');
          }
          try {
            await sandbox.writeOpencodePlan(content);
            return ToolExecutionResult.ok(
              'Plan saved to .opencode/plan.md (${_lineCount(content)} lines).',
              detail: _truncate(content),
            );
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not save the plan: ${error.message}');
          }
        },
      );

  /// Reads arbitrary per-project tool state from `.opencode/tool_state.json`.
  AgentTool _readToolStateTool() => AgentTool(
        name: 'read_tool_state',
        description:
            'Read the persistent JSON tool state for this project from '
            '.opencode/tool_state.json. Use it to remember decisions or a '
            'working set of files between turns.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        kind: ToolKind.read,
        presentParticiple: 'Reading state',
        execute: (Map<String, dynamic> arguments) async {
          try {
            final Map<String, dynamic>? state =
                await sandbox.readOpencodeToolState();
            if (state == null) {
              return ToolExecutionResult.ok('No tool state has been saved yet.');
            }
            final String body = const JsonEncoder.withIndent('  ').convert(state);
            return ToolExecutionResult.ok(
              '.opencode/tool_state.json:\n${_truncate(body)}',
              detail: body,
            );
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not read tool state: ${error.message}');
          }
        },
      );

  /// Writes arbitrary per-project tool state into `.opencode/tool_state.json`.
  AgentTool _writeToolStateTool() => AgentTool(
        name: 'write_tool_state',
        description:
            'Replace the persistent JSON tool state for this project in '
            '.opencode/tool_state.json. Pass a JSON object of values you want '
            'to remember across turns.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'state': <String, dynamic>{
              'type': 'object',
              'description': 'JSON object to store for this project.',
            },
          },
          'required': <String>['state'],
        },
        kind: ToolKind.write,
        presentParticiple: 'Saving state',
        execute: (Map<String, dynamic> arguments) async {
          final Object? raw = arguments['state'];
          if (raw is! Map) {
            return ToolExecutionResult.error('state must be a JSON object.');
          }
          final Map<String, dynamic> state = <String, dynamic>{
            for (final MapEntry<Object?, Object?> entry in raw.entries)
              '${entry.key}': entry.value,
          };
          try {
            await sandbox.writeOpencodeToolState(state);
            return ToolExecutionResult.ok(
              'Tool state saved to .opencode/tool_state.json '
              '(${state.length} keys).',
            );
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not save tool state: ${error.message}');
          }
        },
      );

  /// Lists the workspace files that have a backup available for restore.
  AgentTool _listBackupsTool() => AgentTool(
        name: 'list_backups',
        description:
            'List workspace files that have a saved backup in '
            '.opencode/backups. Use restore_file to bring one back.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
        kind: ToolKind.list,
        presentParticiple: 'Listing backups',
        execute: (Map<String, dynamic> arguments) async {
          try {
            final List<String> paths = await sandbox.listRestorablePaths();
            if (paths.isEmpty) {
              return ToolExecutionResult.ok('No file backups have been saved yet.');
            }
            return ToolExecutionResult.ok(
              '${paths.length} file${paths.length == 1 ? '' : 's'} can be restored:\n'
              '${paths.map((String path) => '• $path').join('\n')}',
            );
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not list backups: ${error.message}');
          }
        },
      );

  /// Restores a workspace file from its newest backup.
  AgentTool _restoreFileTool() => AgentTool(
        name: 'restore_file',
        description:
            'Restore a workspace file from its newest saved backup in '
            '.opencode/backups. The file returns to its original relative path '
            'with its previous content. Use list_backups first to see which '
            'files can be restored.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description': 'Workspace-relative path of the file to restore.',
            },
          },
          'required': <String>['path'],
        },
        kind: ToolKind.write,
        presentParticiple: 'Restoring',
        execute: (Map<String, dynamic> arguments) async {
          final String path = _requiredString(arguments, 'path');
          try {
            final WorkspaceFile? restored =
                await sandbox.restoreFileFromBackup(path);
            if (restored == null) {
              return ToolExecutionResult.error(
                'No backup exists for "$path". Use list_backups to see '
                'which files can be restored.',
              );
            }
            return ToolExecutionResult.ok(
              'Restored $path from .opencode/backups '
              '(${restored.sizeLabel}).',
            );
          } on SandboxViolation catch (error) {
            return ToolExecutionResult.error(_sandboxMessage(path, error));
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not restore $path: ${error.message}');
          }
        },
      );

  /// Removes saved backups for a file after a successful restore.
  AgentTool _clearBackupsTool() => AgentTool(
        name: 'clear_backups',
        description:
            'Delete the saved backups for one workspace file from '
            '.opencode/backups. Use after a restore is confirmed so old '
            'versions stop accumulating.',
        parameters: <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'path': <String, dynamic>{
              'type': 'string',
              'description': 'Workspace-relative path whose backups to clear.',
            },
          },
          'required': <String>['path'],
        },
        kind: ToolKind.write,
        presentParticiple: 'Clearing backups',
        execute: (Map<String, dynamic> arguments) async {
          final String path = _requiredString(arguments, 'path');
          try {
            await sandbox.clearBackupsFor(path);
            return ToolExecutionResult.ok('Cleared backups for $path.');
          } on SandboxViolation catch (error) {
            return ToolExecutionResult.error(_sandboxMessage(path, error));
          } on FileSystemException catch (error) {
            return ToolExecutionResult.error('Could not clear backups: ${error.message}');
          }
        },
      );

  // ── Helpers ──────────────────────────────────────────────────────────────

  /// Confirms a write actually landed, and reports what is on disk.
  ///
  /// A tool call returning does not mean the file exists: the path may have been
  /// remapped, the parent may be read-only, or the disk may be full. So this
  /// re-stats and re-reads the file and compares it with [expected]; anything
  /// short of an exact match is a failure the model has to see.
  Future<ToolExecutionResult> _verifyWrite({
    required String path,
    required String expected,
    required bool existed,
    required int previousLines,
    required String verb,
    String? extra,
    String? detail,
  }) async {
    final File file = sandbox.resolveFile(path);
    final String absolute = file.path;
    final List<String> lines = <String>[
      '$verb $path',
      '  path: $absolute',
      if (extra != null) '  $extra',
    ];

    try {
      final bool exists = await file.exists();
      lines.add('  exists: ${exists ? 'yes' : 'no'}');
      if (!exists) {
        final String message = <String>[
          ...lines,
          '  content: NOT VERIFIED — the file is missing after the write',
        ].join('\n');
        return ToolExecutionResult.error(message);
      }

      final FileStat stat = await file.stat();
      final String actual = await file.readAsString();
      final bool matches = actual == expected;
      final int actualLines = _lineCount(actual);
      lines
        ..add('  size: ${stat.size} bytes (${_bytesLabel(stat.size)})')
        ..add('  lines: $actualLines')
        ..add(
          '  content: ${matches ? 'verified (${actual.length} characters match)' : 'MISMATCH'}',
        );

      final String preview = detail != null && detail.trim().isNotEmpty
          ? _truncate(detail.trim())
          : (expected.length > 800
              ? '${expected.substring(0, 800)}\n… (preview truncated)'
              : expected);

      final String body = <String>[
        ...lines,
        if (preview.trim().isNotEmpty) '',
        if (preview.trim().isNotEmpty) preview,
      ].join('\n');

      if (!matches) {
        return ToolExecutionResult.error(
          '${body}\n\n'
          'The file on disk does not contain the content that was written '
          '(${actual.length} characters on disk vs ${expected.length} written). '
          'Read it back before continuing.',
          detail: body,
        );
      }

      return ToolExecutionResult.ok(
        body,
        detail: body,
        addedLines: actualLines,
        removedLines: existed ? previousLines : 0,
      );
    } on FileSystemException catch (error) {
      return ToolExecutionResult.error(
        '${lines.join('\n')}\n'
        '  verification: FAILED — ${error.message}'
        '${error.osError == null ? '' : ' (${error.osError!.message})'}',
      );
    }
  }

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
