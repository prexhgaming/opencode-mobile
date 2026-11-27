#!/usr/bin/env python3
"""Cheap structural check for the Dart sources.

This sandbox has no Dart/Flutter toolchain (see AGENTS.md), so before pushing we
still want to catch the classic editing mistake: an unbalanced brace, bracket or
quote that would break `flutter analyze` in CI. String literals and comments are
skipped, so template interpolations like '${project.id}' do not confuse it.
"""

import glob
import sys

PAIRS = {')': '(', ']': '[', '}': '{'}


def check(path):
    with open(path, encoding='utf-8') as handle:
        src = handle.read()

    stack = []
    index, length, line = 0, len(src), 1
    while index < length:
        char = src[index]

        if char == '\n':
            line += 1
            index += 1
            continue

        if char in ('"', "'"):
            # Dart raw strings (r'\') do not process backslash escapes.
            previous = src[index - 1] if index > 0 else ''
            before_previous = src[index - 2] if index > 1 else ''
            is_raw = previous == 'r' and not (
                before_previous.isalnum() or before_previous in ('_', '$')
            )
            quote = char
            index += 1
            while index < length:
                if not is_raw and src[index] == '\\':
                    index += 2
                    continue
                if src[index] == quote:
                    index += 1
                    break
                if src[index] == '\n':
                    line += 1
                index += 1
            continue

        if char == '/' and src.startswith('//', index):
            while index < length and src[index] != '\n':
                index += 1
            continue

        if char == '/' and src.startswith('/*', index):
            index += 2
            while index + 1 < length and not src.startswith('*/', index):
                if src[index] == '\n':
                    line += 1
                index += 1
            index += 2
            continue

        if char in '([{':
            stack.append((char, line))
            index += 1
            continue

        if char in ')]}':
            if not stack or stack[-1][0] != PAIRS[char]:
                print('%s: unmatched %s on line %d' % (path, char, line))
                return False
            stack.pop()
            index += 1
            continue

        index += 1

    if stack:
        print('%s: unclosed %s opened on line %d' % (path, stack[-1][0], stack[-1][1]))
        return False
    return True


def main():
    roots = sys.argv[1:] or ['lib', 'test']
    files = []
    for root in roots:
        files.extend(glob.glob('%s/**/*.dart' % root, recursive=True))

    broken = [path for path in sorted(files) if not check(path)]
    print(
        'checked %d Dart files -> %s'
        % (len(files), 'all balanced' if not broken else '%d with issues' % len(broken))
    )
    return 1 if broken else 0


if __name__ == '__main__':
    sys.exit(main())
