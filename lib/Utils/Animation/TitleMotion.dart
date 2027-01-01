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
  Animation<double>? _animation;

  void _track(PageRoute<dynamic> route) {
    final animation = route.animation;
    if (animation == null) return;
    setState(() => _animation = animation);
    route.completed.whenComplete(() {
      if (mounted && identical(_animation, animation)) {
        setState(() => _animation = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final animation = _animation;
    return ClipRect(
      clipBehavior: animation == null ? Clip.none : Clip.hardEdge,
      clipper: animation == null ? null : _ExposedEdge(animation),
      child: widget.child,
    );
  }
}

class _ExposedEdge extends CustomClipper<Rect> {
  _ExposedEdge(this.animation) : super(reclip: animation);
  final Animation<double> animation;

  @override
  Rect getClip(Size size) {
    // Measurement and the endpoints can have no overlying page at all.
    if (animation.value <= 0 || animation.value >= 1) return Offset.zero & size;
    return Rect.fromLTWH(0, 0, size.width, size.height * TitleUnderlay.travel + 1);
  }

  @override
  bool shouldReclip(_ExposedEdge oldClipper) => oldClipper.animation != animation;
}
