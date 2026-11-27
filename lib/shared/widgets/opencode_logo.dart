import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';

/// The Opencode mark: a rounded square badge containing a `</>` glyph.
///
/// Drawn with a [CustomPainter] instead of an image asset, which keeps the APK
/// free of bitmaps and lets the mark stay razor sharp at every size (toolbar
/// tile, splash screen, launcher icon preview).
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

  final Color background;

  final Color foreground;

  /// Overrides the default corner radius (`size * 0.28`).
  final double? cornerRadius;

  final bool showBackground;

  /// When true the badge uses an orange gradient instead of a flat colour.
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
        Radius.circular(cornerRadius ?? side * 0.28),
      );
      final Paint paint = Paint();
      if (showGradient) {
        paint.shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[AppColors.accent, AppColors.accentDark],
        ).createShader(rect);
      } else {
        paint.color = background;
      }
      canvas.drawRRect(badge, paint);
    }

    Offset point(double x, double y) =>
        Offset(rect.left + side * x, rect.top + side * y);

    final Paint stroke = Paint()
      ..color = foreground
      ..style = PaintingStyle.stroke
      ..strokeWidth = side * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Left chevron `<`
    final Offset leftTop = point(0.37, 0.34);
    final Offset leftMid = point(0.23, 0.50);
    final Offset leftBottom = point(0.37, 0.66);
    canvas.drawPath(
      Path()
        ..moveTo(leftTop.dx, leftTop.dy)
        ..lineTo(leftMid.dx, leftMid.dy)
        ..lineTo(leftBottom.dx, leftBottom.dy),
      stroke,
    );

    // Right chevron `>`
    final Offset rightTop = point(0.63, 0.34);
    final Offset rightMid = point(0.77, 0.50);
    final Offset rightBottom = point(0.63, 0.66);
    canvas.drawPath(
      Path()
        ..moveTo(rightTop.dx, rightTop.dy)
        ..lineTo(rightMid.dx, rightMid.dy)
        ..lineTo(rightBottom.dx, rightBottom.dy),
      stroke,
    );

    // Slash `/`
    canvas.drawLine(point(0.57, 0.30), point(0.43, 0.70), stroke);
  }

  @override
  bool shouldRepaint(_OpencodeLogoPainter oldDelegate) =>
      oldDelegate.background != background ||
      oldDelegate.foreground != foreground ||
      oldDelegate.cornerRadius != cornerRadius ||
      oldDelegate.showBackground != showBackground ||
      oldDelegate.showGradient != showGradient;
}
