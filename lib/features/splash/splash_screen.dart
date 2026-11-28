import 'package:flutter/material.dart';
import 'package:opencode/core/theme/app_colors.dart';
import 'package:opencode/shared/widgets/opencode_logo.dart';

/// Animated launch screen.
///
/// Runs a single [AnimationController] drive chain — fade + scale + a subtle
/// rotation of the logo, an expanding glow, then the wordmark sliding up — and
/// only leaves for [nextBuilder] once **both** the animation and [bootstrap]
/// (storage initialisation) have finished, so the dashboard never appears in a
/// half-initialised state.
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.bootstrap,
    required this.nextBuilder,
    this.reducedMotion = false,
  });

  /// Storage/provider initialisation; must not throw.
  final Future<void> bootstrap;

  /// The screen to fade into (the project dashboard).
  final WidgetBuilder nextBuilder;

  /// Skips the entrance animation (accessibility setting).
  final bool reducedMotion;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 1500),
  );

  late final Animation<double> _logoScale = Tween<double>(
    begin: 0.72,
    end: 1,
  ).animate(
    CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.62, curve: Curves.easeOutBack),
    ),
  );

  late final Animation<double> _logoFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0, 0.40, curve: Curves.easeOut),
  );

  late final Animation<double> _logoRotation = Tween<double>(
    begin: -0.055,
    end: 0,
  ).animate(
    CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.70, curve: Curves.easeOutCubic),
    ),
  );

  late final Animation<double> _glow = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.15, 0.85, curve: Curves.easeOutCubic),
  );

  late final Animation<double> _titleFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.34, 0.72, curve: Curves.easeOut),
  );

  late final Animation<Offset> _titleSlide = Tween<Offset>(
    begin: const Offset(0, 0.4),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.34, 0.80, curve: Curves.easeOutCubic),
    ),
  );

  late final Animation<double> _footerFade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.60, 1, curve: Curves.easeOut),
  );

  bool _departing = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final Future<void> animation = _controller.forward();
    await Future.wait<void>(<Future<void>>[animation, _bootstrap()]);
    if (!mounted || _departing) {
      return;
    }
    _departing = true;
    await Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 520),
        pageBuilder: (
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
        ) =>
            widget.nextBuilder(context),
        transitionsBuilder: (
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child,
        ) =>
            FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeInOut),
          child: child,
        ),
      ),
    );
  }

  /// Never throws: the dashboard reports storage problems itself.
  Future<void> _bootstrap() async {
    try {
      await widget.bootstrap;
    } catch (error) {
      debugPrint('Opencode: bootstrap failed — $error');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.splashBottom,
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[AppColors.splashTop, AppColors.splashBottom],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  SizedBox(
                    width: 180,
                    height: 180,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        FadeTransition(
                          opacity: _glow,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.6, end: 1.3)
                                .animate(_glow),
                            child: Container(
                              width: 160,
                              height: 160,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: <Color>[
                                    Color(0x33007AFF),
                                    Color(0x00007AFF),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        FadeTransition(
                          opacity: _logoFade,
                          child: ScaleTransition(
                            scale: _logoScale,
                            child: RotationTransition(
                              turns: _logoRotation,
                              child: const OpencodeLogo(size: 84),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SlideTransition(
                    position: _titleSlide,
                    child: FadeTransition(
                      opacity: _titleFade,
                      child: Column(
                        children: <Widget>[
                          const Text(
                            'Opencode',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Isolated project workspaces',
                            style: TextStyle(
                              fontSize: 12.5,
                              letterSpacing: 0.2,
                              color: AppColors.textSecondary.withAlpha(0xEE),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  FadeTransition(
                    opacity: _footerFade,
                    child: Column(
                      children: <Widget>[
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Preparing your workspace',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textMuted.withAlpha(0xCC),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
