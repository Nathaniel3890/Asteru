import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/widgets.dart';

import '../../Core/Performance/PerformanceMonitor.dart';
import 'TabSwipe.dart' show FeedViewport;

/// Arm offscreen and play once on entry. A retained card stays still while
/// the user changes direction, switches tabs or returns from a title.
class FeedCardMotion extends StatelessWidget {
  const FeedCardMotion({super.key, required this.child, this.large = true});
  final Widget child;
  final bool large;

  @override
  Widget build(BuildContext context) {
    if (!FeedViewport.motionOf(context) || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final scale = FeedViewport.of(context)!.motionScale;
    if (scale <= 0) return child;
    return _Entrance(large: large, scale: scale, child: child);
  }
}

class _Entrance extends StatefulWidget {
  const _Entrance({required this.child, required this.large, required this.scale});
  final Widget child;
  final bool large;
  final double scale;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1)
    ..addListener(() => PerformanceMonitor.instance.mark(FrameActivity.entry));
  late final _fade = Tween<double>(begin: .68, end: 1).chain(
    CurveTween(curve: const Interval(0, .52, curve: Curves.easeOut)),
  ).animate(_clock);
  final _pan = ValueNotifier<double>(.5);
  ScrollPosition? _position;
  double? _origin;
  double _height = 0;
  bool _scheduled = false;
  int _outside = 0;
  int _from = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = TickerMode.of(context)
        ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position : null;
    if (!identical(next, _position)) {
      _listen(next);
      _origin = null;
      if (_clock.isAnimating) _clock.value = 1;
    }
    _queueMeasure();
  }

  void _listen(ScrollPosition? next) {
    _position?.removeListener(_scroll);
    _position?.isScrollingNotifier.removeListener(_queueMeasure);
    _position = next;
    next?.addListener(_scroll);
    next?.isScrollingNotifier.addListener(_queueMeasure);
  }

  @override
  void didUpdateWidget(_Entrance old) {
    super.didUpdateWidget(old);
    _queueMeasure();
  }

  // Measure after layout or content changes, never on each scroll tick.
  void _queueMeasure() {
    if (_scheduled || _position == null) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final position = _position;
      if (!mounted || position == null || !position.hasPixels ||
          !position.hasViewportDimension) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (!y.isFinite) return;
      _origin = position.pixels + y;
      _height = box.size.height;
      _update(position, y, animate: false);
    });
  }

  void _scroll() {
    final origin = _origin;
    final position = _position;
    if (origin == null || position == null || !position.hasViewportDimension) return;
    _update(position, origin - position.pixels, animate: true);
  }

  void _update(ScrollPosition position, double y, {required bool animate}) {
    final viewport = position.viewportDimension;
    if (_height <= 0 || viewport <= 0) return;
    final edge = y + _height <= 0 ? -1 : y >= viewport ? 1 : 0;
    final from = _outside;
    _outside = edge;
    if (edge != 0) {
      if (_clock.isAnimating) _clock.value = 1;
      return;
    }
    // Only the artwork listens. Text, badges and controls do not rebuild.
    if (widget.large) _pan.value = (y + _height) / (viewport + _height);
    if (!animate || from == 0 || !position.isScrollingNotifier.value ||
        position.outOfRange || position.recommendDeferredLoading(context) ||
        (FeedViewport.of(context)?.isMoving() ?? false)) {
      return;
    }
    _from = from;
    _clock.duration = Duration(milliseconds:
        ((widget.large ? 165 : 120) * widget.scale).round().clamp(1, 500));
    _clock.forward(from: 0);
  }

  Matrix4 _transform(double t) {
    final x = t - 1;
    final shift = -_from * (widget.large ? 14.0 : 7.0) * x * x * x;
    // Zoom from the center with a short overshoot. Ordinary poster rows
    // stay at their native scale and only get a small entrance glide.
    final scale = widget.large ? 1 + .20 * x * x * (2.4 * x + 1.4) : 1.0;
    return Matrix4.identity()
      ..translateByDouble(0, shift, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final content = MatrixTransition(
      animation: _clock,
      onTransform: _transform,
      child: RepaintBoundary(child: widget.child),
    );
    return _ArtworkScope(
      pan: _pan,
      child: widget.large ? FadeTransition(opacity: _fade, child: content) : content,
    );
  }

  @override
  void dispose() {
    _listen(null);
    _clock.dispose();
    _pan.dispose();
    super.dispose();
  }
}

class _ArtworkScope extends InheritedWidget {
  const _ArtworkScope({required this.pan, required super.child});
  final ValueNotifier<double> pan;
  @override
  bool updateShouldNotify(_ArtworkScope old) => !identical(old.pan, pan);
}

/// Place inside a bounded art slot. A small amount of overscan allows the
/// image to drift with the scroll without exposing a blank edge.
class FeedCardArt extends StatelessWidget {
  const FeedCardArt({super.key, required this.child, this.overscan = .075});
  final Widget child;
  final double overscan;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ArtworkScope>();
    if (scope == null) return child;
    return Flow(
      delegate: _Pan(scope.pan, overscan),
      clipBehavior: Clip.hardEdge,
      children: [child],
    );
  }
}

class _Pan extends FlowDelegate {
  _Pan(this.progress, this.extra) : super(repaint: progress);
  final ValueNotifier<double> progress;
  final double extra;

  @override
  void paintChildren(FlowPaintingContext context) {
    final size = context.size;
    final zoom = 1 + extra;
    context.paintChild(0, transform: Matrix4.identity()
      ..translateByDouble(-size.width * extra * .5,
          -size.height * extra * progress.value, 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1));
  }

  @override
  bool shouldRepaint(_Pan old) => progress != old.progress || extra != old.extra;
}
