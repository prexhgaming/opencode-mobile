import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';

/// The file families the activity timeline and the file tree distinguish.
enum FileKind {
  dart,
  python,
  c,
  cpp,
  javascript,
  typescript,
  json,
  yaml,
  markdown,
  html,
  css,
  image,
  shell,
  text,
  generic,
}

/// Extension/filename → kind, colour and mark, in one place.
///
/// Every surface that shows a file (activity rows, file tree, viewer header)
/// asks this class, so a `.cpp` file can never show up with a generic document
/// icon in one place and a C++ mark in another.
abstract final class FileTypes {
  /// Brand-ish colours, kept saturated enough to read as a tinted tile.
  static const Map<FileKind, Color> _colors = <FileKind, Color>{
    FileKind.dart: Color(0xFF0175C2),
    FileKind.python: Color(0xFF3776AB),
    FileKind.c: Color(0xFF5A69C9),
    FileKind.cpp: Color(0xFF00599C),
    // The official JS yellow is too light to read as a glyph on a tinted tile.
    FileKind.javascript: Color(0xFFA98A00),
    FileKind.typescript: Color(0xFF3178C6),
    FileKind.json: Color(0xFFB7791F),
    FileKind.yaml: Color(0xFFCB171E),
    FileKind.markdown: Color(0xFF3C6DB0),
    FileKind.html: Color(0xFFE34F26),
    FileKind.css: Color(0xFF1572B6),
    FileKind.image: Color(0xFF7B5EA7),
    FileKind.shell: Color(0xFF4E9A06),
    FileKind.text: AppColors.textSecondary,
    FileKind.generic: AppColors.textMuted,
  };

  static const Map<FileKind, String> _labels = <FileKind, String>{
    FileKind.dart: 'Dart source',
    FileKind.python: 'Python source',
    FileKind.c: 'C source',
    FileKind.cpp: 'C++ source',
    FileKind.javascript: 'JavaScript',
    FileKind.typescript: 'TypeScript',
    FileKind.json: 'JSON data',
    FileKind.yaml: 'YAML configuration',
    FileKind.markdown: 'Markdown document',
    FileKind.html: 'HTML document',
    FileKind.css: 'Stylesheet',
    FileKind.image: 'Image',
    FileKind.shell: 'Shell script',
    FileKind.text: 'Text file',
    FileKind.generic: 'File',
  };

  static const Map<String, FileKind> _byExtension = <String, FileKind>{
    'dart': FileKind.dart,
    'py': FileKind.python,
    'pyw': FileKind.python,
    'pyi': FileKind.python,
    'c': FileKind.c,
    'h': FileKind.c,
    'cpp': FileKind.cpp,
    'cc': FileKind.cpp,
    'cxx': FileKind.cpp,
    'c++': FileKind.cpp,
    'hpp': FileKind.cpp,
    'hh': FileKind.cpp,
    'hxx': FileKind.cpp,
    'ino': FileKind.cpp,
    'js': FileKind.javascript,
    'mjs': FileKind.javascript,
    'cjs': FileKind.javascript,
    'jsx': FileKind.javascript,
    'ts': FileKind.typescript,
    'tsx': FileKind.typescript,
    'mts': FileKind.typescript,
    'cts': FileKind.typescript,
    'json': FileKind.json,
    'jsonc': FileKind.json,
    'json5': FileKind.json,
    'yaml': FileKind.yaml,
    'yml': FileKind.yaml,
    'toml': FileKind.yaml,
    'properties': FileKind.yaml,
    'ini': FileKind.yaml,
    'md': FileKind.markdown,
    'markdown': FileKind.markdown,
    'mdx': FileKind.markdown,
    'html': FileKind.html,
    'htm': FileKind.html,
    'xhtml': FileKind.html,
    'xml': FileKind.html,
    'svg': FileKind.image,
    'css': FileKind.css,
    'scss': FileKind.css,
    'sass': FileKind.css,
    'less': FileKind.css,
    'png': FileKind.image,
    'jpg': FileKind.image,
    'jpeg': FileKind.image,
    'gif': FileKind.image,
    'webp': FileKind.image,
    'bmp': FileKind.image,
    'ico': FileKind.image,
    'heic': FileKind.image,
    'sh': FileKind.shell,
    'bash': FileKind.shell,
    'zsh': FileKind.shell,
    'fish': FileKind.shell,
    'bat': FileKind.shell,
    'cmd': FileKind.shell,
    'ps1': FileKind.shell,
    'txt': FileKind.text,
    'log': FileKind.text,
    'csv': FileKind.text,
    'tsv': FileKind.text,
    'gitignore': FileKind.text,
    'env': FileKind.text,
  };

  /// Filenames without a useful extension.
  static const Map<String, FileKind> _byFilename = <String, FileKind>{
    'dockerfile': FileKind.shell,
    'containerfile': FileKind.shell,
    'makefile': FileKind.c,
    'cmakelists.txt': FileKind.cpp,
    'gradlew': FileKind.shell,
    'gradlew.bat': FileKind.shell,
    'license': FileKind.text,
    'licence': FileKind.text,
    'notice': FileKind.text,
  };

