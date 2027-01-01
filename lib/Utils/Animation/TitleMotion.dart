import 'package:flutter/material.dart';

import 'AppMotion.dart';

/// Lets navigation recognize a title from any entry point without importing
/// the detail screen or putting a media identifier in the route settings.
abstract interface class TitleDestination {}

/// Only a narrow strip of the underlying page is visible during a title
/// transition. Keep its element tree, scroll positions and Hero geometry,
/// but clip the pixels that are guaranteed to be covered by the new page.
class TitleUnderlay extends StatefulWidget {
  const TitleUnderlay({super.key, required this.child});
  final Widget child;

  static const travel = .022;

  static Widget transition(Animation<double> animation, Widget child) =>
      SlideTransition(
        position: animation.drive(Tween<Offset>(
          begin: const Offset(0, travel),
          end: Offset.zero,
        ).chain(CurveTween(curve: AppMotion.settle))),
        child: RepaintBoundary(child: child),
      );

  static void follow(BuildContext context, PageRoute<dynamic> route) {
    if (route.transitionDuration == Duration.zero || !route.opaque) return;
    final host = context.findAncestorStateOfType<_TitleUnderlayState>();
    if (host == null || !identical(route.navigator, Navigator.of(host.context))) return;
    if (Theme.of(host.context).scaffoldBackgroundColor.a < 1) return;
    host._track(route);
  }

  @override
  State<TitleUnderlay> createState() => _TitleUnderlayState();
}

class _TitleUnderlayState extends State<TitleUnderlay> {
  final _covered = ValueNotifier<bool>(false);
  Animation<double>? _animation;

  void _track(PageRoute<dynamic> route) {
    final animation = route.animation;
    if (animation == null) return;
    _animation?.removeListener(_syncEdge);
    _animation = animation..addListener(_syncEdge);
    _syncEdge();
    route.completed.whenComplete(() {
      if (!mounted || !identical(_animation, animation)) return;
      animation.removeListener(_syncEdge);
      _animation = null;
      _covered.value = false;
    });
  }

  // The exposed strip is constant during the entire flight. Invalidate
  // paint only when it changes, including an interrupted push or pop.
  void _syncEdge() {
    final value = _animation!.value;
    _covered.value = value > 0 && value < 1;
  }

  @override
  void dispose() {
    _animation?.removeListener(_syncEdge);
    _covered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: _ExposedEdge(_covered),
    child: RepaintBoundary(child: widget.child),
  );
}

class _ExposedEdge extends CustomClipper<Rect> {
  _ExposedEdge(this.covered) : super(reclip: covered);
  final ValueNotifier<bool> covered;

  @override
  Rect getClip(Size size) {
    // Measurement and the endpoints can have no overlying page at all.
    if (!covered.value) return Offset.zero & size;
    return Rect.fromLTWH(0, 0, size.width, size.height * TitleUnderlay.travel + 1);
  }

  @override
  bool shouldReclip(_ExposedEdge oldClipper) => oldClipper.covered != covered;
}
