import 'package:flutter/material.dart';

import 'AppMotion.dart';

/// Lets navigation recognize a title from any entry point without importing
/// the detail screen or putting a media identifier in the route settings.
abstract interface class TitleDestination {}

enum StoryExit { pull, button, finished }

/// During an opaque slide only a small strip of the previous screen shows.
/// Keep layout and Hero geometry intact and skip painting the covered area.
class PageUnderlay extends StatefulWidget {
  const PageUnderlay({super.key, required this.child});
  final Widget child;

  static const travel = .022;
  static const sideTravel = .045;
  // The route animation owns the marker. Expando keeps no history of pages.
  static final _exits = Expando<StoryExit>();

  static StoryExit? storyExit(Animation<double> animation) => _exits[animation];

  // A story dismissed with a downward pull shrinks and becomes translucent.
  // That exit needs the entire screen behind it, unlike the Back button.
  static void markStoryExit(BuildContext context, StoryExit exit) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation != null) _exits[animation] = exit;
  }

  static Widget transition(Animation<double> animation, Widget child, {
    Axis axis = Axis.vertical,
  }) => SlideTransition(
    position: animation.drive(Tween<Offset>(
      begin: axis == Axis.vertical ? const Offset(0, travel) : const Offset(sideTravel, 0),
      end: Offset.zero,
    ).chain(CurveTween(curve: AppMotion.settle))),
    child: RepaintBoundary(child: child),
  );

  static void follow(BuildContext context, PageRoute<dynamic> route, {
    Axis axis = Axis.vertical,
  }) {
    if (route.transitionDuration == Duration.zero || !route.opaque) return;
    final host = context.findAncestorStateOfType<_PageUnderlayState>();
    if (host == null || !identical(route.navigator, Navigator.of(host.context))) return;
    if (Theme.of(host.context).scaffoldBackgroundColor.a < 1) return;
    host._track(route, axis);
  }

  @override
  State<PageUnderlay> createState() => _PageUnderlayState();
}

class _PageUnderlayState extends State<PageUnderlay> {
  final _edge = ValueNotifier<Axis?>(null);
  PageRoute<dynamic>? _route;
  Animation<double>? _animation;
  Axis _axis = Axis.vertical;

  void _track(PageRoute<dynamic> route, Axis axis) {
    final animation = route.animation;
    if (animation == null) return;
    _animation?.removeListener(_syncEdge);
    _axis = axis;
    _route = route;
    _animation = animation..addListener(_syncEdge);
    _syncEdge();
    route.completed.whenComplete(() {
      if (!mounted || !identical(_route, route)) return;
      animation.removeListener(_syncEdge);
      _animation = null;
      _route = null;
      _edge.value = null;
    });
  }

  void _syncEdge() {
    final value = _animation!.value;
    // Never mask Hero measurement or either endpoint. Notify the clipper
    // only on the two edge changes, not on every frame of the animation.
    _edge.value = value > 0 && value < 1 && PageUnderlay.storyExit(_animation!) != StoryExit.pull
        ? _axis : null;
  }

  @override
  void dispose() {
    _animation?.removeListener(_syncEdge);
    _edge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: _ExposedEdge(_edge),
    child: RepaintBoundary(child: widget.child),
  );
}

class _ExposedEdge extends CustomClipper<Rect> {
  _ExposedEdge(this.edge) : super(reclip: edge);
  final ValueNotifier<Axis?> edge;

  @override
  Rect getClip(Size size) => switch (edge.value) {
    Axis.vertical => Rect.fromLTWH(0, 0, size.width, size.height * PageUnderlay.travel + 1),
    Axis.horizontal => Rect.fromLTWH(0, 0, size.width * PageUnderlay.sideTravel + 1, size.height),
    null => Offset.zero & size,
  };

  @override
  bool shouldReclip(_ExposedEdge oldClipper) => oldClipper.edge != edge;
}