  /// Kind for a path (extension first, then a well-known filename).
  static FileKind kindOf(String path) {
    final String name = _basename(path).toLowerCase();
    if (name.isEmpty) {
      return FileKind.generic;
    }
    final int dot = name.lastIndexOf('.');
    if (dot != -1 && dot < name.length - 1) {
      final FileKind? byExtension = _byExtension[name.substring(dot + 1)];
      if (byExtension != null) {
        return byExtension;
      }
    }
    final FileKind? byName = _byFilename[name];
    if (byName != null) {
      return byName;
    }
    // Dotfiles such as `.gitignore` behave like their name without the dot.
    if (name.startsWith('.') && name.length > 1) {
      final FileKind? dotted = _byExtension[name.substring(1)];
      if (dotted != null) {
        return dotted;
      }
    }
    return FileKind.generic;
  }

  static Color colorOf(String path) =>
      _colors[kindOf(path)] ?? _colors[FileKind.generic]!;

  /// Human wording for tooltips and accessibility.
  static String labelOf(String path) =>
      _labels[kindOf(path)] ?? _labels[FileKind.generic]!;

  /// `src/main.dart` → `main.dart`.
  static String _basename(String path) {
    final String normalized = path.replaceAll('\\', '/');
    final int slash = normalized.lastIndexOf('/');
    return slash == -1 ? normalized : normalized.substring(slash + 1);
  }
}

/// A tinted tile carrying the mark for a file's type.
///
/// Marks are painted rather than bundled as images: brand logos would mean an
/// asset pack (and its licence), while a vector mark scales to any DPI and
/// keeps the APK free of extra bytes.
class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({
    super.key,
    required this.path,
    this.size = 22,
    this.showBackground = true,
  });

  /// File path or bare filename; only the basename matters.
  final String path;

  final double size;

  /// False for a bare mark with no tile behind it.
  final bool showBackground;

  @override
  Widget build(BuildContext context) {
    final FileKind kind = FileTypes.kindOf(path);
    final Color color = FileTypes.colorOf(path);

    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: showBackground
            ? BoxDecoration(
                color: color.withAlpha(28),
                borderRadius: BorderRadius.circular(size * 0.28),
              )
            : const BoxDecoration(),
        child: CustomPaint(
          painter: _FileMarkPainter(kind: kind, color: color),
          size: Size.square(size),
        ),
      ),
    );
  }
}

/// Paints one small glyph per [FileKind] on the canvas' square.
class _FileMarkPainter extends CustomPainter {
  const _FileMarkPainter({required this.kind, required this.color});

