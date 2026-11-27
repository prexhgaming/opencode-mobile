import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencode/core/utils/formatters.dart';
import 'package:opencode/shared/widgets/file_type_icon.dart';

void main() {
  group('Formatters.duration', () {
    test('formats seconds, minutes and hours', () {
      expect(Formatters.duration(0), '0 s');
      expect(Formatters.duration(800), '1 s');
      expect(Formatters.duration(15000), '15 s');
      expect(Formatters.duration(102000), '1 m 42 s');
      expect(Formatters.duration(120000), '2 m');
      expect(Formatters.duration(3900000), '1 h 5 m');
    });
  });

  group('FileTypes', () {
    test('maps each extension to its own kind', () {
      expect(FileTypes.kindOf('lib/main.dart'), FileKind.dart);
      expect(FileTypes.kindOf('tool/build.py'), FileKind.python);
      expect(FileTypes.kindOf('src/handler.cpp'), FileKind.cpp);
      expect(FileTypes.kindOf('src/handler.h'), FileKind.c);
      expect(FileTypes.kindOf('app.tsx'), FileKind.typescript);
      expect(FileTypes.kindOf('app.js'), FileKind.javascript);
      expect(FileTypes.kindOf('package.json'), FileKind.json);
      expect(FileTypes.kindOf('ci.yml'), FileKind.yaml);
      expect(FileTypes.kindOf('README.md'), FileKind.markdown);
      expect(FileTypes.kindOf('index.html'), FileKind.html);
      expect(FileTypes.kindOf('styles.css'), FileKind.css);
      expect(FileTypes.kindOf('logo.png'), FileKind.image);
      expect(FileTypes.kindOf('run.sh'), FileKind.shell);
      expect(FileTypes.kindOf('notes.txt'), FileKind.text);
    });

    test('recognises well-known filenames and dotfiles', () {
      expect(FileTypes.kindOf('LICENSE'), FileKind.text);
      expect(FileTypes.kindOf('Makefile'), FileKind.c);
      expect(FileTypes.kindOf('Dockerfile'), FileKind.shell);
      expect(FileTypes.kindOf('.gitignore'), FileKind.text);
    });

    test('falls back to a generic file', () {
      expect(FileTypes.kindOf('archive.qqq'), FileKind.generic);
      expect(FileTypes.kindOf(''), FileKind.generic);
    });

    test('does not paint every file the same colour', () {
      final Set<Color> colors = <Color>{
        for (final String path in <String>[
          'a.dart',
          'a.py',
          'a.cpp',
          'a.ts',
          'a.json',
          'a.md',
          'a.html',
          'a.css',
          'a.png',
          'a.sh',
        ])
          FileTypes.colorOf(path),
      };
      expect(colors.length, greaterThanOrEqualTo(8));
    });

    test('names the family for tooltips', () {
      expect(FileTypes.labelOf('main.dart'), 'Dart source');
      expect(FileTypes.labelOf('main.cpp'), 'C++ source');
    });
  });
}
