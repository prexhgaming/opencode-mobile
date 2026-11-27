import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';

/// Three dots that breathe in sequence — the "agent is working" marker.
///
/// Only opacity is animated, so it stays on the GPU and costs nothing on a
/// phone that is busy streaming.
class PulsingDots extends StatefulWidget {
  const PulsingDots({
    super.key,
    this.size = 5,
    this.spacing = 4,
    this.color = AppColors.textMuted,
  });

  final double size;
  final double spacing;
  final Color color;

  @override
  State<PulsingDots> createState() => _PulsingDotsState();
}

class _PulsingDotsState extends State<PulsingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (int index = 0; index < 3; index++)
              Padding(
                padding: EdgeInsets.only(
                  right: index == 2 ? 0 : widget.spacing,
                ),
                child: Opacity(
                  opacity: _opacityFor(index),
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// Triangular wave per dot with a stagger, so they light up left to right.
  double _opacityFor(int index) {
    final double phase = (_controller.value + index * 0.18) % 1.0;
    final double wave = phase < 0.5 ? phase * 2 : (1 - phase) * 2;
    return 0.25 + 0.75 * wave;
  }
}
