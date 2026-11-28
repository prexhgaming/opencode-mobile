import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';

/// The Opencode mark: a geometric "O" — a heavy ring cut open at 3 o'clock with
/// a solid dot sitting in the gap.
///
/// It reads as OpenCode's iconic O while staying its own mark: the notch and dot
/// are what make it distinct, and the ring is drawn as an arc rather than a
/// circle so the opening is part of the shape instead of an overlay.
///
/// Drawn with a [CustomPainter] instead of an image asset, which keeps the APK
/// free of bitmaps and lets the mark stay sharp at every size (header tile,
/// splash screen, launcher preview).
class OpencodeLogo extends StatelessWidget {
  const OpencodeLogo({
    super.key,
    this.size = 64,
    this.background = AppColors.accent,
    this.foreground = Colors.white,
    this.cornerRadius,
    this.showBackground = true,
    this.showGradient = true,
  });

  /// Width and height of the square badge.
  final double size;

  /// Badge colour, and the ink colour when [showBackground] is false.
  final Color background;

  /// Ring and dot colour when drawn on a badge.
  final Color foreground;

  /// Overrides the default corner radius (`size * 0.28`).
  final double? cornerRadius;

  /// When false the mark is drawn without its rounded-square badge, as a plain
  /// glyph in [background] — used on light headers where a badge would be noise.
  final bool showBackground;

  /// When true the badge uses an accent gradient instead of a flat colour.
  final bool showGradient;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _OpencodeLogoPainter(
            background: background,
            foreground: foreground,
            cornerRadius: cornerRadius,
            showBackground: showBackground,
            showGradient: showGradient,
          ),
        ),
      );
}

class _OpencodeLogoPainter extends CustomPainter {
  const _OpencodeLogoPainter({
    required this.background,
    required this.foreground,
    required this.cornerRadius,
    required this.showBackground,
    required this.showGradient,
  });

  final Color background;
  final Color foreground;
  final double? cornerRadius;
  final bool showBackground;
  final bool showGradient;

  @override
  void paint(Canvas canvas, Size size) {
    final double side = math.min(size.width, size.height);
    final Rect rect = Rect.fromLTWH(
      (size.width - side) / 2,
      (size.height - side) / 2,
      side,
      side,
    );

    if (showBackground) {
      final RRect badge = RRect.fromRectAndRadius(
        rect,
        Radius.circular(cornerRadius ?? side * 0.26),
      );
      final Paint paint = Paint();
      if (showGradient) {
        paint.shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[background, AppColors.accentDark],
        ).createShader(rect);
      } else {
        paint.color = background;
      }
      canvas.drawRRect(badge, paint);
    }

    // Without a badge the mark is monochrome: the caller passes the accent as
    // `background`, so that is the ink.
    final Color ink = showBackground ? foreground : background;

    final Offset center = rect.center;
    final double ringRadius = side * 0.285;
    final double strokeWidth = side * 0.155;

    // A 3 o'clock gap, wide enough to hold the dot and to read at 20 px.
    const double gapHalf = 0.30; // radians either side of the opening
    const double openAt = 0; // 0 rad == 3 o'clock in Flutter's arc space

    final Paint ring = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: ringRadius),
      openAt + gapHalf,
      (math.pi * 2) - (gapHalf * 2),
      false,
      ring,
    );

    // The dot fills the opening, so the gap looks intentional rather than a
    // rendering mistake.
    final Paint dot = Paint()..color = ink;
    canvas.drawCircle(
      center + Offset(ringRadius * 0.98, 0),
      strokeWidth * 0.42,
      dot,
    );
  }

  @override
  bool shouldRepaint(_OpencodeLogoPainter oldDelegate) =>
      oldDelegate.background != background ||
      oldDelegate.foreground != foreground ||
      oldDelegate.cornerRadius != cornerRadius ||
      oldDelegate.showBackground != showBackground ||
      oldDelegate.showGradient != showGradient;
}
