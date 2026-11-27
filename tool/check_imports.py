"""Verifies that every `package:opencode/...` import resolves to a real file.

There is no Dart compiler in this environment, so a typo in an import path would
only surface in CI. This catches it locally in a second.
"""

from __future__ import annotations

import glob
import re
import sys

IMPORT_RE = re.compile(r"""import\s+['"]package:opencode/([^'"]+)['"]""")

# Symbols each file is allowed to use without importing them.
DART_CORE = {
    "String",
    "int",
    "double",
    "bool",
    "num",
    "Object",
    "dynamic",
    "void",
    "List",
    "Map",
    "Set",
    "Iterable",
    "Future",
    "Stream",
    "DateTime",
    "Duration",
    "RegExp",
    "StringBuffer",
    "Exception",
    "Error",
    "Stopwatch",
    "Uri",
    "print",
    "true",
    "false",
    "null",
}


def main() -> int:
    dart_files = sorted(glob.glob("lib/**/*.dart", recursive=True))
    dart_files += sorted(glob.glob("test/**/*.dart", recursive=True))

    missing: list[str] = []
    checked = 0

    for path in dart_files:
        source = open(path, encoding="utf-8").read()
        for target in IMPORT_RE.findall(source):
            checked += 1
            if not glob.glob("lib/" + target):
                missing.append(f"{path}: package:opencode/{target}")

    if missing:
        print(f"{len(missing)} unresolved import(s):")
        for entry in missing:
            print("  " + entry)
        return 1

    print(f"checked {checked} package:opencode imports across {len(dart_files)} files -> all resolve")
    return 0


if __name__ == "__main__":
    sys.exit(main())