  final FileKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // Marks are laid out in a unit square and scaled, so one geometry works at
    // 16px (file tree) and 28px (activity rows).
    final double unit = size.shortestSide;
    final double inset = unit * 0.24;
    final Rect box = Rect.fromLTRB(inset, inset, unit - inset, unit - inset);
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.09
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Paint fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (kind) {
      case FileKind.dart:
        // A rounded diamond with a notch: the Dart mark's core silhouette.
        final Path dart = Path()
          ..moveTo(box.center.dx, box.top)
          ..lineTo(box.right, box.center.dy)
          ..lineTo(box.center.dx, box.bottom)
          ..lineTo(box.left, box.center.dy)
          ..close();
        canvas.drawPath(dart, stroke);
        canvas.drawLine(
          Offset(box.left + box.width * 0.18, box.center.dy - box.height * 0.18),
          Offset(box.center.dx + box.width * 0.18, box.center.dy + box.height * 0.18),
          stroke,
        );
      case FileKind.python:
        // Two interlocking rounded bars: the two "snakes".
        final double barHeight = box.height * 0.42;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(box.left, box.top, box.width * 0.62, barHeight),
            Radius.circular(barHeight * 0.5),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              box.right - box.width * 0.62,
              box.bottom - barHeight,
              box.width * 0.62,
              barHeight,
            ),
            Radius.circular(barHeight * 0.5),
          ),
          fill,
        );
      case FileKind.c:
      case FileKind.cpp:
        // A "C" opened on the right; C++ adds a plus sign.
        final double sweepHeight = box.height * 0.98;
        final Rect arcBox = Rect.fromCenter(
          center: Offset(
            box.center.dx - (kind == FileKind.cpp ? box.width * 0.12 : 0),
            box.center.dy,
          ),
          width: sweepHeight,
          height: sweepHeight,
        );
        canvas.drawArc(arcBox, 0.62, 5.04, false, stroke);
        if (kind == FileKind.cpp) {
          final double plusX = box.right - box.width * 0.06;
          final double plusY = box.center.dy;
          final double arm = box.width * 0.2;
          canvas.drawLine(
            Offset(plusX - arm, plusY),
            Offset(plusX + arm * 0.2, plusY),
            stroke,
          );
          canvas.drawLine(
            Offset(plusX - arm * 0.4, plusY - arm * 0.6),
            Offset(plusX - arm * 0.4, plusY + arm * 0.6),
            stroke,
          );
        }
      case FileKind.javascript:
        _letter(canvas, size, 'JS', color);
      case FileKind.typescript:
        _letter(canvas, size, 'TS', color);
      case FileKind.json:
        _letter(canvas, size, '{}', color);
      case FileKind.yaml:
        // A key/value pair: dot, line, dot, line.
        canvas.drawCircle(Offset(box.left + box.width * 0.08, box.top + box.height * 0.2),
            unit * 0.055, fill);
        canvas.drawLine(
          Offset(box.left + box.width * 0.3, box.top + box.height * 0.2),
          Offset(box.right, box.top + box.height * 0.2),
          stroke,
        );
        canvas.drawCircle(Offset(box.left + box.width * 0.08, box.bottom - box.height * 0.2),
            unit * 0.055, fill);
        canvas.drawLine(
          Offset(box.left + box.width * 0.3, box.bottom - box.height * 0.2),
          Offset(box.right, box.bottom - box.height * 0.2),
          stroke,
        );
      case FileKind.markdown:
        // "M" followed by the markdown arrow.
        canvas.drawLine(box.topLeft + Offset(0, box.height * 0.12),
            Offset(box.left + box.width * 0.06, box.bottom), stroke);
        canvas.drawLine(Offset(box.left + box.width * 0.06, box.bottom),
            Offset(box.left + box.width * 0.26, box.center.dy), stroke);
        canvas.drawLine(Offset(box.left + box.width * 0.26, box.center.dy),
            Offset(box.left + box.width * 0.46, box.bottom), stroke);
        canvas.drawLine(Offset(box.left + box.width * 0.46, box.bottom),
            Offset(box.right - box.width * 0.1, box.top + box.height * 0.12), stroke);
        canvas.drawLine(
          Offset(box.right - box.width * 0.1, box.top + box.height * 0.3),
          Offset(box.right - box.width * 0.1, box.bottom),
          stroke,
        );
        canvas.drawLine(
          Offset(box.right - box.width * 0.22, box.bottom - box.height * 0.2),
          Offset(box.right - box.width * 0.1, box.bottom),
          stroke,
        );
        canvas.drawLine(
          Offset(box.right + box.width * 0.02, box.bottom - box.height * 0.2),
          Offset(box.right - box.width * 0.1, box.bottom),
          stroke,
        );
      case FileKind.html:
        _letter(canvas, size, '</>', color);
      case FileKind.css:
        _letter(canvas, size, '#', color);
      case FileKind.image:
        // A frame with a horizon and a sun.
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, Radius.circular(unit * 0.1)),
          stroke,
        );
        canvas.drawCircle(
          Offset(box.center.dx + box.width * 0.2, box.top + box.height * 0.26),
          unit * 0.055,
          fill,
        );
        final Path horizon = Path()
          ..moveTo(box.left + box.width * 0.08, box.bottom - box.height * 0.08)
          ..lineTo(box.center.dx - box.width * 0.02, box.center.dy - box.height * 0.02)
          ..lineTo(box.center.dx + box.width * 0.16, box.bottom - box.height * 0.2)
          ..lineTo(box.right - box.width * 0.06, box.bottom - box.height * 0.08);
        canvas.drawPath(horizon, stroke);
      case FileKind.shell:
        _letter(canvas, size, '>_', color);
      case FileKind.text:
      case FileKind.generic:
        // A sheet with a folded corner, plus ruled lines for plain text.
        final Path sheet = Path()
          ..moveTo(box.left + box.width * 0.1, box.top)
          ..lineTo(box.right - box.width * 0.32, box.top)
          ..lineTo(box.right, box.top + box.height * 0.3)
          ..lineTo(box.right, box.bottom)
          ..lineTo(box.left + box.width * 0.1, box.bottom)
          ..close();
        canvas.drawPath(sheet, stroke);
        if (kind == FileKind.text) {
          for (int i = 0; i < 3; i++) {
            final double y = box.top + box.height * (0.42 + i * 0.2);
            canvas.drawLine(
              Offset(box.left + box.width * 0.26, y),
              Offset(box.right - box.width * 0.14, y),
              stroke,
            );
          }
        }
    }
  }

  /// Centres a short letterform (JS, TS, {}, …) in the tile.
  void _letter(Canvas canvas, Size size, String text, Color color) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size.shortestSide * (text.length > 2 ? 0.3 : 0.4),
          fontWeight: FontWeight.w800,
          letterSpacing: -0.5,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        (size.width - painter.width) / 2,
        (size.height - painter.height) / 2,
      ),
    );
    painter.dispose();
  }

  @override
  bool shouldRepaint(_FileMarkPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}
